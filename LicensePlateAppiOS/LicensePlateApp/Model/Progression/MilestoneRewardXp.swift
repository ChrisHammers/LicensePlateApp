//
//  MilestoneRewardXp.swift
//  LicensePlateApp
//
//  SRS L145 (owner 2026-12-31): a milestone's reward XP counts on this phone at once, as XP the
//  server has not recorded yet, the way a find's XP does (OD-16: the phone decides, shows and
//  counts; the server records). One row in the phone's XP list per milestone.
//
//  The row stops counting when the server's progress record carries the mark of the payment,
//  `achievement_xp|v1|<uid>|<milestone>` (`achievementUnlockScopeKey` in
//  `functions/src/progressionCore.ts`). The server writes that mark in the same update in which its
//  total grows by the reward, so the shown number does not move at the payment (OD-17). A milestone
//  the server does not confirm keeps its XP on this phone as not synced.
//
//  Pure. The row is written by `AchievementUnlockCelebrationService`; the total reads it through
//  `LedgerPendingXpTotals`, the toast through `XpServerScopeKey.mirrored(for:)`.
//

import Foundation

enum MilestoneRewardXp {

    static let sourceEventType = "achievement_unlock"

    /// The server's mark of the payment, byte for byte.
    static func serverScopeKey(userId: String, achievementId: String) -> String {
        "achievement_xp|v1|\(userId)|\(achievementId)"
    }

    /// The row for one milestone. `nil` when there is nothing to count: a milestone without reward
    /// XP (Founder, Royale, Gold), or no player.
    static func row(
        userId: String,
        achievementId: String,
        xpReward: Int,
        now: Date = .now
    ) -> XpLedgerEvent? {
        guard !userId.isEmpty, !achievementId.isEmpty, xpReward > 0 else { return nil }
        return XpLedgerEvent(
            userId: userId,
            sessionId: XpLedgerGlobalScope.sessionId,
            gameInstanceId: XpLedgerGlobalScope.gameInstanceId,
            sourceEventId: "\(sourceEventType)|\(achievementId)",
            sourceEventType: sourceEventType,
            itemId: achievementId,
            grantKind: .milestoneUnlock,
            status: .final,
            xpDelta: xpReward,
            reasonCode: .milestoneUnlock,
            xpUniquenessKey: XpUniquenessKey(
                userId: userId,
                sessionId: XpLedgerGlobalScope.sessionId,
                gameInstanceId: XpLedgerGlobalScope.gameInstanceId,
                itemId: achievementId,
                xpCategory: .milestoneUnlock
            ).storageString,
            createdAt: now
        )
    }

    /// True for a row that `row(userId:achievementId:xpReward:now:)` built. The streak's daily XP
    /// and the shared-recap mark use the same grant kind with their own reasons.
    static func isRewardRow(_ row: XpLedgerEvent) -> Bool {
        row.grantKind == .milestoneUnlock && row.reasonCode == .milestoneUnlock
    }

    /// The milestones that are owed a row now, sorted by id.
    ///
    /// - A milestone unlocked in this very check gets its row at once, with or without a network.
    /// - One unlocked earlier (before this build, or taken over without a pop-up after a reinstall)
    ///   gets it only once the server's own record has arrived: until then a milestone the server
    ///   paid long ago would look unpaid.
    /// - None for a milestone the server has paid, for one without reward XP, or for one that has
    ///   its row already.
    static func idsOwedARow(
        unlockedIds: Set<String>,
        unlockedNowIds: Set<String>,
        xpRewardById: [String: Int],
        userId: String,
        serverScopeKeys: Set<String>,
        serverRecordArrived: Bool,
        rows: [XpLedgerEvent]
    ) -> [String] {
        guard !userId.isEmpty else { return [] }
        let idsWithARow = Set(
            rows.lazy
                .filter { $0.userId == userId && isRewardRow($0) && $0.status != .voided }
                .map(\.itemId)
        )
        return unlockedIds.union(unlockedNowIds)
            .filter { id in
                guard (xpRewardById[id] ?? 0) > 0, !idsWithARow.contains(id) else { return false }
                guard !serverScopeKeys.contains(serverScopeKey(userId: userId, achievementId: id)) else {
                    return false
                }
                return serverRecordArrived || unlockedNowIds.contains(id)
            }
            .sorted()
    }
}
