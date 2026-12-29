//
//  AvatarCatalogService.swift
//  LicensePlateApp
//
//  Provides catalog, random guest avatar, avatar by id, and unlock state for current user.
//

import Foundation
import SwiftData
import Combine

/// Display item for picker: catalog item + resolved unlock state
struct AvatarDisplayItem: Identifiable, Equatable {
    let id: String
    let displayName: String
    let assetName: String
    let assetSource: AvatarAssetSource
    let unlockSource: AvatarUnlockSource
    let rarity: LicenseRarity
    let isUnlocked: Bool
    /// How to earn an avatar of the `.progression` source; nil for the account sources.
    let lockText: ProgressionItemLockText?

    /// Where the avatar comes from, short: "Founder", "Rank 5".
    var sourceLabel: String { lockText?.label ?? unlockSource.localizedLabel }
    /// The words on the lock and in VoiceOver: what to do while it is locked, else `sourceLabel`.
    var lockLabel: String { isUnlocked ? sourceLabel : (lockText?.instruction ?? sourceLabel) }
    
    init(from item: AvatarItem, isUnlocked: Bool, lockText: ProgressionItemLockText? = nil) {
        self.id = item.id
        self.displayName = item.localizedDisplayName
        self.assetName = item.assetName
        self.assetSource = item.assetSource
        self.unlockSource = item.unlockSource
        self.rarity = item.rarity
        self.isUnlocked = isUnlocked
        self.lockText = lockText
    }
}

@MainActor
final class AvatarCatalogService: ObservableObject {
    
    static let shared = AvatarCatalogService(entitlementService: .shared)
    
    private let entitlementService: EntitlementService
    
    init(entitlementService: EntitlementService) {
        self.entitlementService = entitlementService
    }
    
    /// Full catalog in tier order
    var allAvatars: [AvatarItem] {
        AvatarCatalog.allAvatars
    }
    
    /// Random guest avatar ID (for first-launch assignment)
    func randomGuestAvatarId() -> String {
        AvatarCatalog.randomGuestAvatarId()
    }
    
    /// Avatar by id
    func avatar(byId id: String) -> AvatarItem? {
        AvatarCatalog.avatar(byId: id)
    }
    
    /// Display items for picker with unlock state for given user: the account rule of the avatar's
    /// source, or a grant from the progression catalog.
    func displayItems(
        for user: AppUser?,
        grants: ProgressionItemGrants,
        avatars: [AvatarItem] = AvatarCatalog.allAvatars
    ) -> [AvatarDisplayItem] {
        let entitlement = user.map { entitlementService.entitlementState(for: $0) } ?? EntitlementState(userTier: .guest, familyId: nil, wasEverInFamily: false, familyRole: nil, tags: [], creatorTierForFamily: nil)
        return avatars.map { item in
            let ref = ProgressionCatalogItemRef(kind: .avatar, id: item.id)
            return AvatarDisplayItem(
                from: item,
                isUnlocked: grants.owns(
                    ref,
                    unlockedByAccount: entitlementService.isUnlocked(avatar: item, entitlement: entitlement)
                ),
                lockText: item.unlockSource == .progression ? grants.lockText(for: ref) : nil
            )
        }
    }
    
    /// Resolve asset name for display from catalog `avatarId`.
    func assetName(for user: AppUser) -> String? {
        if let aid = user.avatarId, let item = AvatarCatalog.avatar(byId: aid) {
            return item.assetName
        }
        return nil
    }
}
