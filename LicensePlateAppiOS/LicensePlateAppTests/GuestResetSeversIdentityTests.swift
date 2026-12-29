//
//  GuestResetSeversIdentityTests.swift
//  LicensePlateAppTests
//
//  SRS §3.1.1 item 8 (owner-found repeatedly; root-caused 2026-09-07): choosing "Continue as
//  Guest" over a restored account reset the local row IN PLACE, leaving it addressable by the
//  old account's uid (`id == firebaseUID` for cloud rows). `UserRepository.cacheUsers` upserts
//  by id, so the next peer-profile refresh that included that account rewrote the "fresh
//  guest" back into it. A reset guest must be unreachable by the old uid.
//

import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

@MainActor
struct GuestResetSeversIdentityTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [config]
        )
        return ModelContext(container)
    }

    @Test func resetGuestIsNoLongerAddressableByTheOldAccount() throws {
        let ctx = try makeContext()
        let auth = FirebaseAuthService()
        auth.setModelContext(ctx)

        let restored = AppUser(
            id: "old-uid-chrishamm",
            userName: "ChrisHamm",
            email: "chris@example.com",
            deviceIdentifier: "device",
            isUsernameManuallyChanged: true,
            firebaseUID: "old-uid-chrishamm"
        )
        restored.avatarId = "avatar_chris"
        ctx.insert(restored)
        try ctx.save()
        auth.currentUser = restored

        try auth.resetLocalUserToGuest()

        // Identity fields are gone, and the generated name is not the old one.
        #expect(restored.firebaseUID == nil)
        #expect(restored.email == nil)
        #expect(restored.userName != "ChrisHamm")
        #expect(restored.isUsernameManuallyChanged == false)
        #expect(restored.avatarId != nil)

        // The row can no longer be found by the old account's uid — so a peer-profile
        // merge for that uid cannot land on the guest.
        let oldId = "old-uid-chrishamm"
        let byId = try ctx.fetch(FetchDescriptor<AppUser>(predicate: #Predicate { $0.id == oldId }))
        let byUid = try ctx.fetch(FetchDescriptor<AppUser>(predicate: #Predicate { $0.firebaseUID == oldId }))
        #expect(byId.isEmpty)
        #expect(byUid.isEmpty)
        #expect(auth.currentUser?.id != oldId)
    }

    /// A signed-up account's row as the launch hydrates it: old profile fields, no device
    /// identifier (the server record never holds one).
    private func insertHandedBackSignedUpRow(in ctx: ModelContext, oldDate: Date) throws -> AppUser {
        let row = AppUser(
            id: "old-signed-up-uid",
            userName: "AdultName",
            email: "adult@example.com",
            isUsernameManuallyChanged: true,
            firebaseUID: "old-signed-up-uid"
        )
        row.createdAt = oldDate
        row.wasEverInFamily = true
        row.equippedLicenseCosmeticId = "license_old"
        row.equippedBadgeId = "badge_old"
        row.equippedRingId = "ring_old"
        row.equippedAvatarVariantId = "color_old"
        row.isEmailPublic = true
        row.isPhonePublic = true
        row.isRetiredGeneral = true
        row.friendCount = 7
        ctx.insert(row)
        try ctx.save()
        return row
    }

    /// SRS L95 / L101 (owner 2026-12-17, "Lets do the small change"): the exit of a handed-back
    /// signed-up account makes the same clean start as the guest door. A simulator run showed
    /// the new player keeping the old account's creation date and other profile fields.
    @Test func theResetDiscardsTheOldAccountsProfile() throws {
        let ctx = try makeContext()
        let auth = FirebaseAuthService()
        auth.setModelContext(ctx)
        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let row = try insertHandedBackSignedUpRow(in: ctx, oldDate: oldDate)
        auth.currentUser = row
        let before = Date.now

        try auth.resetLocalUserToGuest()

        #expect(row.createdAt >= before)
        #expect(row.wasEverInFamily == false)
        #expect(row.equippedLicenseCosmeticId == nil)
        #expect(row.equippedBadgeId == nil)
        #expect(row.equippedRingId == nil)
        #expect(row.equippedAvatarVariantId == nil)
        #expect(row.isEmailPublic == false)
        #expect(row.isPhonePublic == false)
        #expect(row.isRetiredGeneral == false)
        #expect(row.friendCount == 0)
        #expect(row.id != "old-signed-up-uid")
        #expect(row.firebaseUID == nil)
        #expect(row.email == nil)
    }

    /// SRS L97 (2026-12-17): the row is tied to this phone, so the next start with no sign-in
    /// finds the same player (a simulator run showed a different player come back).
    @Test func theResetTiesTheRowToThisPhone() throws {
        let ctx = try makeContext()
        let auth = FirebaseAuthService()
        auth.setModelContext(ctx)
        let row = try insertHandedBackSignedUpRow(in: ctx, oldDate: .distantPast)
        auth.currentUser = row
        #expect(row.deviceIdentifier == nil)

        try auth.resetLocalUserToGuest()

        #expect(row.deviceIdentifier == DeviceIdentifier.getDeviceIdentifier())
    }

    /// SRS L103 (2026-12-17; replaces the L97 test "the reset does not take the phone from
    /// another row", which pinned the L103 fault itself): when ANOTHER row holds this phone's
    /// identifier (the first guest of this first run), the reset takes it from that row and
    /// ties the reset row, so the next start with no sign-in finds the player who left the
    /// sign-in. The drop path's guard (`bindKeptRowToThisDevice` alone) is unchanged.
    @Test func theResetTakesThePhoneFromTheFirstGuestRow() throws {
        let ctx = try makeContext()
        let auth = FirebaseAuthService()
        auth.setModelContext(ctx)
        let deviceId = DeviceIdentifier.getDeviceIdentifier()
        let holder = AppUser(id: "phone-holder", userName: "Holder", deviceIdentifier: deviceId)
        ctx.insert(holder)
        let row = try insertHandedBackSignedUpRow(in: ctx, oldDate: .distantPast)
        auth.currentUser = row

        try auth.resetLocalUserToGuest()

        #expect(row.deviceIdentifier == deviceId)
        #expect(holder.deviceIdentifier == nil)
        let found = try ctx.fetch(
            FetchDescriptor<AppUser>(predicate: #Predicate<AppUser> { $0.deviceIdentifier == deviceId })
        )
        #expect(found.count == 1)
        #expect(found.first?.id == row.id)
    }

    // MARK: - SRS L103 (2026-12-17): a sign-in and a leave in the same first run

    /// The first guest row G (made at first launch) holds this phone's identifier; the account
    /// row S (built from the server) holds none. Release then bind on S, with NO save in
    /// between, as `resetLocalUserToGuest` does. Then only S holds the identifier, a copy of
    /// the start-up lookup (`initializeAuthState`, no sign-in branch) finds S, and rows with no
    /// identifier (peer-cache rows) are untouched.
    @Test func releaseThenBindMovesThePhoneToTheKeptRow() throws {
        let ctx = try makeContext()
        let deviceId = "this-phone"
        let firstGuest = AppUser(id: "first-guest", userName: "G", deviceIdentifier: deviceId)
        let signedIn = AppUser(id: "signed-in-row", userName: "S")
        let peer = AppUser(id: "peer-uid", userName: "Peer")
        let otherPhone = AppUser(id: "other-phone-row", userName: "O", deviceIdentifier: "other-phone")
        ctx.insert(firstGuest)
        ctx.insert(signedIn)
        ctx.insert(peer)
        ctx.insert(otherPhone)
        try ctx.save()

        FirebaseAuthService.releaseThisDeviceFromOtherRows(keeping: signedIn, in: ctx, deviceId: deviceId)
        FirebaseAuthService.bindKeptRowToThisDevice(signedIn, in: ctx, deviceId: deviceId)
        try ctx.save()

        #expect(signedIn.deviceIdentifier == deviceId)
        #expect(firstGuest.deviceIdentifier == nil)
        #expect(peer.deviceIdentifier == nil)
        #expect(otherPhone.deviceIdentifier == "other-phone")
        let launchLookup = FetchDescriptor<AppUser>(
            predicate: #Predicate<AppUser> { $0.deviceIdentifier == deviceId }
        )
        let found = try ctx.fetch(launchLookup)
        #expect(found.count == 1)
        #expect(found.first?.id == "signed-in-row")
    }

    /// The row that already holds the identifier keeps it: the release skips the kept row.
    @Test func releaseLeavesTheKeptRowsOwnIdentifier() throws {
        let ctx = try makeContext()
        let row = AppUser(id: "kept", userName: "K", deviceIdentifier: "this-phone")
        ctx.insert(row)
        try ctx.save()

        FirebaseAuthService.releaseThisDeviceFromOtherRows(keeping: row, in: ctx, deviceId: "this-phone")

        #expect(row.deviceIdentifier == "this-phone")
    }

    // MARK: - SRS L101 source pins (2026-12-17)
    //
    // The unit tests above still pass if the purge call is removed or the tie line is moved
    // after the save (review of 08c4b306). These pins read the source, as
    // `SessionEndPathPinTests` does. Whitespace is ignored; order is strict.

    /// The source with every whitespace character removed.
    private static func squeezed(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
            .map(Character.init))
    }

    /// The body of `func <name>(` up to its closing brace at member indentation, squeezed.
    private static func squeezedBody(of name: String) throws -> String {
        let source = try SessionEndPathPinTests.authServiceSource()
        let body = try #require(SessionEndPathPinTests.functionBody(named: name, in: source), "missing \(name)")
        let end = body.range(of: "\n    }\n")?.lowerBound ?? body.endIndex
        return squeezed(String(body[..<end]))
    }

    /// Where `needle` (squeezed) first occurs in `haystack`; fails the test when absent.
    private static func position(of needle: String, in haystack: String) throws -> String.Index {
        try #require(haystack.range(of: squeezed(needle)), "missing: \(needle)").lowerBound
    }

    @Test func pinResetDiscardsTiesBeforeSaveAndPurgesAfter() throws {
        let body = try Self.squeezedBody(of: "resetLocalUserToGuest")
        _ = try Self.position(of: "Self.discardInheritedProfile(of: user)", in: body)
        let bind = try Self.position(of: "Self.bindKeptRowToThisDevice(user, in: modelContext)", in: body)
        let save = try Self.position(of: "try modelContext.save()", in: body)
        let purge = try Self.position(of: "purgeSocialStateForDetachedIdentity()", in: body)
        #expect(bind < save, "the row is tied to this phone before the save")
        #expect(save < purge, "the social rows go after the save")
    }

    /// SRS L103: the identifier is taken from the other rows before the bind and before the
    /// save, in the same function.
    @Test func pinResetReleasesOtherRowsBeforeTheBindAndTheSave() throws {
        let body = try Self.squeezedBody(of: "resetLocalUserToGuest")
        let release = try Self.position(
            of: "Self.releaseThisDeviceFromOtherRows(keeping: user, in: modelContext)", in: body)
        let bind = try Self.position(of: "Self.bindKeptRowToThisDevice(user, in: modelContext)", in: body)
        let save = try Self.position(of: "try modelContext.save()", in: body)
        #expect(release < bind, "the other rows are released before the bind")
        #expect(release < save, "the release is saved with the reset")
    }

    /// SRS L103: the release has one caller, the first-run reset. The drop path
    /// (`detachAnonymousIdentityLocally`) runs at launch over a restored identity and must keep
    /// the L97 guard alone, so it may never take the identifier from another row.
    @Test func pinReleaseIsCalledOnlyByTheReset() throws {
        let source = Self.squeezed(try SessionEndPathPinTests.authServiceSource())
        let uses = source.components(separatedBy: "releaseThisDeviceFromOtherRows(").count - 1
        #expect(uses == 2, "the declaration and the one call in resetLocalUserToGuest")
        let detach = try Self.squeezedBody(of: "detachAnonymousIdentityLocally")
        #expect(!detach.contains("releaseThisDeviceFromOtherRows"), "the drop path does not release")
    }

    @Test func pinLeavingASignedUpSignInRetiresNoIdAndMakesNoAccount() throws {
        let body = try Self.squeezedBody(of: "leaveCredentialedSessionKeepingUnder13Answer")
        #expect(!body.contains("markIdentityDetached"))
        #expect(!body.contains("signInAnonymously"))
        // The guard (2026-12-17): a sign-in still live after the sign-out gets only the
        // answer back, then returns before the reset and the posture.
        let signOut = try Self.position(of: "try? await signOut()", in: body)
        let guardLine = try Self.position(of: "if auth.currentUser != nil {", in: body)
        let rest = body[guardLine...]
        let carry = try #require(rest.range(of: Self.squeezed("store.recordAnswer(")), "answer carried").lowerBound
        let early = try #require(rest.range(of: "return}"), "the guard returns").lowerBound
        let reset = try Self.position(of: "try? resetLocalUserToGuest()", in: body)
        let posture = try Self.position(of: "applyPostures(", in: body)
        #expect(signOut < guardLine)
        #expect(carry < early)
        #expect(early < reset)
        #expect(early < posture)
    }

    @Test func pinTheLeaveRuleIsCheckedBeforeTheDropRule() throws {
        let body = try Self.squeezedBody(of: "applyRecordedAgeAnswerToRestoredIdentity")
        let leave = try Self.position(of: "leavesCredentialedSession(", in: body)
        let drop = try Self.position(of: "requiresLocalDetach(", in: body)
        #expect(leave < drop)
    }

    @Test func pinTheStartCheckRunsBeforeTheSplashTransition() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LicensePlateApp/App Shell/RootView.swift")
        let source = Self.squeezed(try String(contentsOf: url, encoding: .utf8))
        let check = try Self.position(of: "leaveCredentialedSessionForStoredUnder13AnswerAtStartIfNeeded(", in: source)
        let splash = try Self.position(of: "appCoordinator.transitionFromSplash(", in: source)
        #expect(check < splash)
    }
}
