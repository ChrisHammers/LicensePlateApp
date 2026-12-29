//
//  AvatarExtrasPickerView.swift
//  LicensePlateApp
//
//  Two rows under the picked avatar: its colors and the rings around it. Part of the avatar picker
//  opened from the profile. The screen that shows it adds `.lockedItemExplanation`.
//

import SwiftUI

struct AvatarExtrasPickerView: View {
    @ObservedObject var viewModel: AvatarExtrasPickerViewModel
    /// The avatar picked in the grid.
    let avatarId: String?

    private let pictureSize: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            section("avatar_picker.variants.title") {
                ItemPickerRow(tiles: viewModel.variantTiles, onTap: viewModel.tapVariant) { tile in
                    AvatarImageView(avatarId: avatarId, variantId: tile.id, size: pictureSize)
                }
            }
            section("avatar_picker.rings.title") {
                ItemPickerRow(tiles: viewModel.ringTiles, onTap: viewModel.tapRing) { tile in
                    AvatarImageView(
                        avatarId: avatarId, ringId: tile.id, variantId: viewModel.pickedVariantId, size: pictureSize
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { viewModel.setAvatar(avatarId) }
        .onChange(of: avatarId) { _, avatarId in viewModel.setAvatar(avatarId) }
    }

    private func section<Row: View>(_ titleKey: String, @ViewBuilder row: () -> Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titleKey.localized)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            row()
        }
    }
}

// MARK: - Previews

private struct AvatarExtrasPreview: View {
    @StateObject private var viewModel: AvatarExtrasPickerViewModel
    @State private var selectedId: String? = "raccoon"

    init(rank: Int) {
        _viewModel = StateObject(wrappedValue: AvatarExtrasPickerViewModel(
            user: AppUser(
                userName: "scout", avatarId: "raccoon", equippedRingId: rank >= 8 ? "teal" : nil,
                equippedAvatarVariantId: rank >= 12 ? "steel" : nil
            ),
            grants: ProgressionItemGrants(
                catalog: ProgressionCatalogProvider.shared.current, rankLevel: rank, earnedAchievementIds: []
            )
        ))
    }

    var body: some View {
        ScrollView {
            AvatarPickerView(
                items: AvatarCatalog.allAvatars.map { AvatarDisplayItem(from: $0, isUnlocked: $0.unlockSource == .guest) },
                selectedId: $selectedId,
                onLockedTap: { _, _ in },
                extras: viewModel
            )
            .padding(16)
        }
        .lockedItemExplanation($viewModel.explained)
    }
}

#Preview("Colors and rings, locked") { AvatarExtrasPreview(rank: 1) }

#Preview("Colors and rings, picked, dark") { AvatarExtrasPreview(rank: 13).preferredColorScheme(.dark) }

#Preview("Colors and rings, largest text") { AvatarExtrasPreview(rank: 8).dynamicTypeSize(.accessibility5) }
