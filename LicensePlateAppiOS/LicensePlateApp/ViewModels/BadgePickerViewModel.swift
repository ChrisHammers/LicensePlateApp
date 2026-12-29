//
//  BadgePickerViewModel.swift
//  LicensePlateApp
//
//  The badge picker: which badges the player has, which one is picked, and how to earn the others.
//

import Combine
import Foundation

@MainActor
final class BadgePickerViewModel: ObservableObject {

    @Published private(set) var tiles: [ItemPickerTile] = []
    /// Nil is "no badge".
    @Published private(set) var pickedId: String?
    /// The locked badge being explained.
    @Published var explained: ItemPickerTile?

    private let user: AppUser
    private let analytics: AnalyticsLogging
    private let makeOwnership: @MainActor (AppUser, ProgressionItemGrants) -> UserBadgeOwnership

    init(
        user: AppUser,
        grants: ProgressionItemGrants,
        analytics: AnalyticsLogging = AnalyticsService.shared,
        makeOwnership: @escaping @MainActor (AppUser, ProgressionItemGrants) -> UserBadgeOwnership = {
            UserBadgeOwnership(user: $0, grants: $1)
        }
    ) {
        self.user = user
        self.analytics = analytics
        self.makeOwnership = makeOwnership
        pickedId = user.equippedBadgeId
        refresh(grants: grants)
    }

    /// Call again when the player's grants change while the picker is open.
    func refresh(grants: ProgressionItemGrants) {
        let ownership = makeOwnership(user, grants)
        let isPickTheirs = pickedId.flatMap { UserBadgeCatalog.definition(byId: $0) }
            .map { ownership.mayWear($0, equippedId: user.equippedBadgeId) } ?? false
        if !isPickTheirs { pickedId = nil }
        let all = UserBadgeCatalog.all.compactMap { badge -> ItemPickerTile? in
            let mayWear = ownership.mayWear(badge, equippedId: user.equippedBadgeId)
            guard mayWear || ownership.isListed(badge) else { return nil }
            return ItemPickerTile(
                id: badge.id,
                name: badge.localizedName,
                isPicked: badge.id == pickedId,
                lock: mayWear ? nil : ownership.lock(for: badge)
            )
        }
        tiles = all.filter { !$0.isLocked } + all.filter(\.isLocked)
    }

    func pickNone() { pick(nil) }

    func tap(_ tile: ItemPickerTile) {
        if let lock = tile.lock {
            analytics.log(.badgeLockedTapped(badgeId: tile.id, unlockSource: lock.analyticsSource))
            explained = tile
        } else {
            pick(tile.id)
        }
    }

    /// Writes the pick to the profile. Returns whether there is something to save.
    func apply() -> Bool {
        guard pickedId != user.equippedBadgeId else { return false }
        user.equippedBadgeId = pickedId
        user.lastUpdated = .now
        analytics.log(.badgeEquipped(badgeId: pickedId ?? "none"))
        return true
    }

    private func pick(_ id: String?) {
        guard id != pickedId else { return }
        pickedId = id
        tiles = tiles.map { ItemPickerTile(id: $0.id, name: $0.name, isPicked: $0.id == id, lock: $0.lock) }
        FeedbackService.shared.selectionChange()
    }
}
