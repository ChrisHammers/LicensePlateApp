//
//  ProgressionItemPresentation.swift
//  LicensePlateApp
//
//  The name and the picture of an item a rank or an achievement gives, for every screen that shows
//  one. A new item kind gets its picture here and in `ProgressionItemPictureView`.
//

import Foundation

struct ProgressionItemPresentation: Equatable, Sendable {

    enum Picture: Equatable, Sendable {
        case avatar(id: String)
        case licenseStyle(id: String)
        case badge(id: String)
        case background(AppBackgroundStyle)
        case ring(id: String)
        case avatarVariant(id: String)
    }

    /// In the app's language.
    let name: String
    /// "New license style".
    let kindLabel: String
    /// Nil for an unlock that names no item.
    let picture: Picture?
    /// The format that adds the kind to the name ("%@ avatar color"). Nil when the name says it
    /// already (rings) or the kind is not known.
    var fullNameFormat: String? = nil

    /// The name with its kind, for a line that stands alone: "Steel avatar color", "Compass badge"
    /// (owner 2026-12-29: "Just saying steel is confusing, what is it? All should say it.").
    var fullName: String { fullNameFormat.map { $0.localized(name) } ?? name }

    /// One spoken line: "New license style: Carbon Edition".
    var spokenText: String { "reward.popup.item.a11y".localized(kindLabel, name) }

    /// "Unlocks: Carbon Edition license style".
    var unlocksText: String { "reward.row.unlocks".localized(fullName) }

    /// SF Symbol for the kind of item.
    var kindIcon: String {
        switch picture {
        case .avatar: return "person.crop.circle.fill"
        case .licenseStyle: return "person.text.rectangle.fill"
        case .badge: return "rosette"
        case .background: return "photo.fill"
        case .ring: return "circle.circle"
        case .avatarVariant: return "paintpalette.fill"
        case nil: return "gift.fill"
        }
    }
}

extension ProgressionItemRegistry {

    /// - Returns: nil for an item that does not exist.
    static func presentation(for item: ProgressionCatalogItemRef) -> ProgressionItemPresentation? {
        switch item.kind {
        case .avatar:
            guard let avatar = AvatarCatalog.avatar(byId: item.id) else { return nil }
            return ProgressionItemPresentation(
                name: avatar.localizedDisplayName,
                kindLabel: "reward.popup.item.avatar".localized,
                picture: .avatar(id: avatar.id),
                fullNameFormat: "reward.item.full.avatar"
            )
        case .licenseStyle:
            guard let style = LicenseCosmetic.catalog.first(where: { $0.id == item.id }) else { return nil }
            return ProgressionItemPresentation(
                name: style.localizedName,
                kindLabel: "reward.popup.item.license_style".localized,
                picture: .licenseStyle(id: style.id),
                fullNameFormat: "reward.item.full.license_style"
            )
        case .badge:
            guard let badge = UserBadgeCatalog.definition(byId: item.id) else { return nil }
            return ProgressionItemPresentation(
                name: badge.localizedName,
                kindLabel: "reward.popup.item.badge".localized,
                picture: .badge(id: badge.id),
                fullNameFormat: "reward.item.full.badge"
            )
        case .background:
            guard let background = AppBackgroundStyle(rawValue: item.id) else { return nil }
            return ProgressionItemPresentation(
                name: background.localizedName,
                kindLabel: "reward.popup.item.background".localized,
                picture: .background(background),
                fullNameFormat: "reward.item.full.background"
            )
        case .ring:
            guard let ring = AvatarRingCatalog.definition(byId: item.id) else { return nil }
            return ProgressionItemPresentation(
                name: ring.localizedName,
                kindLabel: "reward.popup.item.ring".localized,
                picture: .ring(id: ring.id)
            )
        case .avatarVariant:
            guard let variant = AvatarVariantCatalog.definition(byId: item.id) else { return nil }
            return ProgressionItemPresentation(
                name: variant.localizedName,
                kindLabel: "reward.popup.item.avatar_variant".localized,
                picture: .avatarVariant(id: variant.id),
                fullNameFormat: "reward.item.full.avatar_variant"
            )
        }
    }

    static func nameOnly(_ name: String) -> ProgressionItemPresentation {
        ProgressionItemPresentation(name: name, kindLabel: "reward.popup.item.other".localized, picture: nil)
    }
}

extension Rank {
    /// Everything the rank gives, named.
    var itemPresentations: [ProgressionItemPresentation] {
        unlocks.map { unlock in
            unlock.item.flatMap { ProgressionItemRegistry.presentation(for: $0) }
                ?? ProgressionItemRegistry.nameOnly(unlock.title)
        }
    }
}

extension Achievement {
    var itemPresentation: ProgressionItemPresentation? {
        item.flatMap { ProgressionItemRegistry.presentation(for: $0) }
    }
}
