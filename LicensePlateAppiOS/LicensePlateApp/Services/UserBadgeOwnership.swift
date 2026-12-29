//
//  UserBadgeOwnership.swift
//  LicensePlateApp
//
//  The one rule for which badges a player has, for this phone's own player. Another player's picked
//  badge is drawn as their profile gives it: nothing on this phone knows what they have earned.
//

import Foundation

struct UserBadgeOwnership {
    let grants: ProgressionItemGrants
    let entitlement: EntitlementState
    /// This session has read the player's account tags (e.g. `founder`).
    let tagsKnown: Bool
    let isUnlocked: (AvatarUnlockSource) -> Bool

    init(
        grants: ProgressionItemGrants,
        entitlement: EntitlementState,
        tagsKnown: Bool,
        isUnlocked: @escaping (AvatarUnlockSource) -> Bool
    ) {
        self.grants = grants
        self.entitlement = entitlement
        self.tagsKnown = tagsKnown
        self.isUnlocked = isUnlocked
    }

    @MainActor
    init(user: AppUser, grants: ProgressionItemGrants, entitlements: EntitlementService = .shared) {
        let state = entitlements.entitlementState(for: user)
        self.init(
            grants: grants,
            entitlement: state,
            tagsKnown: entitlements.hasLoadedEntitlementTags(for: user),
            isUnlocked: { entitlements.isUnlocked(source: $0, entitlement: state) }
        )
    }

    func owns(_ badge: UserBadgeDefinition) -> Bool {
        grants.owns(badge.itemRef, unlockedByAccount: isUnlockedByAccount(badge))
    }

    /// The badge may be worn: it is owned, or it is the worn one and what would say otherwise has
    /// not loaded yet.
    func mayWear(_ badge: UserBadgeDefinition, equippedId: String?) -> Bool {
        owns(badge) || (badge.id == equippedId && isUndecided(badge))
    }

    /// The badge to draw for this player; nil when the stored id is unknown or not theirs.
    func shownBadgeId(equippedId: String?) -> String? {
        guard let equippedId, let badge = UserBadgeCatalog.definition(byId: equippedId),
              mayWear(badge, equippedId: equippedId) else { return nil }
        return equippedId
    }

    /// Takes off a stored badge that is not the player's. Returns whether the profile changed.
    @MainActor
    func reconcile(_ user: AppUser) -> Bool {
        guard user.equippedBadgeId != nil,
              shownBadgeId(equippedId: user.equippedBadgeId) == nil else { return false }
        user.equippedBadgeId = nil
        user.lastUpdated = .now
        return true
    }

    /// Whether the player can see how to get the badge. A badge nothing gives yet is not listed.
    func isListed(_ badge: UserBadgeDefinition) -> Bool {
        badge.source != .catalogOnly || grants.isGranted(badge.itemRef)
            || grants.requirement(for: badge.itemRef) != nil
    }

    func lock(for badge: UserBadgeDefinition) -> ItemLock {
        switch badge.source {
        case .account(let source):
            let isFounder = source == .founder
            return ItemLock(
                systemImage: source.lockIconName,
                label: source.localizedLabel,
                instruction: (isFounder ? "Founder exclusive" : "Join a family to unlock").localized,
                message: (isFounder ? "badge_picker.lock.founder" : "badge_picker.lock.family").localized,
                analyticsSource: source.rawValue
            )
        case .familyCaptain:
            return ItemLock(
                systemImage: "person.2.fill",
                label: "Captain".localized,
                instruction: "badge_picker.lock.captain.title".localized,
                message: "badge_picker.lock.captain".localized,
                analyticsSource: "family_captain"
            )
        case .catalogOnly:
            return ItemLock(item: badge.itemRef, grants: grants)
        }
    }

    private func isUnlockedByAccount(_ badge: UserBadgeDefinition) -> Bool {
        switch badge.source {
        case .account(let source): return isUnlocked(source)
        case .familyCaptain: return isFamilyCaptain
        case .catalogOnly: return false
        }
    }

    private var isFamilyCaptain: Bool {
        guard entitlement.familyId != nil,
              let role = entitlement.familyRole.flatMap(FamilyMember.FamilyRole.init(rawValue:)) else { return false }
        return role == .creator || role == .captain
    }

    private func isUndecided(_ badge: UserBadgeDefinition) -> Bool {
        if grants.keepsEquipped(badge.itemRef) { return true }
        switch badge.source {
        case .account: return !tagsKnown
        // The family is known from the profile before its member list has loaded.
        case .familyCaptain: return entitlement.familyId != nil && entitlement.familyRole == nil
        case .catalogOnly: return false
        }
    }
}
