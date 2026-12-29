//
//  AvatarImageView.swift
//  LicensePlateApp
//
//  Displays avatar by avatarId (catalog) in its picked color, with the picked ring; respects
//  assetSource (MVP: bundle only).
//

import SwiftUI

/// Same as ``AvatarImageView``; use whichever name reads best at the call site.
typealias AvatarView = AvatarImageView

struct AvatarImageView: View {
    let avatarId: String?
    /// The player's picked ring and avatar color, as stored; nil or unknown draws the plain avatar.
    let ringId: String?
    let variantId: String?
    let size: CGFloat
    /// False draws no ring at all, neither the picked one nor the thin outline.
    let showRing: Bool
    /// Unused leftover for callers that still pass a name; catalog `avatarId` is authoritative.
    let legacyFallbackImageName: String?
    
    init(
        avatarId: String? = nil,
        ringId: String? = nil,
        variantId: String? = nil,
        size: CGFloat = 80,
        showRing: Bool = true,
        legacyFallbackImageName: String? = nil
    ) {
        self.avatarId = avatarId
        self.ringId = ringId
        self.variantId = variantId
        self.size = size
        self.showRing = showRing
        self.legacyFallbackImageName = legacyFallbackImageName
    }
    
    /// Convenience: build from AppUser (avatar, ring and avatar color).
    init(user: AppUser, size: CGFloat = 80, showRing: Bool = true) {
        self.avatarId = user.avatarId
        self.ringId = user.equippedRingId
        self.variantId = user.equippedAvatarVariantId
        self.size = size
        self.showRing = showRing
        self.legacyFallbackImageName = nil
    }
    
    private var resolvedImage: Image? {
        if let aid = avatarId, let item = AvatarCatalog.avatar(byId: aid) {
            switch item.assetSource {
            case .bundled:
                if let ui = AvatarCatalog.image(forAvatarId: aid, variantId: variantId) {
                    return Image(uiImage: ui)
                }
            case .downloaded:
                break // Future: load from URL/cache
            }
        }
        if let legacy = legacyFallbackImageName, let ui = UIImage(named: legacy) {
            return Image(uiImage: ui)
        }
        return nil
    }
    
    var body: some View {
        Group {
            if let img = resolvedImage {
                img
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            if showRing, let ring = AvatarRingCatalog.drawn(id: ringId) {
                AvatarRingOverlay(ring: ring, shape: Circle(), avatarSize: size)
            } else if showRing {
                Circle()
                    .stroke(Color.Theme.primaryBlue.opacity(0.3), lineWidth: 2)
            }
        }
    }
}

#Preview("From catalog ID") {
    AvatarImageView(avatarId: "navigator_raccoon", size: 80)
        .padding()
}

#Preview("AppUser") {
    let user = AppUser(userName: "Scout", avatarId: "scout_otter")
    return AvatarImageView(user: user, size: 100)
        .padding()
}

#Preview("Rings and colors") {
    VStack(spacing: 16) {
        ForEach([22, 44, 100], id: \.self) { size in
            HStack(spacing: 16) {
                ForEach(AvatarRingCatalog.all) { ring in
                    AvatarImageView(avatarId: "raccoon", ringId: ring.id, variantId: "steel", size: size)
                }
            }
        }
    }
    .padding()
}
