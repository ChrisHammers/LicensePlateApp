//
//  ProgressionItemGrants.swift
//  LicensePlateApp
//
//  Which items named in the progression catalog a player has: every rank up to the current one
//  and every earned achievement gives the item it names. Derived each time, never stored, so it
//  survives a reinstall and works offline. `AchievementProgressViewModel.itemGrants` is the live
//  value; pass it on instead of building another one.
//

import Foundation

/// How the catalog gives an item.
enum ProgressionItemRequirement: Equatable, Sendable {
    case rank(level: Int)
    case achievement(id: String)
}

struct ProgressionItemGrants: Equatable, Sendable {

    /// The items the player has through a rank or an achievement.
    let granted: Set<ProgressionCatalogItemRef>
    /// False until the server's XP and achievement records were read for this user. Before that a
    /// missing grant means "not known yet", so nothing already equipped may be taken off.
    let isProgressionKnown: Bool

    private struct Source: Equatable, Sendable {
        let requirement: ProgressionItemRequirement
        let titleKey: String
        /// How to earn it; nil for a rank.
        let detailKey: String?
        let isSecret: Bool
    }

    /// Every item the catalog names, switched-off achievements included.
    private let governed: Set<ProgressionCatalogItemRef>
    /// The first reachable place that names each item: ranks by level, then achievements in order.
    private let sources: [ProgressionCatalogItemRef: Source]

    /// Nothing granted and nothing known: the value before a user is there.
    static let empty = ProgressionItemGrants(
        granted: [], isProgressionKnown: false, governed: [], sources: [:]
    )

    private init(
        granted: Set<ProgressionCatalogItemRef>,
        isProgressionKnown: Bool,
        governed: Set<ProgressionCatalogItemRef>,
        sources: [ProgressionCatalogItemRef: Source]
    ) {
        self.granted = granted
        self.isProgressionKnown = isProgressionKnown
        self.governed = governed
        self.sources = sources
    }

    init(
        catalog: ProgressionCatalog,
        rankLevel: Int,
        earnedAchievementIds: Set<String>,
        isProgressionKnown: Bool = true
    ) {
        var granted: Set<ProgressionCatalogItemRef> = []
        var governed: Set<ProgressionCatalogItemRef> = []
        var sources: [ProgressionCatalogItemRef: Source] = [:]

        for rank in catalog.rankLadder.ranks.sorted(by: { $0.level < $1.level }) {
            for item in rank.unlocks.compactMap(\.item) {
                governed.insert(item)
                if rank.level <= rankLevel { granted.insert(item) }
                if sources[item] == nil {
                    sources[item] = Source(
                        requirement: .rank(level: rank.level),
                        titleKey: rank.titleKey,
                        detailKey: nil,
                        isSecret: false
                    )
                }
            }
        }
        for achievement in catalog.achievements {
            guard let item = achievement.item else { continue }
            governed.insert(item)
            if earnedAchievementIds.contains(achievement.id) { granted.insert(item) }
            // A switched-off achievement cannot be earned, so it is never the answer to "how".
            if !achievement.hidden, sources[item] == nil {
                sources[item] = Source(
                    requirement: .achievement(id: achievement.id),
                    titleKey: achievement.titleKey,
                    detailKey: achievement.detailKey,
                    isSecret: achievement.isSecret
                )
            }
        }

        self.init(
            granted: granted,
            isProgressionKnown: isProgressionKnown,
            governed: governed,
            sources: sources
        )
    }

    func isGranted(_ item: ProgressionCatalogItemRef) -> Bool { granted.contains(item) }

    /// Whether the catalog names the item anywhere.
    func isGoverned(_ item: ProgressionCatalogItemRef) -> Bool { governed.contains(item) }

    /// The first rank or achievement that gives the item; nil when nothing reachable does.
    func requirement(for item: ProgressionCatalogItemRef) -> ProgressionItemRequirement? {
        sources[item]?.requirement
    }

    /// The one ownership rule: the item's own account rule passes, or the catalog grants it.
    /// Pass false for an item whose only way in is the catalog.
    func owns(_ item: ProgressionCatalogItemRef, unlockedByAccount: Bool) -> Bool {
        unlockedByAccount || isGranted(item)
    }

    /// An equipped item the catalog names stays usable while progression is still unknown.
    func keepsEquipped(_ item: ProgressionCatalogItemRef) -> Bool {
        !isProgressionKnown && isGoverned(item)
    }

    /// What to tell the player about an item that is earned through progression.
    func lockText(for item: ProgressionCatalogItemRef) -> ProgressionItemLockText {
        guard let source = sources[item] else { return .unavailable }
        switch source.requirement {
        case .rank(let level):
            return ProgressionItemLockText(
                label: "Rank %d".localized(level),
                instruction: "Reach Rank %d: %@".localized(level, source.titleKey.localized),
                message: "Earn XP on your trips to rank up.".localized
            )
        case .achievement where source.isSecret && !isGranted(item):
            // Not the title of a secret achievement before it is earned: that gives the secret away.
            return ProgressionItemLockText(
                label: "Achievement".localized,
                instruction: "Earn a secret achievement".localized,
                message: "Keep playing to discover it.".localized
            )
        case .achievement:
            return ProgressionItemLockText(
                label: source.titleKey.localized,
                instruction: "Earn the achievement %@".localized(source.titleKey.localized),
                message: source.detailKey?.localized ?? ""
            )
        }
    }
}

/// The words for an item earned through progression, already in the app's language.
struct ProgressionItemLockText: Equatable, Sendable {
    /// Short, for a tag: "Rank 5", or the achievement's title.
    let label: String
    /// What to do: "Reach Rank 5: Day Tripper".
    let instruction: String
    /// One more line of help.
    let message: String

    /// The catalog names the item nowhere the player can reach.
    static var unavailable: ProgressionItemLockText {
        ProgressionItemLockText(
            label: "Not available yet".localized,
            instruction: "Not available yet".localized,
            message: "There is no way to earn this yet.".localized
        )
    }
}
