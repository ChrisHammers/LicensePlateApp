//
//  UserAchievementRepositoryTests.swift
//  LicensePlateAppTests
//

import Combine
import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

@MainActor
struct UserAchievementRepositoryTests {

    private func makeRepository() throws -> UserAchievementRepository {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
        let repo = UserAchievementRepository.shared
        repo.setModelContext(ModelContext(container))
        return repo
    }

    @Test func backfillIfMissingInsertsOnce() throws {
        let repo = try makeRepository()
        #expect(try repo.backfillIfMissing(userId: "u1", achievementId: "first_win", lastProgress: 1))
        #expect(try !repo.backfillIfMissing(userId: "u1", achievementId: "first_win", lastProgress: 1))
        let records = try repo.fetchRecords(forUserId: "u1")
        #expect(records["first_win"]?.isBackfilled == true)
        #expect(records["first_win"]?.lastProgress == 1)
    }

    @Test func recordUnlockReplacesBackfilledRowWithKnownDate() throws {
        let repo = try makeRepository()
        _ = try repo.backfillIfMissing(userId: "u1", achievementId: "trips_10", lastProgress: 10)
        let unlockDate = Date(timeIntervalSince1970: 1_700_000_000)
        try repo.recordUnlock(userId: "u1", achievementId: "trips_10", unlockedAt: unlockDate, lastProgress: 10)
        let record = try #require(try repo.fetchRecords(forUserId: "u1")["trips_10"])
        #expect(record.isBackfilled == false)
        #expect(record.unlockedAt == unlockDate)
    }

    @Test func fetchRecordIdsReturnsAchievementKeys() throws {
        let repo = try makeRepository()
        _ = try repo.backfillIfMissing(userId: "u1", achievementId: "family", lastProgress: 1)
        let ids = try repo.fetchRecordIds(forUserId: "u1")
        #expect(ids == ["family"])
    }

    // MARK: - updateProgressIfUnlocked writes only a rise

    /// How often the repository announced a change while `body` ran. `objectWillChange.send()`
    /// delivers synchronously, so the count is complete when `body` returns.
    private func announcements(
        of repo: UserAchievementRepository,
        during body: () throws -> Void
    ) rethrows -> Int {
        var count = 0
        let cancellable = repo.objectWillChange.sink { count += 1 }
        defer { cancellable.cancel() }
        try body()
        return count
    }

    @Test func updateProgressWithTheSavedNumberAnnouncesNothing() throws {
        let repo = try makeRepository()
        _ = try repo.backfillIfMissing(userId: "u1", achievementId: "explorer_10", lastProgress: 10)
        let count = try announcements(of: repo) {
            try repo.updateProgressIfUnlocked(userId: "u1", achievementId: "explorer_10", lastProgress: 10)
        }
        #expect(count == 0)
        #expect(try repo.fetchRecords(forUserId: "u1")["explorer_10"]?.lastProgress == 10)
    }

    @Test func updateProgressWithALowerNumberKeepsTheSavedOne() throws {
        let repo = try makeRepository()
        _ = try repo.backfillIfMissing(userId: "u1", achievementId: "explorer_10", lastProgress: 10)
        let count = try announcements(of: repo) {
            try repo.updateProgressIfUnlocked(userId: "u1", achievementId: "explorer_10", lastProgress: 7)
        }
        #expect(count == 0)
        #expect(try repo.fetchRecords(forUserId: "u1")["explorer_10"]?.lastProgress == 10)
    }

    @Test func updateProgressWithAHigherNumberSavesItAndAnnouncesOnce() throws {
        let repo = try makeRepository()
        _ = try repo.backfillIfMissing(userId: "u1", achievementId: "explorer_10", lastProgress: 10)
        let count = try announcements(of: repo) {
            try repo.updateProgressIfUnlocked(userId: "u1", achievementId: "explorer_10", lastProgress: 12)
        }
        #expect(count == 1)
        #expect(try repo.fetchRecords(forUserId: "u1")["explorer_10"]?.lastProgress == 12)
    }

    /// `AchievementUnlockCelebrationService` answers every announcement of this repository with a
    /// refresh, and every refresh ends by writing the progress of each unlocked achievement again.
    /// A write of an unchanged number that still announced kept that going without end (about 11
    /// rounds a second on every screen, found 2026-12-20). This listener does what the service
    /// does; it must hear the one real rise and then nothing.
    @Test func aListenerThatWritesTheSameProgressBackSettles() throws {
        let repo = try makeRepository()
        _ = try repo.backfillIfMissing(userId: "u1", achievementId: "explorer_10", lastProgress: 10)
        var rounds = 0
        let cancellable = repo.objectWillChange.sink {
            rounds += 1
            // Bounded, so a regression fails this test instead of recursing without end.
            guard rounds < 25 else { return }
            try? repo.updateProgressIfUnlocked(userId: "u1", achievementId: "explorer_10", lastProgress: 12)
        }
        defer { cancellable.cancel() }
        try repo.updateProgressIfUnlocked(userId: "u1", achievementId: "explorer_10", lastProgress: 12)
        #expect(rounds == 1)
        #expect(try repo.fetchRecords(forUserId: "u1")["explorer_10"]?.lastProgress == 12)
    }
}

struct AchievementProgressPersistenceTests {

    @Test func applyPersistedRecordsSetsKnownUnlockDate() {
        let computed: [String: AchievementStatus] = [
            "first_win": AchievementStatus(isUnlocked: true, progress: 1)
        ]
        let persisted: [String: UserAchievementRecord] = [
            "first_win": UserAchievementRecord(
                userId: "u1",
                achievementId: "first_win",
                unlockedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastProgress: 1,
                isBackfilled: false,
                storedXpReward: nil
            )
        ]
        let merged = AchievementProgressPersistence.applyPersistedRecords(
            statuses: computed,
            persisted: persisted
        )
        #expect(merged["first_win"]?.unlockedDate == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func applyPersistedRecordsSkipsDateForBackfilledRows() {
        let computed: [String: AchievementStatus] = [
            "trips_10": AchievementStatus(isUnlocked: true, progress: 10)
        ]
        let persisted: [String: UserAchievementRecord] = [
            "trips_10": UserAchievementRecord(
                userId: "u1",
                achievementId: "trips_10",
                unlockedAt: .now,
                lastProgress: 10,
                isBackfilled: true,
                storedXpReward: nil
            )
        ]
        let merged = AchievementProgressPersistence.applyPersistedRecords(
            statuses: computed,
            persisted: persisted
        )
        #expect(merged["trips_10"]?.unlockedDate == nil)
    }

    /// Earned is sticky: the Royale achievement after the plan ended keeps its state and its item.
    @MainActor @Test func aSavedRecordKeepsAnAchievementAndItsItem() throws {
        var catalog = ProgressionCatalog.bundledFile
        let index = try #require(catalog.achievements.firstIndex { $0.id == "royale" })
        let item = ProgressionCatalogItemRef(kind: .licenseStyle, id: "carbon")
        catalog.rankLadder.ranks.indices.forEach { catalog.rankLadder.ranks[$0].unlocks = [] }
        catalog.achievements[index].item = item
        catalog.achievements[index].secret = true

        let computed = ["royale": AchievementStatus(), "family": AchievementStatus()]
        let records = [
            "royale": UserAchievementRecord(
                userId: "u1",
                achievementId: "royale",
                unlockedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastProgress: 1,
                isBackfilled: false,
                storedXpReward: nil
            )
        ]
        // The record may be the local row or the server's.
        let none: [String: UserAchievementRecord] = [:]
        for (local, remote) in [(records, none), (none, records)] {
            let merged = AchievementProgressPersistence.applyPersistedRecords(
                statuses: computed, local: local, remote: remote
            )
            #expect(merged["royale"]?.isUnlocked == true)
            #expect(merged["royale"]?.isUnlockedByRecordOnly == true)
            #expect(merged["family"]?.isUnlocked == false)

            let earned = AchievementProgressPersistence.earnedIds(statuses: merged, local: local, remote: remote)
            #expect(earned == ["royale"])
            #expect(catalog.listedAchievements(earnedIds: earned).contains { $0.id == "royale" })

            let grants = ProgressionItemGrants(catalog: catalog, rankLevel: 1, earnedAchievementIds: earned)
            #expect(LicenseCosmeticStore.computeOwnedIDs(grants: grants, isUnlocked: { _ in false }).contains("carbon"))
        }
    }

    @Test func applyPersistedRecordsPrefersRemoteUnlockDate() {
        let computed: [String: AchievementStatus] = [
            "first_win": AchievementStatus(isUnlocked: true, progress: 1)
        ]
        let local: [String: UserAchievementRecord] = [
            "first_win": UserAchievementRecord(
                userId: "u1",
                achievementId: "first_win",
                unlockedAt: Date(timeIntervalSince1970: 1_000),
                lastProgress: 1,
                isBackfilled: true,
                storedXpReward: nil
            )
        ]
        let remote: [String: UserAchievementRecord] = [
            "first_win": UserAchievementRecord(
                userId: "u1",
                achievementId: "first_win",
                unlockedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastProgress: 1,
                isBackfilled: false,
                storedXpReward: nil
            )
        ]
        let merged = AchievementProgressPersistence.applyPersistedRecords(
            statuses: computed,
            local: local,
            remote: remote
        )
        #expect(merged["first_win"]?.unlockedDate == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func mergedRecordsRemoteOverridesLocal() {
        let local: [String: UserAchievementRecord] = [
            "trips_10": UserAchievementRecord(
                userId: "u1",
                achievementId: "trips_10",
                unlockedAt: .now,
                lastProgress: 10,
                isBackfilled: true,
                storedXpReward: nil
            )
        ]
        let remote: [String: UserAchievementRecord] = [
            "trips_10": UserAchievementRecord(
                userId: "u1",
                achievementId: "trips_10",
                unlockedAt: Date(timeIntervalSince1970: 1_700_000_000),
                lastProgress: 10,
                isBackfilled: false,
                storedXpReward: nil
            )
        ]
        let merged = AchievementProgressPersistence.mergedRecords(local: local, remote: remote)
        #expect(merged["trips_10"]?.isBackfilled == false)
    }

    @Test func filterNotYetPersistedExcludesStoredIds() {
        let ids = ["first_win", "trips_10", "family"]
        let filtered = AchievementProgressPersistence.filterNotYetPersisted(ids, persistedIds: ["trips_10"])
        #expect(filtered == ["first_win", "family"])
    }
}
