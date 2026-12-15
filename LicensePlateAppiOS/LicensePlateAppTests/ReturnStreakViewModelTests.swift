import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct ReturnStreakViewModelTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func makeStreakService(
        defaults: UserDefaults,
        now: @escaping () -> Date,
        enabled: Bool = true
    ) -> ReturnStreakService {
        ReturnStreakService(
            remoteConfig: MockRemoteConfigValues(
                bools: [
                    .returnStreakEnabled: enabled,
                    .returnStreakCelebrationEnabled: true,
                ],
                ints: [
                    .returnStreakMinDisplay: 2,
                    .returnStreakCelebrationMinStreak: 2,
                ]
            ),
            defaults: defaults,
            calendar: calendar,
            now: now
        )
    }

    @Test func hiddenWhenStreakBelowDisplayThreshold() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let service = makeStreakService(
            defaults: defaults,
            now: { Date(timeIntervalSince1970: 86_400) }
        )
        let viewModel = ReturnStreakViewModel(streakService: service, rewardPresenter: RewardPresenter())

        service.setActiveUserId("user-a")
        _ = service.recordQualifyingFindIfNeeded(userId: "user-a")
        viewModel.bind(userId: "user-a")

        #expect(!viewModel.presentation.isVisible)
        #expect(viewModel.presentation.currentStreak == 1)
    }

    @Test func visibleWhenStreakMeetsDisplayThreshold() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var currentDate = Date(timeIntervalSince1970: 86_400)
        let service = makeStreakService(defaults: defaults, now: { currentDate })
        let viewModel = ReturnStreakViewModel(streakService: service, rewardPresenter: RewardPresenter())

        service.setActiveUserId("user-a")
        _ = service.recordQualifyingFindIfNeeded(userId: "user-a")
        currentDate = Date(timeIntervalSince1970: 172_800)
        _ = service.recordQualifyingFindIfNeeded(userId: "user-a")
        viewModel.bind(userId: "user-a")

        #expect(viewModel.presentation.isVisible)
        #expect(viewModel.presentation.currentStreak == 2)
    }

    @Test func hiddenWhenStoredStreakIsBrokenByCalendarGap() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var currentDate = Date(timeIntervalSince1970: 86_400)
        let service = makeStreakService(defaults: defaults, now: { currentDate })
        let viewModel = ReturnStreakViewModel(streakService: service, rewardPresenter: RewardPresenter())

        service.setActiveUserId("user-a")
        _ = service.recordQualifyingFindIfNeeded(userId: "user-a")
        currentDate = Date(timeIntervalSince1970: 172_800)
        _ = service.recordQualifyingFindIfNeeded(userId: "user-a")

        currentDate = Date(timeIntervalSince1970: 345_600)
        viewModel.bind(userId: "user-a")

        #expect(!viewModel.presentation.isVisible)
        #expect(viewModel.presentation.currentStreak == 0)
    }

    @Test func hiddenWhenRemoteConfigDisabled() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let service = makeStreakService(
            defaults: defaults,
            now: { Date(timeIntervalSince1970: 86_400) },
            enabled: false
        )
        let viewModel = ReturnStreakViewModel(streakService: service, rewardPresenter: RewardPresenter())

        defaults.set(5, forKey: "returnStreak.user-a.currentStreak")
        defaults.set(Date(timeIntervalSince1970: 86_400), forKey: "returnStreak.user-a.lastQualifyingDay")
        viewModel.bind(userId: "user-a")

        #expect(!viewModel.presentation.isVisible)
    }

    /// The view model hears the streak service through `.receive(on: DispatchQueue.main)`,
    /// so the outcome is handled on a later main-queue turn. The main queue is serial and
    /// FIFO: once a block enqueued now has run, every block enqueued before it has too.
    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    @Test func celebrationQueuedWhenStreakContinuesPastThreshold() async {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var currentDate = Date(timeIntervalSince1970: 86_400)
        let service = makeStreakService(defaults: defaults, now: { currentDate })
        let presenter = RewardPresenter()
        let viewModel = ReturnStreakViewModel(streakService: service, rewardPresenter: presenter)

        service.setActiveUserId("user-a")
        viewModel.bind(userId: "user-a")

        _ = service.recordQualifyingFindIfNeeded(userId: "user-a")
        await drainMainQueue()
        viewModel.refresh()
        #expect(presenter.current == nil)

        currentDate = Date(timeIntervalSince1970: 172_800)
        _ = service.recordQualifyingFindIfNeeded(userId: "user-a")
        await drainMainQueue()

        #expect(presenter.current != nil)
        if case .returnStreak(let days) = presenter.current {
            #expect(days == 2)
        } else {
            Issue.record("Expected return streak celebration")
        }
    }
}
