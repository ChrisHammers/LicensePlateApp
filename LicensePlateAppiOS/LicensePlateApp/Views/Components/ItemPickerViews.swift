//
//  ItemPickerViews.swift
//  LicensePlateApp
//
//  The cards of an item picker (badges, rings, avatar colors) and the popup that says
//  how to earn a locked one. Picked and locked are always said with an icon and words, never only by the drawing.
//

import SwiftUI

/// The cards of one picker, all as tall as the tallest one, whatever each of them says.
struct ItemPickerGrid<Picture: View>: View {
    let tiles: [ItemPickerTile]
    let onTap: (ItemPickerTile) -> Void
    @ViewBuilder let picture: (ItemPickerTile) -> Picture

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // One card per row at accessibility text sizes, so names are not broken mid-word.
        EqualHeightGrid(minimumColumnWidth: dynamicTypeSize.isAccessibilitySize ? nil : 150, spacing: 12) {
            ForEach(tiles) { tile in
                ItemPickerTileView(tile: tile, onTap: { onTap(tile) }) { picture(tile) }
            }
        }
    }
}

/// A grid whose cells all get the height of the tallest one. It measures every cell, so it is for
/// short lists only.
struct EqualHeightGrid: Layout {
    /// Nil gives one column.
    let minimumColumnWidth: CGFloat?
    let spacing: CGFloat

    private struct Metrics {
        let columns: Int
        let cell: CGSize
    }

    private func metrics(width: CGFloat, subviews: Subviews) -> Metrics {
        let columns = minimumColumnWidth.map { max(1, Int((width + spacing) / ($0 + spacing))) } ?? 1
        let cellWidth = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let height = subviews
            .map { $0.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height }
            .max() ?? 0
        return Metrics(columns: columns, cell: CGSize(width: cellWidth, height: height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        guard width.isFinite, !subviews.isEmpty else { return CGSize(width: width.isFinite ? width : 320, height: 0) }
        let metrics = metrics(width: width, subviews: subviews)
        let rows = CGFloat((subviews.count + metrics.columns - 1) / metrics.columns)
        return CGSize(width: width, height: rows * metrics.cell.height + (rows - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let metrics = metrics(width: bounds.width, subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            let column = CGFloat(index % metrics.columns)
            let row = CGFloat(index / metrics.columns)
            subview.place(
                at: CGPoint(
                    x: bounds.minX + column * (metrics.cell.width + spacing),
                    y: bounds.minY + row * (metrics.cell.height + spacing)
                ),
                proposal: ProposedViewSize(metrics.cell)
            )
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
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .top)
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

private struct ItemPickerGridPreview: View {
    let names: [String]

    private var tiles: [ItemPickerTile] {
        let lock = ItemLock(
            item: ProgressionCatalogItemRef(kind: .ring, id: "navy_double"),
            grants: ProgressionItemGrants(
                catalog: ProgressionCatalogProvider.shared.current, rankLevel: 1, earnedAchievementIds: []
            )
        )
        return names.enumerated().map { index, name in
            ItemPickerTile(id: name, name: name, isPicked: index == 0, lock: index == 2 ? lock : nil)
        }
    }

    var body: some View {
        ScrollView {
            ItemPickerGrid(tiles: tiles, onTap: { _ in }) { _ in
                AvatarImageView(avatarId: "raccoon", ringId: "navy_double", size: 64)
            }
            .padding()
        }
    }
}

#Preview("Picked, unlocked, locked: Spanish") {
    ItemPickerGridPreview(names: ["Acero", "Anillo verde azulado", "Anillo doble azul marino"])
}

#Preview("Picked, unlocked, locked: French, dark") {
    ItemPickerGridPreview(names: ["Acier", "Capitaine de la famille", "Explorateur de la première heure"])
        .preferredColorScheme(.dark)
}

#Preview("Picked, unlocked, locked: accessibility text") {
    ItemPickerGridPreview(names: ["Acier", "Capitaine de la famille", "Explorateur de la première heure"])
        .dynamicTypeSize(.accessibility3)
}
