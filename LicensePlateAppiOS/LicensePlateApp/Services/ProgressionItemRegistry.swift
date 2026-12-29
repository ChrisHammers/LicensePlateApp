//
//  ProgressionItemRegistry.swift
//  LicensePlateApp
//
//  The one place that says whether an item named in the progression catalog exists.
//

import Foundation

enum ProgressionItemRegistry {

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
        case .ring:
            return AvatarRingCatalog.definition(byId: id) != nil
        case .avatarVariant:
            return AvatarVariantCatalog.definition(byId: id) != nil
        }
    }
}
