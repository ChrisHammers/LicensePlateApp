//
//  AppBackgroundPickerView.swift
//  LicensePlateApp
//
//  The background choice in App Preferences. The screen shows how to earn a locked one
//  (`lockedItemExplanation`), so the popup covers the whole screen and not this card.
//

import SwiftUI

struct AppBackgroundPickerView: View {
    @ObservedObject var viewModel: AppBackgroundPickerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("App Background".localized)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityAddTraits(.isHeader)
                Text("Choose background style".localized)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)

            ItemPickerGrid(tiles: viewModel.tiles, onTap: viewModel.tap) { tile in
                if let style = AppBackgroundStyle(rawValue: tile.id) {
                    AppBackgroundThumbnailView(style: style, width: 64)
                }
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Previews

private struct AppBackgroundPickerPreview: View {
    let rank: Int
    @StateObject private var viewModel = AppBackgroundPickerViewModel(
        store: AppBackgroundStore(defaults: UserDefaults(suiteName: "preview.background") ?? .standard)
    )

    var body: some View {
        List {
            AppBackgroundPickerView(viewModel: viewModel)
                .listRowBackground(Color.Theme.cardBackground)
        }
        .lockedItemExplanation($viewModel.explained)
        .onAppear {
            viewModel.refresh(
                grants: ProgressionItemGrants(
                    catalog: ProgressionCatalogProvider.shared.current, rankLevel: rank, earnedAchievementIds: []
                ),
                userId: nil
            )
        }
    }
}

#Preview("Backgrounds, one locked") { AppBackgroundPickerPreview(rank: 1) }

#Preview("Backgrounds, all earned, dark") { AppBackgroundPickerPreview(rank: 6).preferredColorScheme(.dark) }

#Preview("Backgrounds, largest text") { AppBackgroundPickerPreview(rank: 1).dynamicTypeSize(.accessibility5) }
