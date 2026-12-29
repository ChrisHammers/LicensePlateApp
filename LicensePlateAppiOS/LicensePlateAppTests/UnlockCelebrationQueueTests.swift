//
//  UnlockCelebrationQueueTests.swift
//  LicensePlateAppTests
//
//  Rank and achievement popups: every rank passed, ranks before achievements, marked as shown when
//  on screen (not when queued), so a closed app shows the rest at the next launch and nothing twice.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct UnlockCelebrationQueueTests {

    private let me = "me"
    private let ladder = RankLadder(ranks: (1...20).map {
        Rank(level: $0, title: "Rank title \($0)", xpRequired: $0 * 100, unlocks: [])
    })

    /// One launch of the app: a new process ledger, presenter and outbox cache over the same store.
    @MainActor
    private struct Launch {
        let presenter = RewardPresenter()
        let outbox: RewardDeliveryOutbox
        let queue: UnlockCelebrationQueue

        init(_ defaults: UserDefaults) {
            outbox = RewardDeliveryOutbox(defaults: defaults)
            queue = UnlockCelebrationQueue(presenter: presenter, outbox: outbox)
        }

        /// Dismisses popup after popup and returns the ids in the order they were on screen.
        func dismissAll() async throws -> [String] {
            var shown: [String] = []
            while let id = presenter.current?.id {
                shown.append(id)
                presenter.dismiss()
                // The next popup follows 0.32 s after a dismissal.
                try await Task.sleep(for: .milliseconds(700))
            }
            return shown
        }
    }

    private func store() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "UnlockCelebrationQueueTests.\(UUID().uuidString)"))
    }

    private func achievement(_ id: String) -> Achievement {
        Achievement(id: id, title: id, detail: id, icon: "star", rarity: .common, category: .milestones, xpReward: 10)
    }

    /// What the service does on a refresh: owe what is new, then show what is owed.
    @discardableResult
    private func earn(
        _ launch: Launch, ranks: ClosedRange<Int>? = nil, _ achievements: [String] = [], user: String? = nil
    ) -> [Bool] {
        let user = user ?? me
        let noted = (ranks.map(Array.init) ?? []).map { launch.queue.noteReached(rankLevel: $0, ladder: ladder, userId: user) }
            + achievements.map { launch.queue.noteEarned(achievementId: $0, userId: user) }
        present(launch, rank: ranks?.upperBound ?? 1, achievements, user: user)
        return noted
    }

    private func present(_ launch: Launch, rank: Int, _ achievements: [String] = [], user: String? = nil) {
        launch.queue.presentOwed(
            reachedRanks: ladder.ranks.filter { $0.level <= rank },
            earnedAchievements: achievements.map(achievement),
            userId: user ?? me
        )
    }

    // MARK: - Order and merging

    @Test func everyRankPassedThenTheAchievements() async throws {
        let launch = Launch(try store())
        earn(launch, ranks: 5...7, ["b", "a"])
        #expect(try await launch.dismissAll() == ["rank-5", "rank-6", "rank-7", "ach-a", "ach-b"])
    }

    @Test func moreThanThreeRanksShareOnePopup() async throws {
        #expect(UnlockCelebrationQueue.rankEvents([]).isEmpty)
        #expect(UnlockCelebrationQueue.rankEvents(Array(ladder.ranks[1...3])).map(\.id) == ["rank-2", "rank-3", "rank-4"])
        let merged = UnlockCelebrationQueue.rankEvents(Array(ladder.ranks[1...4]))
        #expect(merged.map { $0.ranks.map(\.level) } == [[2, 3, 4, 5]])
        #expect(merged.first?.title == "Rank title 5")

        let launch = Launch(try store())
        earn(launch, ranks: 2...5, ["a"])
        for level in 2...5 {
            #expect(launch.outbox.state(userId: me, semanticId: "rank-\(level)") == .presented)
        }
        #expect(try await launch.dismissAll() == ["ranks-2-3-4-5", "ach-a"])
    }

    // MARK: - Shown means on screen

    @Test func aQueuedPopupIsNotShownYet() throws {
        let launch = Launch(try store())
        earn(launch, ranks: 5...6, ["a"])
        #expect(launch.outbox.state(userId: me, semanticId: "rank-5") == .presented)
        #expect(launch.outbox.state(userId: me, semanticId: "rank-6") == .pending)
        #expect(launch.outbox.state(userId: me, semanticId: "ach-a") == .pending)
    }

    @Test func closingTheAppMidQueueShowsTheRestAtTheNextLaunchAndNothingTwice() async throws {
        let store = try store()
        earn(Launch(store), ranks: 5...6, ["a"])   // closed with rank 5 on screen

        let second = Launch(store)
        // The baseline of the new launch: all of it is there already.
        second.queue.markHistory("rank-6", userId: me)
        second.queue.markHistory("ach-a", userId: me)
        present(second, rank: 1)
        #expect(second.presenter.current == nil, "the XP is not loaded yet")
        present(second, rank: 6, ["a"])
        present(second, rank: 6, ["a"])
        #expect(try await second.dismissAll() == ["rank-6", "ach-a"])
        present(second, rank: 6, ["a"])
        #expect(second.presenter.current == nil)

        let third = Launch(store)
        present(third, rank: 6, ["a"])
        #expect(third.presenter.current == nil)
    }

    @Test func historyIsNeverShown() throws {
        let launch = Launch(try store())
        launch.queue.markHistory("rank-7", userId: me)
        launch.queue.markHistory("ach-a", userId: me)
        // The shown XP dips and comes back: ranks up to 7 were reached before.
        #expect(earn(launch, ranks: 5...7, ["a"]) == [false, false, false, false])
        #expect(launch.presenter.current == nil)
        #expect(earn(launch, ranks: 8...8) == [true])
        #expect(launch.presenter.current?.id == "rank-8")
    }

    @Test func anIdentityChangeKeepsWhatIsOwedAndRepeatsNothing() async throws {
        let launch = Launch(try store())
        earn(launch, ranks: 5...6)
        launch.outbox.rebind(from: me, to: "uid")
        launch.queue.reset()
        #expect(launch.presenter.current == nil)

        // Rank 5 was on screen in this process, rank 6 was not.
        present(launch, rank: 6, user: "uid")
        #expect(try await launch.dismissAll() == ["rank-6"])
        #expect(launch.outbox.state(userId: "uid", semanticId: "rank-6") == .presented)
    }

    @Test func whatThisProcessShowedIsNotOwedToAnotherAccount() throws {
        let launch = Launch(try store())
        earn(launch, ranks: 5...5)
        launch.queue.reset()
        #expect(earn(launch, ranks: 5...5, user: "other") == [false])
        #expect(launch.presenter.current == nil)
        #expect(launch.outbox.state(userId: "other", semanticId: "rank-5") == nil)

        launch.queue.resetForAccountPurge()
        #expect(earn(launch, ranks: 5...5, user: "other") == [true])
    }

    @Test func thePresenterReportsAPopupWhenItComesOnScreen() async throws {
        let presenter = RewardPresenter()
        var shown: [String] = []
        presenter.show(.returnStreak(days: 3)) { shown.append("first") }
        presenter.show(.returnStreak(days: 4)) { shown.append("second") }
        presenter.show(.returnStreak(days: 4)) { shown.append("again") }
        #expect(shown == ["first"])
        presenter.dismiss()
        try await Task.sleep(for: .milliseconds(700))
        #expect(shown == ["first", "second"])
        presenter.reset()
    }
}
