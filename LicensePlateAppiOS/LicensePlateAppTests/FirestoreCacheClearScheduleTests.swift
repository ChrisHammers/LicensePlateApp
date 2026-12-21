//
//  FirestoreCacheClearScheduleTests.swift
//  LicensePlateAppTests
//
//  Security finding I-6 (owner 2026-12-21): after a hard sign-out or an account deletion the
//  Firestore disk cache is marked, and the next start clears it before anything uses
//  Firestore. These tests pin the mark, the clear, and that a failed clear is kept for the
//  next start. The real `clearPersistence` is checked on a simulator, not here.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct FirestoreCacheClearScheduleTests {

    private func freshDefaults() -> UserDefaults {
        let name = "FirestoreCacheClearScheduleTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func nothingIsClearedWhenNothingWasMarked() {
        let defaults = freshDefaults()
        var clearCalls = 0
        FirestoreCacheClearSchedule.clearIfPending(defaults: defaults) { done in
            clearCalls += 1
            done(nil)
        }
        #expect(clearCalls == 0)
    }

    @Test func aMarkIsClearedOnceAndThenForgotten() {
        let defaults = freshDefaults()
        FirestoreCacheClearSchedule.markForNextLaunch(defaults: defaults)
        #expect(FirestoreCacheClearSchedule.isPending(defaults: defaults))

        var clearCalls = 0
        FirestoreCacheClearSchedule.clearIfPending(defaults: defaults) { done in
            clearCalls += 1
            done(nil)
        }
        #expect(clearCalls == 1)
        #expect(!FirestoreCacheClearSchedule.isPending(defaults: defaults))

        FirestoreCacheClearSchedule.clearIfPending(defaults: defaults) { done in
            clearCalls += 1
            done(nil)
        }
        #expect(clearCalls == 1)
    }

    @Test func aFailedClearStaysMarkedForTheNextStart() {
        let defaults = freshDefaults()
        FirestoreCacheClearSchedule.markForNextLaunch(defaults: defaults)
        let failure = NSError(domain: "FIRFirestoreErrorDomain", code: 9, userInfo: nil)
        FirestoreCacheClearSchedule.clearIfPending(defaults: defaults) { done in
            done(failure)
        }
        #expect(FirestoreCacheClearSchedule.isPending(defaults: defaults))
    }

    /// Both ways an account leaves the device mark the cache: the hard sign-out / deletion
    /// purge, and the detach when the account was deleted elsewhere. Read from the source,
    /// because running either purge here would wipe the test host's shared stores.
    @Test func bothPurgesMarkTheCacheFirst() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let source = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LicensePlateApp/Services/LocalUserDataPurgeService.swift")
        let text = try String(contentsOf: source, encoding: .utf8)

        for signature in [
            "func purgeAllLocalUserData(oldUserId: String) throws {",
            "func purgeSocialStateForDetachedIdentity() {",
        ] {
            let start = try #require(text.range(of: signature))
            let body = text[start.upperBound...]
            let mark = try #require(body.range(of: "FirestoreCacheClearSchedule.markForNextLaunch()"))
            let firstStatementAfterComments = body
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { !$0.hasPrefix("//") }
            #expect(firstStatementAfterComments == "FirestoreCacheClearSchedule.markForNextLaunch()")
            #expect(body.distance(from: body.startIndex, to: mark.lowerBound) < 400)
        }
    }
}
