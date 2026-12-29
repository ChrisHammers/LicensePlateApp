//
//  BadgePickerSheet.swift
//  LicensePlateApp
//
//  Pick the badge shown with the avatar, or none. Opened from the profile's license card.
//

import SwiftUI

struct BadgePickerSheet: View {
    let grants: ProgressionItemGrants
    /// The profile has a new badge: save it.
    let onSave: () -> Void
    let onDismiss: () -> Void

    @StateObject private var viewModel: BadgePickerViewModel

    init(
        user: AppUser,
        grants: ProgressionItemGrants,
        onSave: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.grants = grants
        self.onSave = onSave
        self.onDismiss = onDismiss
        _viewModel = StateObject(wrappedValue: BadgePickerViewModel(user: user, grants: grants))
    }

    var body: some View {
        NavigationStack {
            AppBackgroundView {
                ScrollView {
                    ItemPickerGrid(tiles: [noBadgeTile] + viewModel.tiles, onTap: tap) { tile in
                        if tile.id == noBadgeTile.id {
                            Image(systemName: "circle.slash")
                                .font(.system(size: 40))
                                .foregroundStyle(Color.Theme.softBrown)
                                .frame(width: 64, height: 64)
                        } else {
                            UserBadgePillView(badgeId: tile.id, size: 64, isFilled: tile.isPicked)
                        }
                    }
                    .padding(12)
                    .background(Color.Theme.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .padding(16)
                }
            }
            .navigationTitle("badge_picker.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel".localized, action: onDismiss)
                        .foregroundStyle(Color.Theme.primaryBlue)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save".localized) {
                        if viewModel.apply() { onSave() }
                        onDismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                }
            }
            .lockedItemExplanation($viewModel.explained)
            .onChange(of: grants) { _, grants in viewModel.refresh(grants: grants) }
        }
    }

    /// The first card, as tall as the badges.
    private var noBadgeTile: ItemPickerTile {
        ItemPickerTile(id: "none", name: "badge_picker.none".localized, isPicked: viewModel.pickedId == nil, lock: nil)
    }

    private func tap(_ tile: ItemPickerTile) {
        if tile.id == noBadgeTile.id { viewModel.pickNone() } else { viewModel.tap(tile) }
    }
}

// MARK: - Previews

private struct BadgePickerPreview: View {
    let rank: Int

    var body: some View {
        BadgePickerSheet(
            user: AppUser(userName: "scout", avatarId: "raccoon", equippedBadgeId: rank >= 4 ? "compass" : nil),
            grants: ProgressionItemGrants(
                catalog: ProgressionCatalogProvider.shared.current, rankLevel: rank, earnedAchievementIds: []
            ),
            onSave: {},
            onDismiss: {}
        )
    }
}

#Preview("Badges, all locked") { BadgePickerPreview(rank: 1) }

#Preview("Badges, one picked, dark") { BadgePickerPreview(rank: 4).preferredColorScheme(.dark) }

#Preview("Badges, largest text") { BadgePickerPreview(rank: 4).dynamicTypeSize(.accessibility5) }
