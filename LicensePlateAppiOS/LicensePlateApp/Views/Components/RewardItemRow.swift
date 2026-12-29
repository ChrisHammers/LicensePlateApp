//
//  RewardItemRow.swift
//  LicensePlateApp
//
//  The item a rank or an achievement gives, inside its card: one line of text, or its picture.
//

import SwiftUI

struct RewardItemRow: View {
    enum Style { case text, picture }

    let item: ProgressionItemPresentation
    let isEarned: Bool
    var style: Style = .text
    /// The icon's color in the text style, once earned.
    var tint: Color = Color.Theme.primaryBlue

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 22

    private var stateIcon: String { isEarned ? "checkmark.circle.fill" : "lock.fill" }

    var body: some View {
        Group {
            switch style {
            case .text: textRow
            case .picture: pictureRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style == .text ? "\(item.unlocksText), \(item.kindLabel)" : item.spokenText)
    }

    @ViewBuilder private var textRow: some View {
        // Above the words at accessibility text sizes, so that they get the whole width.
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) { kindImage; stateImage }
                unlocksText
            }
        } else {
            HStack(spacing: 8) { kindImage; unlocksText; stateImage }
        }
    }

    private var textColor: Color { isEarned ? Color.Theme.primaryBlue : Color.Theme.softBrown }

    private var kindImage: some View {
        Image(systemName: item.kindIcon)
            .font(.system(size: iconSize / 2, weight: .semibold))
            .foregroundStyle(isEarned ? tint : Color.Theme.softBrown)
            .frame(width: iconSize, height: iconSize)
            .background((isEarned ? tint : Color.Theme.softBrown).opacity(0.14), in: Circle())
    }

    private var unlocksText: some View {
        Text(item.unlocksText)
            .font(.caption.weight(.medium))
            .foregroundStyle(textColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var stateImage: some View {
        Image(systemName: stateIcon)
            .font(.caption2)
            .foregroundStyle(textColor)
    }

    private var pictureRow: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if let picture = item.picture {
                ProgressionItemPictureView(picture: picture, width: 80, isEarned: isEarned)
                    .opacity(isEarned ? 1 : 0.6)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.Theme.primaryBlue)
                Label((isEarned ? "Unlocked" : "Locked").localized, systemImage: stateIcon)
                    .font(.caption2)
                    .foregroundStyle(Color.Theme.softBrown)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Previews

private struct RewardItemRowPreview: View {
    let style: RewardItemRow.Style

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(ProgressionCatalogProjection.rankLadder(from: ProgressionCatalogLoader.loadBundled()).ranks) { rank in
                    ForEach(Array(rank.itemPresentations.enumerated()), id: \.offset) { _, item in
                        RewardItemRow(item: item, isEarned: true, style: style, tint: rank.accent)
                        RewardItemRow(item: item, isEarned: false, style: style)
                    }
                }
            }
            .padding()
        }
    }
}

#Preview("Reward rows, text") { RewardItemRowPreview(style: .text) }

#Preview("Reward rows, text, dark") { RewardItemRowPreview(style: .text).preferredColorScheme(.dark) }

#Preview("Reward rows, text, largest") { RewardItemRowPreview(style: .text).dynamicTypeSize(.accessibility5) }

#Preview("Reward rows, pictures") { RewardItemRowPreview(style: .picture) }
