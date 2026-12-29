//
//  UserBadgePillView.swift
//  LicensePlateApp
//
//  A badge in its round frame: on an avatar's corner, in the picker, on the rank screen and in the
//  unlock popup. Filled is the badge as worn; the outline is for lists.
//  Named to avoid conflict with SwiftUI's Badge.
//

import SwiftUI

struct UserBadgePillView: View {
    let badgeId: String
    var size: CGFloat = 24
    var isFilled = true

    var body: some View {
        if let badge = UserBadgeCatalog.definition(byId: badgeId) {
            (isFilled ? badge.filled : badge.outline).image
                .resizable()
                .scaledToFit()
                .padding(size * 0.16)
                .foregroundStyle(Color.Theme.primaryBlue)
                .frame(width: size, height: size)
                .background(Color.Theme.background, in: Circle())
                .overlay(Circle().stroke(Color.Theme.primaryBlue.opacity(0.4), lineWidth: 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("badge.a11y".localized(badge.localizedName))
        }
    }
}

extension UserBadgeDrawing {
    /// Takes the foreground color.
    var image: Image {
        switch self {
        case .asset(let name): return Image(name).renderingMode(.template)
        case .symbol(let name): return Image(systemName: name)
        }
    }
}

private struct AllBadgesPreview: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 16) {
            ForEach(UserBadgeCatalog.all) { badge in
                HStack {
                    UserBadgePillView(badgeId: badge.id, size: 16)
                    UserBadgePillView(badgeId: badge.id, size: 44, isFilled: false)
                    UserBadgePillView(badgeId: badge.id, size: 44)
                }
            }
        }
        .padding()
    }
}

#Preview("Badges, light") { AllBadgesPreview() }

#Preview("Badges, dark") { AllBadgesPreview().preferredColorScheme(.dark) }
