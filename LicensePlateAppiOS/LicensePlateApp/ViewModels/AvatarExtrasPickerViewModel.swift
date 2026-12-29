//
//  AvatarExtrasPickerViewModel.swift
//  LicensePlateApp
//
//  The colors and rings under the avatar picker: which ones the player has, which are picked, and
//  how to earn the others. Nothing is written to the profile before Save.
//

import Combine
import Foundation

@MainActor
final class AvatarExtrasPickerViewModel: ObservableObject {

    @Published private(set) var variantTiles: [ItemPickerTile] = []
    @Published private(set) var ringTiles: [ItemPickerTile] = []
    /// What Save writes; `original` and `none` are written as nothing.
    @Published private(set) var pickedVariantId: String
    @Published private(set) var pickedRingId: String
    /// The locked ring or color being explained.
    @Published var explained: ItemPickerTile?

    private let user: AppUser
    private let analytics: AnalyticsLogging
    private let makeOwnership: @MainActor (AppUser, ProgressionItemGrants) -> AvatarExtraOwnership
    private var ownership: AvatarExtraOwnership
    /// The avatar picked in the grid above, which may not be saved yet.
    private var avatarId: String?

    init(
        user: AppUser,
        grants: ProgressionItemGrants,
        analytics: AnalyticsLogging = AnalyticsService.shared,
        makeOwnership: @escaping @MainActor (AppUser, ProgressionItemGrants) -> AvatarExtraOwnership = {
            AvatarExtraOwnership(user: $0, grants: $1)
        }
    ) {
        self.user = user
        self.analytics = analytics
        self.makeOwnership = makeOwnership
        ownership = makeOwnership(user, grants)
        avatarId = user.avatarId
        pickedVariantId = user.equippedAvatarVariantId ?? AvatarVariantCatalog.original.id
        pickedRingId = user.equippedRingId ?? AvatarRingCatalog.none.id
        dropPicksThatAreNotTheirs()
        rebuild()
    }

    /// Call again when the player's grants change while the picker is open.
    func refresh(grants: ProgressionItemGrants) {
        ownership = makeOwnership(user, grants)
        dropPicksThatAreNotTheirs()
        rebuild()
    }

    /// The colors on offer are those that work on this avatar.
    func setAvatar(_ avatarId: String?) {
        guard avatarId != self.avatarId else { return }
        self.avatarId = avatarId
        rebuild()
    }

    func tapVariant(_ tile: ItemPickerTile) {
        if let lock = tile.lock {
            analytics.log(.avatarVariantLockedTapped(variantId: tile.id, unlockSource: lock.analyticsSource))
            explained = tile
        } else if !tile.isPicked {
            pickedVariantId = tile.id
            picked()
        }
    }

    func tapRing(_ tile: ItemPickerTile) {
        if let lock = tile.lock {
            analytics.log(.ringLockedTapped(ringId: tile.id, unlockSource: lock.analyticsSource))
            explained = tile
        } else if !tile.isPicked {
            pickedRingId = tile.id
            picked()
        }
    }

    /// Writes the picks to the profile. Returns whether there is something to save.
    @discardableResult
    func apply() -> Bool {
        let variantId = pickedVariantId == AvatarVariantCatalog.original.id ? nil : pickedVariantId
        let ringId = pickedRingId == AvatarRingCatalog.none.id ? nil : pickedRingId
        var changed = false
        if variantId != user.equippedAvatarVariantId {
            user.equippedAvatarVariantId = variantId
            analytics.log(.avatarVariantEquipped(variantId: pickedVariantId))
            changed = true
        }
        if ringId != user.equippedRingId {
            user.equippedRingId = ringId
            analytics.log(.ringEquipped(ringId: pickedRingId))
            changed = true
        }
        if changed { user.lastUpdated = .now }
        return changed
    }

    /// The names of the picked color and ring as shown on this avatar, without the plain ones.
    func pickedNames(onAvatarId avatarId: String?) -> [String] {
        let variant = AvatarVariantCatalog.shown(variantId: pickedVariantId, onAvatarId: avatarId)
        return [
            variant == AvatarVariantCatalog.original ? nil : variant.localizedName,
            AvatarRingCatalog.drawn(id: pickedRingId)?.localizedName,
        ].compactMap { $0 }
    }

    private func picked() {
        FeedbackService.shared.selectionChange()
        rebuild()
    }

    private func dropPicksThatAreNotTheirs() {
        let variant = AvatarVariantCatalog.definition(byId: pickedVariantId)
        if !(variant.map { ownership.mayUse($0, equippedId: user.equippedAvatarVariantId) } ?? false) {
            pickedVariantId = AvatarVariantCatalog.original.id
        }
        let ring = AvatarRingCatalog.definition(byId: pickedRingId)
        if !(ring.map { ownership.mayUse($0, equippedId: user.equippedRingId) } ?? false) {
            pickedRingId = AvatarRingCatalog.none.id
        }
    }

    private func rebuild() {
        let variants = AvatarVariantCatalog.all.filter { variant in
            avatarId.map(variant.applies(toAvatarId:)) ?? (variant == AvatarVariantCatalog.original)
        }
        variantTiles = tiles(
            for: variants,
            pickedId: AvatarVariantCatalog.shown(variantId: pickedVariantId, onAvatarId: avatarId).id,
            equippedId: user.equippedAvatarVariantId
        )
        ringTiles = tiles(for: AvatarRingCatalog.all, pickedId: pickedRingId, equippedId: user.equippedRingId)
    }

    /// Owned ones first, catalog order inside each group.
    private func tiles(for extras: [any AvatarExtra], pickedId: String, equippedId: String?) -> [ItemPickerTile] {
        let all = extras.compactMap { extra -> ItemPickerTile? in
            let mayUse = ownership.mayUse(extra, equippedId: equippedId)
            guard mayUse || ownership.isListed(extra) else { return nil }
            return ItemPickerTile(
                id: extra.id,
                name: extra.localizedName,
                isPicked: extra.id == pickedId,
                lock: mayUse ? nil : ownership.lock(for: extra)
            )
        }
        return all.filter { !$0.isLocked } + all.filter(\.isLocked)
    }
}
