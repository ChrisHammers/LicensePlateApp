//
//  AvatarExtraOwnership.swift
//  LicensePlateApp
//
//  The one rule for which rings and avatar colors a player has, for this phone's own player.
//  Another player's picks are drawn as their profile gives them: nothing on this phone knows what
//  they have earned.
//

import Foundation

struct AvatarExtraOwnership {
    let grants: ProgressionItemGrants
    /// This session has read the player's account tags (e.g. `founder`).
    let tagsKnown: Bool
    let isUnlocked: (AvatarUnlockSource) -> Bool

    init(
        grants: ProgressionItemGrants,
        tagsKnown: Bool,
        isUnlocked: @escaping (AvatarUnlockSource) -> Bool
    ) {
        self.grants = grants
        self.tagsKnown = tagsKnown
        self.isUnlocked = isUnlocked
    }

    @MainActor
    init(user: AppUser, grants: ProgressionItemGrants, entitlements: EntitlementService = .shared) {
        let state = entitlements.entitlementState(for: user)
        self.init(
            grants: grants,
            tagsKnown: entitlements.hasLoadedEntitlementTags(for: user),
            isUnlocked: { entitlements.isUnlocked(source: $0, entitlement: state) }
        )
    }

    func owns(_ extra: any AvatarExtra) -> Bool {
        let unlockedByAccount: Bool
        switch extra.source {
        case .free: unlockedByAccount = true
        case .account(let source): unlockedByAccount = isUnlocked(source)
        case .catalogOnly: unlockedByAccount = false
        }
        return grants.owns(extra.itemRef, unlockedByAccount: unlockedByAccount)
    }

    /// The player may show it: it is owned, or it is the stored one and what would say otherwise
    /// has not loaded yet.
    func mayUse(_ extra: any AvatarExtra, equippedId: String?) -> Bool {
        owns(extra) || (extra.id == equippedId && isUndecided(extra))
    }

    /// Takes off a stored ring or avatar color that is not the player's. Returns whether the
    /// profile changed.
    @MainActor
    func reconcile(_ user: AppUser) -> Bool {
        var changed = false
        if let id = user.equippedRingId, !mayKeep(AvatarRingCatalog.definition(byId: id)) {
            user.equippedRingId = nil
            changed = true
        }
        if let id = user.equippedAvatarVariantId, !mayKeep(AvatarVariantCatalog.definition(byId: id)) {
            user.equippedAvatarVariantId = nil
            changed = true
        }
        if changed { user.lastUpdated = .now }
        return changed
    }

    /// Whether the player can see how to get it. One that nothing gives yet is not listed.
    func isListed(_ extra: any AvatarExtra) -> Bool {
        extra.source != .catalogOnly || grants.isGranted(extra.itemRef)
            || grants.requirement(for: extra.itemRef) != nil
    }

    func lock(for extra: any AvatarExtra) -> ItemLock {
        // No ring or color has an account source yet; the first one brings its own words.
        guard case .account(let source) = extra.source else {
            return ItemLock(item: extra.itemRef, grants: grants)
        }
        return ItemLock(
            systemImage: source.lockIconName,
            label: source.localizedLabel,
            instruction: source.localizedLabel,
            message: "",
            analyticsSource: source.rawValue
        )
    }

    /// `extra` is the stored pick; nil when this build does not know its id.
    private func mayKeep(_ extra: (any AvatarExtra)?) -> Bool {
        extra.map { mayUse($0, equippedId: $0.id) } ?? false
    }

    private func isUndecided(_ extra: any AvatarExtra) -> Bool {
        if grants.keepsEquipped(extra.itemRef) { return true }
        if case .account = extra.source { return !tagsKnown }
        return false
    }
}
