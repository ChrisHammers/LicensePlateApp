//
//  BadgePickerGrid.swift
//  LicensePlateApp
//
//  Pick the badge worn as the stamp on the license, or none. One part of the license picker
//  (`DriversLicenseWalletView`), beside the license styles.
//

import SwiftUI

struct BadgePickerGrid: View {
    @ObservedObject var viewModel: BadgePickerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("badge_picker.title".localized)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text("badge_picker.stamp_note".localized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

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

private struct BadgePickerGridPreview: View {
    @StateObject private var viewModel: BadgePickerViewModel

    init(rank: Int) {
        _viewModel = StateObject(wrappedValue: BadgePickerViewModel(
            user: AppUser(userName: "scout", avatarId: "raccoon", equippedBadgeId: rank >= 4 ? "compass" : nil),
            grants: ProgressionItemGrants(
                catalog: ProgressionCatalogProvider.shared.current, rankLevel: rank, earnedAchievementIds: []
            )
        ))
    }

    var body: some View {
        AppBackgroundView {
            ScrollView {
                BadgePickerGrid(viewModel: viewModel).padding(16)
            }
        }
        .lockedItemExplanation($viewModel.explained)
    }
}

#Preview("Badges, all locked") { BadgePickerGridPreview(rank: 1) }

#Preview("Badges, one picked, dark") { BadgePickerGridPreview(rank: 4).preferredColorScheme(.dark) }

#Preview("Badges, largest text") { BadgePickerGridPreview(rank: 4).dynamicTypeSize(.accessibility5) }
