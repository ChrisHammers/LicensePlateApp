//
//  AvatarBadgeView.swift
//  LicensePlateApp
//
//  The avatar with its ring. The worn badge is NOT drawn on the picture for now (owner 2026-12-30:
//  rings and frames will carry icons of their own); it is the stamp on the license.
//

import SwiftUI

struct AvatarBadgeView: View {
    let avatarId: String?
    let ringId: String?
    let avatarVariantId: String?
    let legacyFallbackImageName: String?
    let equippedBadgeId: String?
    let avatarSize: CGFloat
    let badgeSize: CGFloat

    /// Set to true to draw the worn badge at the corner of the picture again.
    static let drawsWornBadge = false

    init(
        avatarId: String? = nil,
        ringId: String? = nil,
        avatarVariantId: String? = nil,
        legacyFallbackImageName: String? = nil,
        equippedBadgeId: String? = nil,
        avatarSize: CGFloat = 80,
        badgeSize: CGFloat = 28
    ) {
        self.avatarId = avatarId
        self.ringId = ringId
        self.avatarVariantId = avatarVariantId
        self.legacyFallbackImageName = legacyFallbackImageName
        self.equippedBadgeId = equippedBadgeId
        self.avatarSize = avatarSize
        self.badgeSize = badgeSize
    }
    
    init(user: AppUser, avatarSize: CGFloat = 80, badgeSize: CGFloat = 28) {
        self.avatarId = user.avatarId
        self.ringId = user.equippedRingId
        self.avatarVariantId = user.equippedAvatarVariantId
        self.legacyFallbackImageName = nil
        self.equippedBadgeId = user.equippedBadgeId
        self.avatarSize = avatarSize
        self.badgeSize = badgeSize
    }
    
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            AvatarImageView(
                avatarId: avatarId,
                ringId: ringId,
                variantId: avatarVariantId,
                size: avatarSize,
                showRing: true,
                legacyFallbackImageName: legacyFallbackImageName
            )
            if Self.drawsWornBadge, let badgeId = equippedBadgeId, UserBadgeCatalog.definition(byId: badgeId) != nil {
                UserBadgePillView(badgeId: badgeId, size: badgeSize)
                    .offset(x: 2, y: 2)
            }
        }
    }
}

#Preview("With a worn badge (not drawn for now)") {
    AvatarBadgeView(
        avatarId: "navigator_raccoon",
        equippedBadgeId: "compass",
        avatarSize: 100,
        badgeSize: 32
    )
    .padding()
}

#Preview("No badge") {
    AvatarBadgeView(avatarId: "scout_otter", avatarSize: 80)
        .padding()
}
