//
//  SessionEndPushTokenTests.swift
//  LicensePlateAppTests
//
//  R6 (owner 2026-11-18, "yes fix bugs"): every path that ends or replaces a signed-in session
//  releases the outgoing account's push token, once, best effort, and never for a session
//  that continues as the same uid. N1: Sign in with Apple asks for no name. N3: no phone path.
//
//  Pure and deterministic — the policy, the release with injected operations, and source
//  pins over `FirebaseAuthService.swift` (via #filePath, like `EgressTripwireTests`). No
//  Firebase, no Messaging, no network.
//

import AuthenticationServices
import Foundation
import Testing
@testable import LicensePlateApp

// MARK: - The rule

@MainActor
struct PushTokenSessionEndPolicyTests {

    private func releases(_ outgoing: String?, _ incoming: String?) -> Bool {
        PushTokenSessionEndPolicy.mustReleaseToken(outgoingUid: outgoing, incomingUid: incoming)
    }

    /// Sign-out, hard sign-out, detach: the session ends with no successor.
    @Test func aSignOutReleases() {
        #expect(releases("uid-a", nil))
    }

    /// Sign in with a different account, a fresh account replacing the anonymous uid, a
    /// transferred-child adoption: the uid changes.
    @Test func anAccountChangeReleases() {
        #expect(releases("anon-1", "registered-2"))
        #expect(releases("adult-1", "child-2"))
    }

    /// Linking a credential to the anonymous user keeps the uid: nothing ends, the token stays.
    @Test func aSameUidContinuationKeepsTheToken() {
        #expect(!releases("anon-1", "anon-1"))
    }

    /// No live session: nothing to release (and nothing the rules would let us delete).
    @Test func noSessionReleasesNothing() {
        #expect(!releases(nil, nil))
        #expect(!releases(nil, "uid-b"))
        #expect(!releases("", nil))
    }

    // MARK: Re-registration after a sign-in

    private func registers(live: String?, outgoing: String?, localPlayer: String?) -> Bool {
        PushTokenSessionEndPolicy.mustRegisterAfterSignIn(
            liveUid: live,
            outgoingUid: outgoing,
            localPlayerUid: localPlayer
        )
    }

    /// A failed sign-in leaves the released session live: its token comes back.
    @Test func aFailedSignInRestoresTheReleasedSession() {
        #expect(registers(live: "anon-1", outgoing: "anon-1", localPlayer: "anon-1"))
    }

    /// After a plain sign-out the local row keeps its uid, so signing back into that account
    /// changes nothing `RootView` observes — this flow registers instead.
    @Test func signingBackIntoTheSameAccountRegisters() {
        #expect(registers(live: "uid-a", outgoing: nil, localPlayer: "uid-a"))
    }

    /// A genuinely new account changes the local player's uid; `RootView` registers it, so
    /// this flow does not (and does not double-register mid-transition).
    @Test func aNewAccountIsLeftToRootView() {
        #expect(!registers(live: "registered-2", outgoing: "anon-1", localPlayer: "anon-1"))
        #expect(!registers(live: nil, outgoing: "anon-1", localPlayer: "anon-1"))
    }
}

// MARK: - The release

@MainActor
final class PushTokenReleaseRecorder {
    var storedReads: [(uid: String, cacheOnly: Bool)] = []
    var storedDeletes: [String] = []
    var deviceDeletes = 0
    var failures: [String] = []
}

@MainActor
@Suite(.serialized)
struct PushTokenReleaseTests {

    private struct Boom: Error {}

    private func operations(
        authUid: String?,
        recorder: PushTokenReleaseRecorder,
        deviceToken: String? = "token-this-device",
        storedToken: String? = "token-this-device",
        storedDeleteFails: Bool = false,
        storedDeleteNeverAcknowledged: Bool = false,
        deviceDeleteFails: Bool = false,
        deviceDeleteSeconds: Double = 0,
        timeout: TimeInterval = 5
    ) -> PushTokenReleaseOperations {
        PushTokenReleaseOperations(
            currentAuthUid: { authUid },
            currentDeviceToken: { deviceToken },
            readStoredToken: { uid, cacheOnly in
                recorder.storedReads.append((uid, cacheOnly))
                return storedToken
            },
            enqueueStoredTokenDelete: { uid, acknowledged in
                // Enqueued synchronously, like the Firestore write it stands for.
                recorder.storedDeletes.append(uid)
                // Offline, Firestore never acknowledges.
                guard !storedDeleteNeverAcknowledged else { return }
                acknowledged(storedDeleteFails ? Boom() : nil)
            },
            deleteDeviceToken: {
                if deviceDeleteSeconds > 0 {
                    try await Task.sleep(nanoseconds: UInt64(deviceDeleteSeconds * 1_000_000_000))
                }
                if deviceDeleteFails { throw Boom() }
                recorder.deviceDeletes += 1
            },
            recordFailure: { _, context in recorder.failures.append(context) },
            timeoutSeconds: timeout
        )
    }

    private func withOperations(
        _ ops: PushTokenReleaseOperations,
        _ body: () async -> Void
    ) async {
        let service = FirebaseMessagingService.shared
        service.setTokenReleaseOperations(ops)
        await body()
        _ = await service.pendingDeviceTokenDeletion?.result
        service.setTokenReleaseOperations(.live)
    }

    @Test func aSignOutDeletesTheStoredAndDeviceTokenOnce() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(operations(authUid: "uid-a", recorder: recorder)) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(outgoingUid: "uid-a")
        }
        #expect(recorder.storedDeletes == ["uid-a"])
        #expect(recorder.deviceDeletes == 1)
        #expect(recorder.failures.isEmpty)
    }

    @Test func aSameUidCredentialLinkTouchesNothing() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(operations(authUid: "anon-1", recorder: recorder)) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(
                outgoingUid: "anon-1",
                incomingUid: "anon-1"
            )
        }
        #expect(recorder.storedReads.isEmpty)
        #expect(recorder.storedDeletes.isEmpty)
        #expect(recorder.deviceDeletes == 0)
    }

    /// `private/fcm` is one doc per account: when it holds ANOTHER device's token (the same
    /// adult on a phone and an iPad), this device's sign-out leaves it alone.
    @Test func anotherDevicesStoredTokenIsKept() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(
            operations(authUid: "uid-a", recorder: recorder, storedToken: "token-other-device")
        ) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(outgoingUid: "uid-a")
        }
        #expect(recorder.storedDeletes.isEmpty)
        #expect(recorder.deviceDeletes == 1)
    }

    /// A device that holds no token has nothing to release — and nothing that could match.
    @Test func aDeviceWithNoTokenReleasesNothing() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(operations(authUid: "uid-a", recorder: recorder, deviceToken: nil)) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(outgoingUid: "uid-a")
        }
        #expect(recorder.storedReads.isEmpty)
        #expect(recorder.storedDeletes.isEmpty)
        #expect(recorder.deviceDeletes == 0)
    }

    /// A failed cloud delete is recorded, the device token still goes, and the call returns —
    /// so the sign-out that follows it runs.
    @Test func aFailureToClearDoesNotBlockSignOut() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(operations(authUid: "uid-a", recorder: recorder, storedDeleteFails: true)) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(outgoingUid: "uid-a")
        }
        #expect(recorder.failures == ["fcm_token_clear"])
        #expect(recorder.deviceDeletes == 1)
    }

    /// ONLINE, a write that is never acknowledged is waited on only to the deadline.
    @Test func anUnacknowledgedClearIsWaitedOnOnlyToTheDeadline() async {
        let recorder = PushTokenReleaseRecorder()
        let started = Date()
        await withOperations(
            operations(authUid: "uid-a", recorder: recorder, storedDeleteNeverAcknowledged: true, timeout: 0.2)
        ) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(outgoingUid: "uid-a")
        }
        #expect(Date().timeIntervalSince(started) < 2)
        #expect(recorder.storedDeletes == ["uid-a"])
    }

    /// OFFLINE, sign-out is local (§3.1.1 item 8): the read comes from the cache, the delete is
    /// enqueued under the outgoing account before the call returns, and neither the delete's
    /// acknowledgement nor the device-token call is waited on — the call is back while the
    /// device delete is still running, far inside a deadline it never reaches.
    @Test func anOfflineReleaseWaitsOnNoNetworkCall() async {
        let recorder = PushTokenReleaseRecorder()
        let started = Date()
        await withOperations(
            operations(
                authUid: "uid-a",
                recorder: recorder,
                storedDeleteNeverAcknowledged: true,
                deviceDeleteSeconds: 1,
                timeout: 30
            )
        ) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(
                outgoingUid: "uid-a",
                isOnline: false
            )
            #expect(Date().timeIntervalSince(started) < 0.9)
            #expect(recorder.storedReads.map { $0.cacheOnly } == [true])
            #expect(recorder.storedDeletes == ["uid-a"])
            #expect(recorder.deviceDeletes == 0, "returned before the device delete finished")
        }
        #expect(recorder.deviceDeletes == 1)
    }

    /// A registration never runs while the previous session's device-token delete is in
    /// flight: the token it would read is about to die.
    @Test func registrationWaitsForTheDeviceTokenDelete() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(
            operations(authUid: "uid-a", recorder: recorder, deviceDeleteSeconds: 0.3, timeout: 5)
        ) {
            let service = FirebaseMessagingService.shared
            await service.releaseTokenForEndingSession(outgoingUid: "uid-a", isOnline: false)
            #expect(recorder.deviceDeletes == 0)
            #expect(await service.previousTokenDeletionHasSettled())
            #expect(recorder.deviceDeletes == 1)
        }
    }

    /// A device-token delete that failed (offline) is retried before the next registration;
    /// if it fails again the registration is skipped, never handed the old account's token.
    @Test func aFailedDeviceTokenDeleteBlocksRegistrationUntilItSucceeds() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(
            operations(authUid: "uid-a", recorder: recorder, deviceDeleteFails: true)
        ) {
            let service = FirebaseMessagingService.shared
            await service.releaseTokenForEndingSession(outgoingUid: "uid-a", isOnline: false)
            #expect(!(await service.previousTokenDeletionHasSettled()))
        }
        #expect(recorder.failures.filter { $0 == "fcm_token_delete_local" }.count >= 2)
    }

    /// Rules let only the owner delete `private/fcm`: when Auth no longer represents the
    /// outgoing uid, no delete is aimed at it — only the device token is invalidated.
    @Test func noStoredDeleteIsAimedAtAUidAuthNoLongerHolds() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(operations(authUid: "someone-else", recorder: recorder)) {
            await FirebaseMessagingService.shared.releaseTokenForEndingSession(outgoingUid: "uid-a")
        }
        #expect(recorder.storedDeletes.isEmpty)
        #expect(recorder.deviceDeletes == 1)
    }

    /// The local-only detach writes nothing to the detached account — with or without a live
    /// Auth session — and still invalidates this device's token.
    @Test func aDetachInvalidatesOnlyTheDeviceToken() async {
        let recorder = PushTokenReleaseRecorder()
        await withOperations(operations(authUid: nil, recorder: recorder)) {
            FirebaseMessagingService.shared.releaseDeviceTokenForDetachedIdentity()
        }
        #expect(recorder.storedReads.isEmpty)
        #expect(recorder.storedDeletes.isEmpty)
        #expect(recorder.deviceDeletes == 1)
    }
}

/// The bounded wait reports exactly once, whichever side finishes first.
@MainActor
struct PushTokenBoundedWaitTests {

    @Test func theWorkWinsWhenItFinishesFirst() async {
        let outcome = await PushTokenBoundedWait.run(seconds: 5) { 7 }
        guard case .finished(let value) = outcome else {
            Issue.record("expected .finished, got \(outcome)")
            return
        }
        #expect(value == 7)
    }

    @Test func theDeadlineWinsWhenTheWorkNeverReports() async {
        let outcome: PushTokenBoundedWait.Outcome<Void> = await PushTokenBoundedWait.run(seconds: 0.05) { _ in }
        guard case .timedOut = outcome else {
            Issue.record("expected .timedOut, got \(outcome)")
            return
        }
    }

    /// A completion racing a zero deadline, then reported again, resumes exactly once.
    @Test func aLateOrRepeatedCompletionIsIgnored() async {
        let outcome: PushTokenBoundedWait.Outcome<Int> = await PushTokenBoundedWait.run(seconds: 0) { done in
            done(.success(1))
            done(.success(2))
        }
        guard case .finished(let value) = outcome else {
            Issue.record("expected .finished, got \(outcome)")
            return
        }
        #expect(value == 1)
    }
}

// MARK: - Source pins: every path goes through the one rule

@MainActor
struct SessionEndPathPinTests {

    static let authServiceURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("LicensePlateApp/Services/FirebaseAuthService.swift")

    static func authServiceSource() throws -> String {
        try String(contentsOf: authServiceURL, encoding: .utf8)
    }

    /// The body of `func <name>(` up to the next top-level member declaration.
    static func functionBody(named name: String, in source: String) -> String? {
        guard let start = source.range(of: "func \(name)(") else { return nil }
        let rest = source[start.upperBound...]
        let markers = ["\n    func ", "\n    private func ", "\n    nonisolated ", "\n    @discardableResult"]
        let end = markers.compactMap { rest.range(of: $0)?.lowerBound }.min() ?? rest.endIndex
        return String(rest[..<end])
    }

    /// Every deliberate Firebase sign-out releases the token first — except account deletion,
    /// where the server already deleted `private/fcm` and only the device token is dropped.
    @Test func everySignOutReleasesTheTokenFirst() throws {
        let source = try Self.authServiceSource()
        for name in ["signOut", "hardSignOutAndResetToGuest"] {
            let body = try #require(Self.functionBody(named: name, in: source), "missing \(name)")
            let release = try #require(
                body.range(of: "releasePushTokenBeforeSessionChange()"),
                "\(name) must release the push token"
            )
            let signOut = try #require(body.range(of: "try auth.signOut()"), "\(name) signs out")
            #expect(release.lowerBound < signOut.lowerBound, "\(name) releases before signing out")
        }
        // The local-only detach invalidates the device token (no write to the detached account).
        let detach = try #require(Self.functionBody(named: "detachAnonymousIdentityLocally", in: source))
        let release = try #require(detach.range(of: "releaseDeviceTokenForDetachedIdentity()"))
        let signOut = try #require(detach.range(of: "try auth.signOut()"))
        #expect(release.lowerBound < signOut.lowerBound)
        #expect(!detach.contains("releasePushTokenBeforeSessionChange("))
        let deletion = try #require(Self.functionBody(named: "finalizeDeletedAccountLocally", in: source))
        #expect(deletion.contains("deleteDeviceTokenAfterAccountDeletion()"))
    }

    /// Every call that can REPLACE the session runs inside `replacingSession`.
    @Test func everySessionReplacingSignInRunsThroughTheRule() throws {
        let lines = try Self.authServiceSource().components(separatedBy: "\n")
        let replacers = [
            "auth.signIn(withEmail:",
            "auth.signIn(with: credential)",
            "auth.signIn(withCustomToken:",
            "auth.createUser(withEmail:",
            "auth.signInAnonymously()",
        ]
        var found = 0
        for (index, line) in lines.enumerated() where replacers.contains(where: line.contains) {
            found += 1
            let window = lines[max(0, index - 3)..<index].joined(separator: "\n")
            #expect(window.contains("replacingSession"), "unguarded session replacement: \(line)")
        }
        // signIn(email), Google, Apple, custom token, createUser ×2, anonymous.
        #expect(found == 7)
    }

    /// The same-uid guarantee: linking a credential to the live anonymous user keeps the uid,
    /// so no `link(with:` call may run inside `replacingSession` (which releases the token).
    @Test func credentialLinksStayOutsideTheReplacingRule() throws {
        let lines = try Self.authServiceSource().components(separatedBy: "\n")
        var found = 0
        for (index, line) in lines.enumerated() where line.contains(".link(with:") {
            found += 1
            let window = lines[max(0, index - 8)..<index].joined(separator: "\n")
            #expect(!window.contains("replacingSession"), "a link runs inside replacingSession: \(line)")
        }
        // createAccount's anonymous link, Google, Apple, linkPlatformCredential.
        #expect(found == 4)
    }

    /// One entry point: the old per-path clear is gone.
    @Test func theOldPerPathClearIsGone() throws {
        #expect(!(try Self.authServiceSource().contains("clearTokenForSignOut")))
    }
}

// MARK: - N1: Apple sign-in asks for no name

@MainActor
struct AppleSignInNameScopeTests {

    @Test func signInRequestsEmailOnly() {
        #expect(FirebaseAuthService.appleSignInScopes == [.email])
        #expect(!FirebaseAuthService.appleSignInScopes.contains(.fullName))
    }

    @Test func noAppleNameReachesACredentialOrADisplayName() throws {
        let source = try SessionEndPathPinTests.authServiceSource()
        #expect(!source.contains(".fullName, .email"))
        #expect(!source.contains("appleIDCredential.fullName"))
        #expect(!source.contains("fullName: appleIDCredential"))
    }
}

// MARK: - N3: no phone path

@MainActor
struct NoPhonePathTests {

    /// Nothing in the app assigns a phone number other than nil (the scrubs). `Model/` holds
    /// the stored `AppUser` / `LinkedPlatform` shape (frozen schema), whose initializers only
    /// copy their own parameter — and no caller passes one any more.
    @Test func nothingSetsAPhoneNumber() throws {
        let sources = try EgressTripwireTests.appSources()
        // The lookahead sits right after `=` so that backtracking over the spaces cannot
        // turn `= nil` into a match; `==` comparisons are not assignments.
        let assignment = try Regex(#"\.phoneNumber\s*=(?!=)(?!\s*nil\b)"#)
        for (path, text) in sources where !path.hasPrefix("Model/") {
            for line in text.components(separatedBy: "\n") {
                let code = line.components(separatedBy: "//").first ?? line
                #expect(code.firstMatch(of: assignment) == nil, "\(path): \(line)")
            }
        }
    }

    @Test func noProviderPhoneIsCopied() throws {
        let source = try SessionEndPathPinTests.authServiceSource()
        #expect(!source.contains("providerData.phoneNumber"))
        #expect(!source.contains("phoneNumber: user.phoneNumber"))
    }

    /// The defensive strip of a stale top-level `phoneNumber` on old user documents stays.
    @Test func theStalePhoneFieldIsStillStripped() throws {
        let source = try SessionEndPathPinTests.authServiceSource()
        #expect(source.contains(#"data["phoneNumber"] = FieldValue.delete()"#))
    }
}
