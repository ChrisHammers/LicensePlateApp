//
//  AchievementProgressPersistence.swift
//  LicensePlateApp
//
//  Merges resolver output with saved unlock records (local rows and the server's).
//  Earned is sticky: a saved record keeps an achievement unlocked whatever the evaluator says today.
//

import Foundation

enum AchievementProgressPersistence {

    static func mergedRecords(
        local: [String: UserAchievementRecord],
        remote: [String: UserAchievementRecord]
    ) -> [String: UserAchievementRecord] {
        var merged = local
        for (id, remoteRecord) in remote {
            merged[id] = remoteRecord
        }
        return merged
    }

    static func applyPersistedRecords(
        statuses: [String: AchievementStatus],
        local: [String: UserAchievementRecord],
        remote: [String: UserAchievementRecord] = [:]
    ) -> [String: AchievementStatus] {
        applyPersistedRecords(
            statuses: statuses,
            persisted: mergedRecords(local: local, remote: remote)
        )
    }

    static func applyPersistedRecords(
        statuses: [String: AchievementStatus],
        persisted: [String: UserAchievementRecord]
    ) -> [String: AchievementStatus] {
        guard !persisted.isEmpty else { return statuses }
        var merged = statuses
        for (id, var status) in merged {
            guard let record = persisted[id] else { continue }
            if !status.isUnlocked {
                status.isUnlocked = true
                status.isUnlockedByRecordOnly = true
            }
            status.progress = max(status.progress, record.lastProgress)
            if !record.isBackfilled {
                status.unlockedDate = record.unlockedAt
            }
            merged[id] = status
        }
        return merged
    }

    /// The one answer to "which achievements has this player earned": unlocked now, or recorded
    /// before (a record of an achievement that was switched off since then still counts).
    static func earnedIds(
        statuses: [String: AchievementStatus],
        local: [String: UserAchievementRecord],
        remote: [String: UserAchievementRecord] = [:]
    ) -> Set<String> {
        Set(statuses.filter { $0.value.isUnlocked }.keys)
            .union(persistedAchievementIds(local: local, remote: remote))
    }

    static func persistedAchievementIds(
        local: [String: UserAchievementRecord],
        remote: [String: UserAchievementRecord] = [:]
    ) -> Set<String> {
        Set(mergedRecords(local: local, remote: remote).keys)
    }

    static func persistedAchievementIds(_ persisted: [String: UserAchievementRecord]) -> Set<String> {
        Set(persisted.keys)
    }

    static func filterNotYetPersisted(_ achievementIds: [String], persistedIds: Set<String>) -> [String] {
        achievementIds.filter { !persistedIds.contains($0) }
    }
}
