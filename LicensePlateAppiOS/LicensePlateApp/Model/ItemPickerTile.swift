//
//  ItemPickerTile.swift
//  LicensePlateApp
//
//  One card of an item picker (badges, backgrounds, rings, avatar colors) and the words on a locked one. A lock only
//  explains: it has no field for an offer, so an earned item can never show a purchase button.
//

import Foundation

struct ItemPickerTile: Identifiable, Equatable {
    let id: String
    /// In the app's language.
    let name: String
    let isPicked: Bool
    /// Nil when the player has the item.
    let lock: ItemLock?

    var isLocked: Bool { lock != nil }
}

/// How to earn a locked item, already in the app's language.
struct ItemLock: Equatable {
    let systemImage: String
    /// Short, for the card: "Rank 4".
    let label: String
    /// What to do: "Reach Rank 4: Navigator".
    let instruction: String
    let message: String
    let analyticsSource: String

    init(systemImage: String, label: String, instruction: String, message: String, analyticsSource: String) {
        self.systemImage = systemImage
        self.label = label
        self.instruction = instruction
        self.message = message
        self.analyticsSource = analyticsSource
    }

    /// An item a rank or an achievement gives.
    init(item: ProgressionCatalogItemRef, grants: ProgressionItemGrants) {
        let text = grants.lockText(for: item)
        let source: String
        switch grants.requirement(for: item) {
        case .rank: source = "rank"
        case .achievement: source = "achievement"
        case nil: source = "unavailable"
        }
        self.init(
            systemImage: AvatarUnlockSource.progression.lockIconName,
            label: text.label,
            instruction: text.instruction,
            message: text.message,
            analyticsSource: source
        )
    }
}
