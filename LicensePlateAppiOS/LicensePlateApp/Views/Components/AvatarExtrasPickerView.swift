//
//  AvatarExtrasPickerView.swift
//  LicensePlateApp
//
//  The cards for the picked avatar's color, or for the ring around it. Part of the avatar picker
//  opened from the profile. The screen that shows it adds `.lockedItemExplanation`.
//

import SwiftUI

struct AvatarExtrasPickerView: View {
    enum Kind { case color, ring }

    @ObservedObject var viewModel: AvatarExtrasPickerViewModel
    let kind: Kind
    /// The avatar picked in the grid.
    let avatarId: String?

    private let pictureSize: CGFloat = 64

    var body: some View {
        switch kind {
        case .color:
            ItemPickerGrid(tiles: viewModel.variantTiles, onTap: viewModel.tapVariant) { tile in
                AvatarImageView(avatarId: avatarId, variantId: tile.id, size: pictureSize)
            }
        case .ring:
            ItemPickerGrid(tiles: viewModel.ringTiles, onTap: viewModel.tapRing) { tile in
                AvatarImageView(
                    avatarId: avatarId, ringId: tile.id, variantId: viewModel.pickedVariantId, size: pictureSize
                )
            }
        }
    }
}

// MARK: - Previews

private struct AvatarExtrasPreview: View {
    @StateObject private var viewModel: AvatarExtrasPickerViewModel
    @State private var selectedId: String? = "raccoon"

    private let part: AvatarPickerView.Part

    init(rank: Int, part: AvatarPickerView.Part) {
        self.part = part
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
                extras: viewModel,
                part: part
            )
            .padding(16)
        }
        .lockedItemExplanation($viewModel.explained)
    }
}

#Preview("Avatar part") { AvatarExtrasPreview(rank: 1, part: .avatar) }

#Preview("Colors, locked") { AvatarExtrasPreview(rank: 1, part: .color) }

#Preview("Rings, picked, dark") { AvatarExtrasPreview(rank: 13, part: .ring).preferredColorScheme(.dark) }

#Preview("Rings, iPhone SE width") {
    AvatarExtrasPreview(rank: 8, part: .ring).frame(width: 375).dynamicTypeSize(.xxxLarge)
}

#Preview("Rings, largest text") { AvatarExtrasPreview(rank: 8, part: .ring).dynamicTypeSize(.accessibility5) }
