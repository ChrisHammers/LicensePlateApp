//
//  AppBackgroundPickerViewModel.swift
//  LicensePlateApp
//
//  The background choice in App Preferences: which backgrounds the player has, which one is on, and
//  how to earn the others. A pick is kept at once.
//

import Combine
import Foundation

@MainActor
final class AppBackgroundPickerViewModel: ObservableObject {

    @Published private(set) var tiles: [ItemPickerTile] = []
    /// The locked background being explained.
    @Published var explained: ItemPickerTile?

    private let store: AppBackgroundStore
    private let analytics: AnalyticsLogging
    private let makeProgression: @MainActor (AppUser) -> AchievementProgressViewModel
    private var progression: AchievementProgressViewModel?
    private var grants: ProgressionItemGrants = .empty
    private var grantsCancellable: AnyCancellable?

    init(
        store: AppBackgroundStore = .shared,
        analytics: AnalyticsLogging = AnalyticsService.shared,
        makeProgression: @escaping @MainActor (AppUser) -> AchievementProgressViewModel = {
            AchievementProgressViewModel(user: $0)
        }
    ) {
        self.store = store
        self.analytics = analytics
        self.makeProgression = makeProgression
        rebuild()
    }

    func setUser(_ user: AppUser?) {
        guard let user else {
            grantsCancellable = nil
            progression = nil
            refresh(grants: .empty, userId: nil)
            return
        }
        let userId = user.firebaseUID ?? user.id
        let progression = makeProgression(user)
        self.progression = progression
        // Fires at once with the current grants, then again on a rank-up or an earned achievement.
        grantsCancellable = progression.$itemGrants.sink { [weak self] grants in
            self?.refresh(grants: grants, userId: userId)
        }
    }

    func refresh(grants: ProgressionItemGrants, userId: String?) {
        self.grants = grants
        if let userId { store.reconcile(userId: userId, grants: grants) }
        rebuild()
    }

    /// The background that is on, by id.
    var pickedId: String { store.selected.rawValue }

    var pickedName: String { store.selected.localizedName }

    /// A choice in the menu. A locked one is not picked: the screen says how to earn it.
    func pick(id: String) {
        guard let tile = tiles.first(where: { $0.id == id }) else { return }
        if let lock = tile.lock {
            analytics.log(.backgroundLockedTapped(backgroundId: tile.id, unlockSource: lock.analyticsSource))
            explained = tile
            return
        }
        guard !tile.isPicked, let style = AppBackgroundStyle(rawValue: tile.id),
              store.select(style, grants: grants) else { return }
        analytics.log(.backgroundSelected(backgroundId: style.rawValue))
        FeedbackService.shared.selectionChange()
        rebuild()
    }

    private func rebuild() {
        tiles = AppBackgroundStyle.allCases.map { style in
            let isPicked = style == store.selected
            // The one that is on stays usable until the player's progression is known.
            let isUsable = style.isOwned(grants: grants) || (isPicked && !grants.isProgressionKnown)
            return ItemPickerTile(
                id: style.rawValue,
                name: style.localizedName,
                isPicked: isPicked,
                lock: isUsable ? nil : ItemLock(item: style.itemRef, grants: grants)
            )
        }
    }
}
