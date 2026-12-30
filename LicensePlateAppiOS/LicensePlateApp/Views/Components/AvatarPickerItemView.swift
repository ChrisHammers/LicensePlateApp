//
//  AvatarPickerItemView.swift
//  LicensePlateApp
//
//  One card in the avatar grid, built like the explorers license style card
//  (`CosmeticTile`): locked avatars are grey and dimmed under a lock with how to
//  unlock them. As on the license cards, the border, glow, check mark and label are
//  the rarity color; the selected check sits on the avatar's top-right. Every card names
//  where the avatar comes from in an `UnlockSourceTag` under the rarity, grayed when locked
//  like the license screen's tag (owner 2026-12-05 chose the gray after comparing both).
//

import SwiftUI

struct AvatarPickerItemView: View {
    let item: AvatarDisplayItem
    let isSelected: Bool
    var avatarSize: CGFloat = 112
    let onTap: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// As on the license style card (`CosmeticTile`): at the regular text sizes several cards share
    /// a row, so every text stays on one line and shrinks to fit, and the cards of a row keep one
    /// height in every language (owner 2026-12-30). At the accessibility sizes one card fills the
    /// row and its texts wrap at full size.
    private var keepsOneLine: Bool { !dynamicTypeSize.isAccessibilitySize }

    private var rarityColor: Color { item.rarity.color }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 9) {
                ZStack {
                    AvatarCircleImage(item: item, size: avatarSize)
                        .saturation(item.isUnlocked ? 1 : 0)
                        .opacity(item.isUnlocked ? 1 : 0.5)

                    if !item.isUnlocked { lockOverlay }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected { selectedCheck.padding(2) }
                }

                VStack(spacing: 4) {
                    if keepsOneLine {
                        OneLineLabel(text: item.displayName, font: .subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    } else {
                        Text(item.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    CardRarityLine(rarity: item.rarity, stateText: isSelected ? "Selected".localized : nil,
                                   singleLine: keepsOneLine)
                    // Grayed on a locked card, like the avatar above it and the license screen's tag.
                    UnlockSourceTag(item.unlockSource, label: item.sourceLabel, singleLine: keepsOneLine)
                        .saturation(item.isUnlocked ? 1 : 0)
                        .opacity(item.isUnlocked ? 1 : 0.5)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isSelected ? rarityColor : rarityColor.opacity(0.22),
                              lineWidth: isSelected ? 2.5 : 1))
            .shadow(color: isSelected ? rarityColor.opacity(0.45) : .clear, radius: 10)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.displayName), \(item.rarity.title), \(item.lockLabel)")
        .accessibilityValue(
            item.isUnlocked
                ? (isSelected ? "Selected".localized : "Unlocked".localized)
                : "Locked".localized   // the label already names the unlock type
        )
        .accessibilityHint(item.isUnlocked ? "Double tap to select".localized : "Double tap for unlock options".localized)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var lockOverlay: some View {
        ZStack {
            Circle().fill(.black.opacity(0.28))
            VStack(spacing: 4) {
                Image(systemName: item.unlockSource.lockIconName)
                    .font(.system(size: 16, weight: .bold))
                Text(item.lockLabel)
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(item.lockText == nil ? 2 : 3).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .padding(6)
        }
        .frame(width: avatarSize, height: avatarSize)
    }

    private var selectedCheck: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .black))
            .foregroundStyle(item.rarity.glyphOnColor)
            .frame(width: 22, height: 22)
            .background(rarityColor, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
    }
}

#Preview("Unlocked selected") {
    let item = AvatarDisplayItem(from: AvatarCatalog.guestAvatars[0], isUnlocked: true)
    return AvatarPickerItemView(item: item, isSelected: true, onTap: {})
        .frame(width: 170)
        .padding()
}

#Preview("Unlocked") {
    let item = AvatarDisplayItem(from: AvatarCatalog.signedUpAvatars[0], isUnlocked: true)
    return AvatarPickerItemView(item: item, isSelected: false, onTap: {})
        .frame(width: 170)
        .padding()
}

#Preview("Unlocked founder") {
    let item = AvatarDisplayItem(from: AvatarCatalog.founderAvatars[0], isUnlocked: true)
    return AvatarPickerItemView(item: item, isSelected: false, onTap: {})
        .frame(width: 170)
        .padding()
}

#Preview("Locked - rank reward") {
    let avatar = AvatarItem(id: "raccoon", displayName: "Navigator Raccoon", unlockSource: .progression, rarity: .epic)
    let item = AvatarDisplayItem(from: avatar, isUnlocked: false, lockText: .previewRank)
    return AvatarPickerItemView(item: item, isSelected: false, onTap: {})
        .frame(width: 170)
        .padding()
}

#Preview("Locked") {
    let item = AvatarDisplayItem(from: AvatarCatalog.founderAvatars[0], isUnlocked: false)
    return AvatarPickerItemView(item: item, isSelected: false, onTap: {})
        .frame(width: 170)
        .padding()
}
