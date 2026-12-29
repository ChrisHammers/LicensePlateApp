//
//  AvatarPickerView.swift
//  LicensePlateApp
//
//  Avatar locker, laid out like the explorers license styles screen
//  (`DriversLicenseWalletView`): the selected avatar large on top, a header with
//  its name and the unlocked count, an All / Unlocked / Locked filter, then a grid
//  of cards (two per row on iPhone). Unlocked avatars come first.
//
//  Not scrollable by itself — the caller puts it in a ScrollView, so the onboarding
//  screen can keep its own title above it.
//

import SwiftUI

struct AvatarPickerView: View {
    let items: [AvatarDisplayItem]
    @Binding var selectedId: String?
    let onLockedTap: (AvatarDisplayItem, AvatarUnlockSource) -> Void
    /// The colors and rings under the picked avatar. Nil (onboarding) shows neither. The caller
    /// observes it, so the picture on top follows a pick.
    var extras: AvatarExtrasPickerViewModel? = nil

    enum Filter: String, CaseIterable, Identifiable {
        case all, unlocked, locked
        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .all: return "All".localized
            case .unlocked: return "Unlocked".localized
            case .locked: return "Locked".localized
            }
        }

        /// The cards to show: this filter's avatars, unlocked first, catalog order
        /// kept inside each group (the license screen also puts owned styles first).
        func visibleItems(from items: [AvatarDisplayItem]) -> [AvatarDisplayItem] {
            let filtered = items.filter { item in
                switch self {
                case .all: return true
                case .unlocked: return item.isUnlocked
                case .locked: return !item.isUnlocked
                }
            }
            return filtered.filter(\.isUnlocked) + filtered.filter { !$0.isUnlocked }
        }
    }

    @State private var filter: Filter = .all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Two per row on every iPhone (the 375 pt ones included), more on iPad.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// One card per row at accessibility text sizes, so names and tags are not broken mid-word.
    private var columns: [GridItem] {
        dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 150), spacing: 14)]
    }

    private var selectedItem: AvatarDisplayItem? {
        items.first { $0.id == selectedId }
    }

    /// The avatar's name, then its color and its ring when they are not the plain ones.
    private var selectedText: String {
        ([selectedItem?.displayName ?? "None".localized] + (extras?.pickedNames(onAvatarId: selectedId) ?? []))
            .joined(separator: ", ")
    }

    private var unlockedCount: Int {
        items.filter(\.isUnlocked).count
    }

    var body: some View {
        VStack(spacing: 18) {
            hero
                .padding(.top, 4)

            header

            if let extras {
                AvatarExtrasPickerView(viewModel: extras, avatarId: selectedId)
            }

            Picker("Filter".localized, selection: $filter) {
                ForEach(Filter.allCases) { Text($0.localizedTitle).tag($0) }
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(filter.visibleItems(from: items)) { item in
                    AvatarPickerItemView(
                        item: item,
                        isSelected: item.id == selectedId
                    ) {
                        guard item.isUnlocked else {
                            onLockedTap(item, item.unlockSource)
                            return
                        }
                        withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8)) {
                            selectedId = item.id
                        }
                    }
                }
            }
        }
    }

    // MARK: - Top

    private var hero: some View {
        let tint = selectedItem?.rarity.color ?? Color.Theme.primaryBlue
        return AvatarCircleImage(item: selectedItem, size: 150, variantId: extras?.pickedVariantId)
            .overlay {
                if let ring = AvatarRingCatalog.drawn(id: extras?.pickedRingId) {
                    AvatarRingOverlay(ring: ring, shape: Circle(), avatarSize: 150)
                } else {
                    Circle().strokeBorder(tint, lineWidth: 3)
                }
            }
            .shadow(color: tint.opacity(0.45), radius: 14)
            .accessibilityHidden(true)   // the header reads the selected name
    }

    /// Title left, count right; stacked at accessibility text sizes so neither is broken mid-word.
    private var header: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            VStack(alignment: .leading, spacing: 1) {
                Text("Avatars".localized)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text(selectedItem?.displayName ?? "None".localized)
                    .font(.subheadline)
                    .foregroundStyle(selectedItem?.rarity.color ?? .secondary)
                    .accessibilityLabel("\("Selected".localized): \(selectedText)")
            }
            if !stacked { Spacer() }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 1) {
                Text("\(unlockedCount)/\(items.count)")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(.primary)
                Text("Unlocked".localized.uppercased())
                    .font(.caption2.weight(.bold))
                    .kerning(0.8)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\("Unlocked".localized): \(unlockedCount)/\(items.count)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Circle image

/// A bundled avatar clipped to a circle; a person glyph when there is no bundled image.
struct AvatarCircleImage: View {
    let item: AvatarDisplayItem?
    let size: CGFloat
    var variantId: String? = nil

    private var image: UIImage? {
        guard let item, item.assetSource == .bundled else { return nil }
        return AvatarCatalog.image(forAvatarId: item.id, variantId: variantId)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.Theme.primaryBlue.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

// MARK: - Previews

private struct AvatarPickerPreviewHost: View {
    @State var selectedId: String? = "raccoon"
    let items = AvatarCatalog.allAvatars.map {
        AvatarDisplayItem(from: $0, isUnlocked: $0.unlockSource == .guest || $0.unlockSource == .signedUp)
    }

    var body: some View {
        ScrollView {
            AvatarPickerView(items: items, selectedId: $selectedId, onLockedTap: { _, _ in })
                .padding(16)
        }
    }
}

#Preview("Avatar locker — Light") { AvatarPickerPreviewHost() }

#Preview("Avatar locker — Dark") { AvatarPickerPreviewHost().preferredColorScheme(.dark) }

#Preview("Avatar locker — iPhone SE width") {
    AvatarPickerPreviewHost().frame(width: 375)
}

#Preview("Avatar locker — Accessibility text") {
    AvatarPickerPreviewHost().environment(\.dynamicTypeSize, .accessibility2)
}
