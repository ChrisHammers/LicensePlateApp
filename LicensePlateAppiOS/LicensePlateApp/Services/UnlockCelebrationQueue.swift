//
//  UnlockCelebrationQueue.swift
//  LicensePlateApp
//
//  Which rank and achievement popups are still owed, and in what order they show.
//
//  A popup is written to `RewardDeliveryOutbox` as pending when it is earned and as presented when it
//  is on screen, so closing the app in the middle of a queue loses nothing: the next launch shows
//  the rest. Never twice: a presented id is skipped for good on this account, and in this process
//  whatever the account (`CelebrationProcessPresentationLedger`).
//

import Foundation

@MainActor
final class UnlockCelebrationQueue {

    /// More ranks than this at once share one popup.
    static let maxSeparateRankPopups = 3

    private let presenter: RewardPresenter
    private let outbox: RewardDeliveryOutbox
    /// PROCESS-lifetime, deliberately NOT cleared by `reset()`: the semantic ids (`rank-<level>` /
    /// `ach-<id>`) this process has already shown. The outbox is keyed by uid, so without this a
    /// mid-session identity change (FR-60 provision-at-consent, guest → registered link, FR-84
    /// transfer) could show a popup the user watched seconds earlier again.
    /// ACCEPTED COST: a DIFFERENT account signing in inside this same process does not see an id this
    /// process already showed; its marks are left alone, so its next launch decides. An account
    /// purge clears the ledger, because it also deletes the achievement rows and the outbox marks.
    private var processPresentations = CelebrationProcessPresentationLedger()
    /// Handed to the presenter and not on screen yet.
    private var queuedIds: Set<String> = []
    private var userId: String?

    init(presenter: RewardPresenter, outbox: RewardDeliveryOutbox) {
        self.presenter = presenter
        self.outbox = outbox
    }

    static func semanticId(rankLevel: Int) -> String { "rank-\(rankLevel)" }
    static func semanticId(achievementId: String) -> String { "ach-\(achievementId)" }

    // MARK: - Earned

    /// Owes a popup for a rank just reached; false when it was shown, is owed already, or is history:
    /// a rank at or below one already shown (the shown XP can dip and come back).
    func noteReached(rankLevel: Int, ladder: RankLadder, userId: String) -> Bool {
        let isHistory = ladder.ranks.contains {
            $0.level >= rankLevel && wasShown(rankLevel: $0.level, userId: userId)
        }
        return !isHistory && noteEarned(Self.semanticId(rankLevel: rankLevel), userId: userId)
    }

    /// Owes a popup for an achievement just earned; false when it was shown or is owed already.
    func noteEarned(achievementId: String, userId: String) -> Bool {
        noteEarned(Self.semanticId(achievementId: achievementId), userId: userId)
    }

    private func noteEarned(_ semanticId: String, userId: String) -> Bool {
        guard !processPresentations.contains(semanticId) else {
            CelebrationDiagnostics.log("presented.skip id=\(semanticId) reason=process_presented_set")
            return false
        }
        guard outbox.state(userId: userId, semanticId: semanticId) == nil else { return false }
        outbox.mark(userId: userId, semanticId: semanticId, state: .pending)
        return true
    }

    func wasShown(achievementId: String, userId: String) -> Bool {
        outbox.hasPresentedOrDismissed(userId: userId, semanticId: Self.semanticId(achievementId: achievementId))
    }

    func wasShown(rankLevel: Int, userId: String) -> Bool {
        outbox.hasPresentedOrDismissed(userId: userId, semanticId: Self.semanticId(rankLevel: rankLevel))
    }

    /// Marks something the player had before this session as shown. A popup still owed stays owed.
    func markHistory(_ semanticId: String, userId: String) {
        guard outbox.state(userId: userId, semanticId: semanticId) == nil else { return }
        outbox.mark(userId: userId, semanticId: semanticId, state: .presented)
    }

    // MARK: - Shown

    /// Hands every popup still owed to the presenter: ranks in order, then achievements. Pass only
    /// what the player has now.
    func presentOwed(reachedRanks: [Rank], earnedAchievements: [Achievement], userId: String) {
        self.userId = userId
        let ranks = reachedRanks
            .filter { isOwed(Self.semanticId(rankLevel: $0.level), userId: userId) }
            .sorted { $0.level < $1.level }
        for event in Self.rankEvents(ranks) {
            show(event, semanticIds: event.ranks.map { Self.semanticId(rankLevel: $0.level) })
        }
        for achievement in earnedAchievements.sorted(by: { $0.id < $1.id }) {
            let semanticId = Self.semanticId(achievementId: achievement.id)
            guard isOwed(semanticId, userId: userId) else { continue }
            show(.achievement(achievement), semanticIds: [semanticId])
        }
    }

    /// One popup per rank, or one for all of them when there are more than `maxSeparateRankPopups`.
    static func rankEvents(_ ranks: [Rank]) -> [RewardEvent] {
        ranks.count > maxSeparateRankPopups ? [.ranksUp(ranks)] : ranks.map { .rankUp($0) }
    }

    private func isOwed(_ semanticId: String, userId: String) -> Bool {
        outbox.state(userId: userId, semanticId: semanticId) == .pending
            && !queuedIds.contains(semanticId)
            && !processPresentations.contains(semanticId)
    }

    private func show(_ event: RewardEvent, semanticIds: [String]) {
        queuedIds.formUnion(semanticIds)
        CelebrationDiagnostics.log("queue \(semanticIds.joined(separator: ","))")
        presenter.show(event) { [weak self] in self?.notePresented(semanticIds) }
    }

    private func notePresented(_ semanticIds: [String]) {
        CelebrationDiagnostics.log("present \(semanticIds.joined(separator: ","))")
        queuedIds.subtract(semanticIds)
        for semanticId in semanticIds {
            _ = processPresentations.claim(semanticId)
            guard let userId else { continue }
            outbox.mark(userId: userId, semanticId: semanticId, state: .presented)
        }
    }

    // MARK: - Reset

    /// Identity change or sign-out. What was not shown stays owed in the outbox.
    func reset() {
        presenter.reset()
        queuedIds = []
        userId = nil
    }

    /// ONLY for a genuine account purge; see `processPresentations`.
    func resetForAccountPurge() {
        CelebrationDiagnostics.log("presented.reset count=\(processPresentations.presentedCount) reason=account_purge")
        processPresentations.clearForAccountPurge()
    }
}
