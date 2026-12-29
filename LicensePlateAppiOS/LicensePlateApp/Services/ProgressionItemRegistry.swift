//
//  ProgressionItemRegistry.swift
//  LicensePlateApp
//
//  The one place that says whether an item named in the progression catalog exists.
//

import Foundation

enum ProgressionItemRegistry {

    /// Kinds without a registry yet accept any id; add their lookup here when the registry exists.
    static func exists(kind: ProgressionCatalogItemKind, id: String) -> Bool {
        switch kind {
        case .avatar:
            return AvatarCatalog.avatar(byId: id) != nil
        case .licenseStyle:
            return LicenseCosmetic.catalog.contains { $0.id == id }
        case .badge:
            return UserBadgeCatalog.definition(byId: id) != nil
        case .background:
            return AppBackgroundStyle(rawValue: id) != nil
        case .ring, .avatarVariant:
            return true
        }
    }
}
