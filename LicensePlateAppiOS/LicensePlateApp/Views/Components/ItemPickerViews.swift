//
//  ItemPickerViews.swift
//  LicensePlateApp
//
//  The cards of an item picker (badges, backgrounds, rings, avatar colors) and the popup that says
//  how to earn a locked one. Picked and locked are always said with an icon and words, never only by the drawing.
//

import SwiftUI

struct ItemPickerGrid<Picture: View>: View {
    let tiles: [ItemPickerTile]
    let onTap: (ItemPickerTile) -> Void
    @ViewBuilder let picture: (ItemPickerTile) -> Picture

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// One card per row at accessibility text sizes, so names are not broken mid-word.
    private var columns: [GridItem] {
        dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 120), spacing: 12, alignment: .top)]
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(tiles) { tile in
                ItemPickerTileView(tile: tile, onTap: { onTap(tile) }) { picture(tile) }
            }
        }
    }
}

/// A few cards side by side that scroll sideways; one per row at accessibility text sizes.
struct ItemPickerRow<Picture: View>: View {
    let tiles: [ItemPickerTile]
    let onTap: (ItemPickerTile) -> Void
    @ViewBuilder let picture: (ItemPickerTile) -> Picture

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var tileWidth: CGFloat = 124

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ItemPickerGrid(tiles: tiles, onTap: onTap, picture: picture)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(tiles) { tile in
                        ItemPickerTileView(tile: tile, onTap: { onTap(tile) }) { picture(tile) }
                            .frame(width: tileWidth)
                    }
                }
            }
        }
    }
}

struct ItemPickerTileView<Picture: View>: View {
    let tile: ItemPickerTile
    let onTap: () -> Void
    @ViewBuilder let picture: () -> Picture

    private var stateText: String {
        if tile.isLocked { return "Locked".localized }
        return (tile.isPicked ? "Selected" : "Unlocked").localized
    }

    private var stateIcon: String {
        if tile.isLocked { return "lock.fill" }
        return tile.isPicked ? "checkmark.circle.fill" : "lock.open"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: onTap) {
            VStack(spacing: 8) {
                picture()
                    .opacity(tile.isLocked ? 0.6 : 1)
                    .accessibilityHidden(true)
                Text(tile.name)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Color.Theme.primaryBlue)
                Label(stateText, systemImage: stateIcon)
                    .font(.caption.weight(tile.isPicked ? .bold : .regular))
                    .foregroundStyle(Color.Theme.softBrown)
                if let lock = tile.lock {
                    Text(lock.label)
                        .font(.caption)
                        .foregroundStyle(Color.Theme.softBrown)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color.Theme.background, in: shape)
            .overlay(shape.strokeBorder(
                tile.isPicked ? Color.Theme.primaryBlue : Color.Theme.softBrown.opacity(0.3),
                lineWidth: tile.isPicked ? 2.5 : 1
            ))
            .contentShape(shape)
        }
        // Plain style: in a List row, default-style buttons all fire on a single row tap.
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.lock.map { "\(tile.name), \($0.instruction)" } ?? tile.name)
        .accessibilityValue(stateText)
        .accessibilityHint((tile.isLocked ? "item_picker.locked.hint" : "Double tap to select").localized)
        .accessibilityAddTraits(tile.isPicked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, onTap)
    }
}

/// How to earn a locked item. It explains only: there is no purchase or sign-up button here.
struct LockedItemExplanationPopup: View {
    let name: String
    let lock: ItemLock
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .accessibilityHidden(true)

            VStack(spacing: 14) {
                Text(name)
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Label(lock.label, systemImage: lock.systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.Theme.softBrown)
                Text(lock.instruction)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Color.Theme.primaryBlue)
                if !lock.message.isEmpty {
                    Text(lock.message)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
                Button(action: onDismiss) {
                    Text("Done".localized)
                        .font(.system(.subheadline, design: .rounded).weight(.medium))
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibleButton(label: "Done".localized, hint: "Dismiss".localized)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .unlockPopupCard()
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, onDismiss)
        }
    }
}

extension View {
    /// Shows how to earn `tile` over this screen while it is set.
    func lockedItemExplanation(_ tile: Binding<ItemPickerTile?>) -> some View {
        overlay {
            if let shown = tile.wrappedValue, let lock = shown.lock {
                LockedItemExplanationPopup(name: shown.name, lock: lock) { tile.wrappedValue = nil }
            }
        }
    }
}

// MARK: - Previews

#Preview("Locked item popup") {
    LockedItemExplanationPopup(
        name: "user_badge.compass.name".localized,
        lock: ItemLock(
            item: ProgressionCatalogItemRef(kind: .badge, id: "compass"),
            grants: ProgressionItemGrants(
                catalog: ProgressionCatalogProvider.shared.current, rankLevel: 1, earnedAchievementIds: []
            )
        ),
        onDismiss: {}
    )
}
