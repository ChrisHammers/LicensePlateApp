//
//  AppBackgroundPickerView.swift
//  LicensePlateApp
//
//  The background dropdown in App Preferences, laid out like its other dropdowns. A locked
//  background stays in the menu with a lock and how to earn it.
//

import SwiftUI

struct AppBackgroundPickerView: View {
    @ObservedObject var viewModel: AppBackgroundPickerViewModel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        SettingMenuRow(title: "App Background".localized, description: "Choose background style".localized) {
            // Not a Picker: that draws the lock and the subtitle of an option as rows of their own.
            Menu {
                ForEach(viewModel.tiles, content: option)
            } label: {
                HStack(spacing: 5) {
                    Text(viewModel.pickedName)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
                .padding(.leading, 12)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("App Background".localized)
            .accessibilityValue(viewModel.pickedName)
            .frame(maxWidth: .infinity, alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
        }
    }

    @ViewBuilder private func option(_ tile: ItemPickerTile) -> some View {
        if let lock = tile.lock {
            Button { viewModel.pick(id: tile.id) } label: {
                Text(tile.name)
                Text(lock.instruction)
                Image(systemName: "lock.fill")
            }
            .accessibilityLabel("\(tile.name), \("Locked".localized), \(lock.instruction)")
        } else {
            Toggle(tile.name, isOn: Binding(get: { tile.isPicked }, set: { _ in viewModel.pick(id: tile.id) }))
        }
    }
}

// MARK: - Previews

private struct AppBackgroundPickerPreview: View {
    let rank: Int
    @StateObject private var viewModel = AppBackgroundPickerViewModel(
        store: AppBackgroundStore(defaults: UserDefaults(suiteName: "preview.background") ?? .standard)
    )

    /// The shipped catalog locks no background, so this one gives Characters at rank 6.
    private var catalog: ProgressionCatalog {
        var catalog = ProgressionCatalogLoader.loadBundled()
        if let index = catalog.rankLadder.ranks.firstIndex(where: { $0.level == 6 }) {
            catalog.rankLadder.ranks[index].unlocks = [
                ProgressionCatalogRankUnlock(
                    titleKey: "Characters", icon: "photo.fill", kind: .cosmetic,
                    item: AppBackgroundStyle.characters.itemRef
                )
            ]
        }
        return catalog
    }

    var body: some View {
        List {
            AppBackgroundPickerView(viewModel: viewModel)
        }
        .lockedItemExplanation($viewModel.explained)
        .onAppear {
            viewModel.refresh(
                grants: ProgressionItemGrants(catalog: catalog, rankLevel: rank, earnedAchievementIds: []),
                userId: nil
            )
        }
    }
}

#Preview("Backgrounds, one locked") { AppBackgroundPickerPreview(rank: 1) }

#Preview("Backgrounds, all earned, dark") { AppBackgroundPickerPreview(rank: 6).preferredColorScheme(.dark) }

#Preview("Backgrounds, largest text") { AppBackgroundPickerPreview(rank: 1).dynamicTypeSize(.accessibility5) }
