//
//  EntitlementService.swift
//  LicensePlateApp
//
//  Resolves effective tier, family state, Family Pass (from creator), and avatar unlock state.
//

import Foundation
import SwiftData
import Combine

@MainActor
final class EntitlementService: ObservableObject {
    
    static let shared = EntitlementService(revenueCatBridge: RevenueCatEntitlementBridge.shared)
    
    private var modelContext: ModelContext?
    private var currentAppUserId: String?
    private let familyRepository: FamilyRepository
    private let userRepository: UserRepository
    private weak var revenueCatBridge: RevenueCatEntitlementProviding?
    private let accountStateProvider: AccountStateProviding
    
    init(
        familyRepository: FamilyRepository = .shared,
        userRepository: UserRepository = .shared,
        revenueCatBridge: RevenueCatEntitlementProviding? = nil,
        accountStateProvider: AccountStateProviding = FirebaseAccountStateProvider.shared
    ) {
        self.familyRepository = familyRepository
        self.userRepository = userRepository
        self.revenueCatBridge = revenueCatBridge
        self.accountStateProvider = accountStateProvider
    }
    
    func setModelContext(_ context: ModelContext) {
        self.modelContext = context
    }
    
    /// Set the current app user id (e.g. Firebase UID or local id). Used to merge RevenueCat tier/tags for this user only.
    func setCurrentUserId(_ id: String?) {
        currentAppUserId = id
    }

    /// Hard sign-out: clear current user binding and in-memory entitlement tags.
    func resetForAccountPurge() {
        currentAppUserId = nil
        userRepository.clearEntitlementTags()
    }

    // MARK: - Entitlement State
    
    /// Tags only the server may give: Founder, and the consented child's tag
    /// (`EntitlementState.signedUpEquivalentTag`, written at the parent's consent). A tag
    /// with one of these names that comes from the purchase side
    /// (`RevenueCatEntitlementBridge`) is ignored.
    private static let serverOnlyTags: Set<String> = [
        "founder",
        EntitlementState.signedUpEquivalentTag,
    ]

    /// Build entitlement state for a user (uses cached family and creator when available; merges RevenueCat tier/tags for current user)
    func entitlementState(for user: AppUser) -> EntitlementState {
        let tier = userTier(for: user)
        let familyId = user.activeFamilyId
        let wasEverInFamily = user.wasEverInFamily
        var familyRole: String?
        var creatorTierForFamily: UserTier?
        
        if let fid = familyId,
           let family = familyRepository.families.first(where: { $0.familyId == fid }),
           let members = familyRepository.familyMembers[fid] {
            if let member = members.first(where: { $0.userId == user.id }) {
                familyRole = member.role
            }
            let creatorId = family.creatorId
            if let creator = getCachedUser(creatorId) {
                creatorTierForFamily = userTier(for: creator)
            }
        }
        
        var tags = userRepository.entitlementTags(for: user.firebaseUID ?? user.id)
        if isCurrentUser(user), let bridge = revenueCatBridge {
            // Founder is given by the server only (owner 2026-06-27; confirmed 2026-12-12:
            // "the app allows the Purchase side to say "I have a founder" and the app will
            // believe it? If so then yes, fix that."). The bridge's own filter already drops
            // the name; this is the second lock, so a later change to that filter cannot
            // hand Founder out. The consented child's tag is locked the same way (owner
            // 2026-12-12: "yes do the consented child as well"): it comes from the server's
            // user record only, never from a purchase.
            tags.formUnion(bridge.currentTags.subtracting(Self.serverOnlyTags))
        }
        
        return EntitlementState(
            userTier: tier,
            familyId: familyId,
            wasEverInFamily: wasEverInFamily,
            familyRole: familyRole,
            tags: tags,
            creatorTierForFamily: creatorTierForFamily
        )
    }
    
    /// User tier: base from auth (guest/signedUp); for current user, merged with RevenueCat subscription tier (gold/royale).
    private func userTier(for user: AppUser) -> UserTier {
        let base: UserTier
        if isCurrentUser(user) {
            base = accountStateProvider.currentAccountState(for: user).isGuestLike ? .guest : .signedUp
        } else {
            base = user.firebaseUID == nil ? .guest : .signedUp
        }
        guard isCurrentUser(user), let bridge = revenueCatBridge else { return base }
        return max(base, bridge.currentTier)
    }
    
    private func isCurrentUser(_ user: AppUser) -> Bool {
        guard let currentId = currentAppUserId else { return false }
        return user.id == currentId || user.firebaseUID == currentId
    }
    
    private func getCachedUser(_ userId: String) -> AppUser? {
        guard let modelContext = modelContext else { return nil }
        let descriptor = FetchDescriptor<AppUser>(
            predicate: #Predicate<AppUser> { $0.id == userId }
        )
        return try? modelContext.fetch(descriptor).first
    }
    
    /// Whether this session has read the user's entitlement tags yet. Before that, a missing
    /// tag (e.g. `founder`) means "not known yet", not "not granted".
    func hasLoadedEntitlementTags(for user: AppUser) -> Bool {
        userRepository.hasEntitlementTags(for: user.firebaseUID ?? user.id)
    }

    // MARK: - Avatar Unlock
    
    /// Whether the current user can use this avatar (effective tier + family/tags)
    func isUnlocked(avatar: AvatarItem, entitlement: EntitlementState) -> Bool {
        isUnlocked(source: avatar.unlockSource, entitlement: entitlement)
    }

    /// The one unlock rule for avatars and explorers license styles of an account source.
    func isUnlocked(source: AvatarUnlockSource, entitlement: EntitlementState) -> Bool {
        switch source {
        case .guest:
            return true
        case .signedUp:
            return entitlement.effectiveTier >= .signedUp
        case .gold:
            return entitlement.effectiveTier >= .gold
        case .royale:
            return entitlement.effectiveTier >= .royale
        case .family:
            return entitlement.familyUnlocked
        case .familyPass:
            return entitlement.familyPassUnlocked
        case .founder:
            return entitlement.hasTag("founder")
        case .lifetime:
            return entitlement.hasTag("lifetime")
        case .achievement:
            return entitlement.hasTag("achievement")
        case .seasonal:
            return entitlement.hasTag("seasonal")
        case .specialPromotion:
            return entitlement.hasTag("specialPromotion")
        case .progression:
            return false   // no account rule: only `ProgressionItemGrants` gives it
        }
    }
}
