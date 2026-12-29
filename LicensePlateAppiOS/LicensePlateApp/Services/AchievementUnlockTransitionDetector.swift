//
//  AchievementUnlockTransitionDetector.swift
//  LicensePlateApp
//
//  Pure diff detection for achievement unlocks and rank-ups.
//

import Foundation

struct AchievementProgressSnapshot: Equatable, Sendable {
    var statuses: [String: AchievementStatus]
    var rankLevel: Int
    var totalXp: Int
}

enum AchievementUnlockTransitionDetector {

    /// Achievement ids that transitioned from locked to unlocked.
    static func newlyUnlockedAchievementIds(
        previous: [String: AchievementStatus]?,
        next: [String: AchievementStatus]
    ) -> [String] {
        guard let previous else { return [] }
        return next.compactMap { id, status in
            guard status.isUnlocked else { return nil }
            let wasUnlocked = previous[id]?.isUnlocked ?? false
            return wasUnlocked ? nil : id
        }
        .sorted()
    }

    /// Every rank level passed, in order; empty when the level did not go up.
    static func rankUpLevels(previous: Int?, nextLevel: Int) -> [Int] {
        guard let previous, nextLevel > previous else { return [] }
        return Array((previous + 1)...nextLevel)
    }
}

enum AchievementProgressSnapshotBuilder {

    @MainActor
    static func build(
        totalXp: Int,
        catalogProvider: ProgressionCatalogProviding = ProgressionCatalogProvider.shared,
        inputs: AchievementProgressInputs,
        persistedRecords: [String: UserAchievementRecord] = [:],
        localPersistedRecords: [String: UserAchievementRecord] = [:],
        remotePersistedRecords: [String: UserAchievementRecord] = [:]
    ) -> AchievementProgressSnapshot {
        let catalog = catalogProvider.current
        let ladder = ProgressionCatalogProjection.rankLadder(from: catalog)
        let xp = max(0, totalXp)
        let computed = AchievementProgressResolver.statuses(
            for: catalog.activeAchievements,
            inputs: inputs
        )
        let mergedPersisted: [String: UserAchievementRecord]
        if !persistedRecords.isEmpty {
            mergedPersisted = persistedRecords
        } else {
            mergedPersisted = AchievementProgressPersistence.mergedRecords(
                local: localPersistedRecords,
                remote: remotePersistedRecords
            )
        }
        let statuses = AchievementProgressPersistence.applyPersistedRecords(
            statuses: computed,
            persisted: mergedPersisted
        )
        return AchievementProgressSnapshot(
            statuses: statuses,
            rankLevel: ladder.currentRank(xp: xp).level,
            totalXp: xp
        )
    }
}
