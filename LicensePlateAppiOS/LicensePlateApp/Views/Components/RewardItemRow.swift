//
//  RewardItemRow.swift
//  LicensePlateApp
//
//  The item a rank or an achievement gives, inside its card: picture, name, earned or not.
//

import SwiftUI

struct RewardItemRow: View {
    let item: ProgressionItemPresentation
    let isEarned: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if let picture = item.picture {
                ProgressionItemPictureView(picture: picture, width: 80, isEarned: isEarned)
                    .opacity(isEarned ? 1 : 0.6)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.Theme.primaryBlue)
                Label((isEarned ? "Unlocked" : "Locked").localized,
                      systemImage: isEarned ? "checkmark.circle.fill" : "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(Color.Theme.softBrown)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenText)
    }
}

#Preview("Reward rows") {
    VStack(spacing: 16) {
        ForEach(ProgressionCatalogProjection.rankLadder(from: ProgressionCatalogLoader.loadBundled()).ranks) { rank in
            ForEach(Array(rank.itemPresentations.enumerated()), id: \.offset) { _, item in
                RewardItemRow(item: item, isEarned: true)
                RewardItemRow(item: item, isEarned: false)
            }
        }
    }
    .padding()
}
