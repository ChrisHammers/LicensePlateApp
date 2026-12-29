//
//  LicenseCosmeticStore.swift
//  LicensePlateApp
//
//  UI cache + ownership for Explorer license skins.
//  Source of truth is AppUser.equippedLicenseCosmeticId (synced to Firestore like avatarId).
//

import Foundation
import SwiftUI
import Combine

@MainActor
final class LicenseCosmeticStore: ObservableObject {
    static let shared = LicenseCosmeticStore()

    @Published private(set) var equippedID: String = LicenseCosmetic.catalog[0].id
    @Published private(set) var ownedIDs: Set<String> = [LicenseCosmetic.catalog[0].id]

    /// How to earn each rank style, from the progression catalog; other styles have no entry.
    @Published private(set) var lockTexts: [String: ProgressionItemLockText] = [:]

    private var userId: String?
    private weak var boundUser: AppUser?
    private let defaults = UserDefaults.standard

    private init() {}

    /// Bind store to the signed-in user, hydrate equipped id from AppUser, and recompute ownership.
    /// Account styles (sign up, Gold, Royale, family, founder) follow the same rule as avatars
    /// of that source (`EntitlementService.isUnlocked(source:entitlement:)`).
    /// `grants`: what the player's rank and achievements give (`AchievementProgressViewModel.itemGrants`).
    func configure(user: AppUser, grants: ProgressionItemGrants) {
        let entitlements = EntitlementService.shared
        let state = entitlements.entitlementState(for: user)
        configure(
            user: user,
            grants: grants,
            isUnlocked: { entitlements.isUnlocked(source: $0, entitlement: state) },
            entitlementsKnown: entitlements.hasLoadedEntitlementTags(for: user)
        )
    }

    /// `isUnlocked`: the account rule per source. `entitlementsKnown`: this session has read the
    /// user's tags. Until it has, an account style already on the user stays theirs, so a slow
    /// profile read never swaps a founder's (or member's) license back to Standard. A style the
    /// progression catalog names is kept the same way until `grants.isProgressionKnown`.
    func configure(
        user: AppUser,
        grants: ProgressionItemGrants,
        isUnlocked: (AvatarUnlockSource) -> Bool,
        entitlementsKnown: Bool
    ) {
        let userChanged = self.userId != user.id
        self.userId = user.id
        self.boundUser = user
        var owned = Self.computeOwnedIDs(grants: grants, isUnlocked: isUnlocked)
        if let current = user.equippedLicenseCosmeticId,
           (!entitlementsKnown && Self.isAccountStyle(current)) || grants.keepsEquipped(Self.itemRef(current)) {
            owned.insert(current)
        }
        ownedIDs = owned
        lockTexts = Self.lockTexts(grants: grants)
        if userChanged {
            equippedID = resolveEquippedID(for: user)
        } else if let current = user.equippedLicenseCosmeticId, ownedIDs.contains(current) {
            equippedID = current
        }
        // Keep equipped valid against current ownership.
        if !ownedIDs.contains(equippedID) {
            equip(LicenseCosmetic.catalog[0].id)
        }
    }

    var equippedStyle: LicenseStyle {
        LicenseCosmetic.first(equippedID).style
    }

    var equippedIDBinding: Binding<String> {
        Binding(
            get: { self.equippedID },
            set: { self.equip($0) }
        )
    }

    func equip(_ id: String) {
        guard ownedIDs.contains(id) else { return }
        guard equippedID != id else {
            // Still mirror onto AppUser if store and model drifted.
            if boundUser?.equippedLicenseCosmeticId != id {
                boundUser?.equippedLicenseCosmeticId = id
                boundUser?.lastUpdated = .now
            }
            return
        }
        equippedID = id
        boundUser?.equippedLicenseCosmeticId = id
        boundUser?.lastUpdated = .now
        FeedbackService.shared.selectionChange()
    }

    /// Ensures the bound user row matches the in-memory equipped id (e.g. before profile sync).
    func applyEquippedIDToBoundUser() {
        guard let boundUser else { return }
        if boundUser.equippedLicenseCosmeticId != equippedID {
            boundUser.equippedLicenseCosmeticId = equippedID
            boundUser.lastUpdated = .now
        }
    }

    // MARK: - Ownership

    /// Starter and season styles are everyone's. Account styles (`UnlockSource.membership`) follow
    /// the account rule. Rank styles have no rule of their own. On top of that, any style is owned
    /// once the progression catalog grants it.
    static func computeOwnedIDs(
        grants: ProgressionItemGrants,
        isUnlocked: (AvatarUnlockSource) -> Bool
    ) -> Set<String> {
        var owned: Set<String> = []
        for cosmetic in LicenseCosmetic.catalog {
            let unlockedByAccount: Bool
            if case .rankUp = cosmetic.source {
                unlockedByAccount = false
            } else if let membership = cosmetic.source.membership {
                unlockedByAccount = isUnlocked(membership)
            } else {
                unlockedByAccount = true
            }
            if grants.owns(itemRef(cosmetic.id), unlockedByAccount: unlockedByAccount) {
                owned.insert(cosmetic.id)
            }
        }
        return owned
    }

    private static func itemRef(_ id: String) -> ProgressionCatalogItemRef {
        ProgressionCatalogItemRef(kind: .licenseStyle, id: id)
    }

    private static func lockTexts(grants: ProgressionItemGrants) -> [String: ProgressionItemLockText] {
        var texts: [String: ProgressionItemLockText] = [:]
        for cosmetic in LicenseCosmetic.catalog {
            guard case .rankUp = cosmetic.source else { continue }
            texts[cosmetic.id] = grants.lockText(for: itemRef(cosmetic.id))
        }
        return texts
    }

    /// Whether `id` names a style that needs an account source (sign up, Gold, Royale, family, founder).
    static func isAccountStyle(_ id: String) -> Bool {
        LicenseCosmetic.catalog.first { $0.id == id }?.source.membership != nil
    }

    // MARK: - Persistence

    /// Prefer AppUser; one-time promote legacy UserDefaults into AppUser, then clear defaults.
    private func resolveEquippedID(for user: AppUser) -> String {
        if let fromUser = user.equippedLicenseCosmeticId, ownedIDs.contains(fromUser) {
            clearLegacyDefaults(for: user.id)
            return fromUser
        }

        let key = Self.equippedKey(userId: user.id)
        if let fromDefaults = defaults.string(forKey: key), ownedIDs.contains(fromDefaults) {
            user.equippedLicenseCosmeticId = fromDefaults
            user.lastUpdated = .now
            defaults.removeObject(forKey: key)
            return fromDefaults
        }

        let fallback = LicenseCosmetic.catalog[0].id
        if user.equippedLicenseCosmeticId == nil {
            user.equippedLicenseCosmeticId = fallback
            user.lastUpdated = .now
        }
        clearLegacyDefaults(for: user.id)
        return user.equippedLicenseCosmeticId.flatMap { ownedIDs.contains($0) ? $0 : nil } ?? fallback
    }

    private func clearLegacyDefaults(for userId: String) {
        defaults.removeObject(forKey: Self.equippedKey(userId: userId))
    }

    private static func equippedKey(userId: String) -> String {
        "licenseCosmetic.equipped.\(userId)"
    }
}
