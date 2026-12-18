//
//  GameplaySyncOnSignInPolicyTests.swift
//  LicensePlateAppTests
//
//  SRS L99 (2026-12-18): when the player's identity changes, the queue is flushed only for a
//  signed-in Firebase uid, online, and not detached.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct GameplaySyncOnSignInPolicyTests {

    @Test(arguments: [
        // (firebaseUid, isOnline, isIdentityDetached, flushes)
        ("uid-1" as String?, true, false, true),
        ("uid-1" as String?, false, false, false),
        ("uid-1" as String?, true, true, false),
        ("uid-1" as String?, false, true, false),
        (nil as String?, true, false, false),
        (nil as String?, false, false, false),
        ("" as String?, true, false, false),
    ])
    func decisionTable(_ row: (String?, Bool, Bool, Bool)) {
        let (firebaseUid, isOnline, isIdentityDetached, flushes) = row
        #expect(GameplaySyncOnSignInPolicy.flushesQueueWhenIdentityChanges(
            firebaseUid: firebaseUid,
            isOnline: isOnline,
            isIdentityDetached: isIdentityDetached
        ) == flushes)
    }

    @Test(arguments: [
        // (reportedUid, wasBeingProvisionedAtStart, currentAuthUid, isIdentityDetached, flushes)
        ("uid-1" as String?, false, "uid-1" as String?, false, true),
        ("uid-1" as String?, true, "uid-1" as String?, false, false),
        ("uid-1" as String?, false, "uid-2" as String?, false, false),
        ("uid-1" as String?, false, nil as String?, false, false),
        ("uid-1" as String?, false, "uid-1" as String?, true, false),
        ("uid-1" as String?, true, "uid-2" as String?, true, false),
        (nil as String?, false, nil as String?, false, false),
        (nil as String?, false, "uid-1" as String?, false, false),
    ])
    func heldNoSignInFlushTable(_ row: (String?, Bool, String?, Bool, Bool)) {
        let (reportedUid, wasBeingProvisionedAtStart, currentAuthUid, isIdentityDetached, flushes) = row
        #expect(GameplaySyncOnSignInPolicy.flushesHeldNoSignInRowsWhenFirebaseReportsUser(
            reportedUid: reportedUid,
            wasBeingProvisionedAtStart: wasBeingProvisionedAtStart,
            currentAuthUid: currentAuthUid,
            isIdentityDetached: isIdentityDetached
        ) == flushes)
    }
}

/// Source pins: the two call sites only collect the inputs and call the policy.
@MainActor
struct GameplaySyncOnSignInCallSitePinTests {

    private static func code(_ path: String) throws -> String {
        let sources = try EgressTripwireTests.appSources()
        let source = try #require(sources[path], "missing \(path)")
        return source.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    private static func expectInOrder(_ items: [String], in text: String, _ label: String) {
        var cursor = text.startIndex
        for item in items {
            guard let range = text.range(of: item, range: cursor..<text.endIndex) else {
                Issue.record("\(label): `\(item)` missing or out of order")
                return
            }
            cursor = range.upperBound
        }
    }

    /// The auth handler reads the provisioning set BEFORE the load, then asks the policy after the
    /// postures and flushes only on its answer.
    @Test func theAuthHandlerAsksThePolicy() throws {
        let source = try Self.code("Services/FirebaseAuthService.swift")
        let body = try #require(SessionEndPathPinTests.functionBody(named: "handleAuthStateChange", in: source))
        Self.expectInOrder([
            "let provisioningUid = user.map { uidsBeingProvisionedLocally.contains($0.uid) } ?? true",
            "await loadUserFromFirebase(firebaseUser)",
            "ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)",
            "let reportedUid = user?.uid",
            "if GameplaySyncOnSignInPolicy.flushesHeldNoSignInRowsWhenFirebaseReportsUser(",
            "reportedUid: reportedUid,",
            "wasBeingProvisionedAtStart: provisioningUid,",
            "currentAuthUid: auth.currentUser?.uid,",
            "isIdentityDetached: reportedUid.map { AgeGateStore.shared.isIdentityDetached($0) } ?? false",
            ") {",
            "await SyncCoordinator.shared.flushGameplayHeldForNoSignIn()",
        ], in: body, "handleAuthStateChange")
        #expect(body.components(separatedBy: "flushGameplayHeldForNoSignIn()").count == 2, "one flush call")
    }

    /// RootView asks the policy with the real online state and the real detached answer.
    @Test func rootViewAsksThePolicyWithTheRealOnlineState() throws {
        let source = try Self.code("App Shell/RootView.swift")
        Self.expectInOrder([
            "let firebaseUid = authService.currentUser?.firebaseUID",
            "if GameplaySyncOnSignInPolicy.flushesQueueWhenIdentityChanges(",
            "firebaseUid: firebaseUid,",
            "isOnline: authService.isOnline,",
            "isIdentityDetached: firebaseUid.map { AgeGateStore.shared.isIdentityDetached($0) } ?? false",
            ") {",
            "Task { await SyncCoordinator.shared.processPendingSyncItems() }",
        ], in: source, "RootView")
        #expect(source.components(separatedBy: "GameplaySyncOnSignInPolicy.").count == 2, "one policy call")
    }
}
