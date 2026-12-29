//
//  ProgressionCatalogProjection.swift
//  LicensePlateApp
//
//  Maps bundled catalog entries into UI-facing achievement/rank models.
//

import Foundation

enum ProgressionCatalogProjection {

    /// Every active achievement, secret ones included (evaluation, celebration).
    static func achievements(from catalog: ProgressionCatalog) -> [Achievement] {
        catalog.activeAchievements.map { achievement(from: $0) }
    }

    /// For the list UI: a secret achievement appears only once it is earned.
    static func listedAchievements(from catalog: ProgressionCatalog, earnedIds: Set<String>) -> [Achievement] {
        catalog.listedAchievements(earnedIds: earnedIds).map { achievement(from: $0) }
    }

    static func achievement(from entry: ProgressionCatalogAchievement) -> Achievement {
        Achievement(
            id: entry.id,
            title: entry.titleKey.localized,
            detail: entry.detailKey.localized,
            icon: entry.icon,
            rarity: licenseRarity(from: entry.rarity),
            category: achievementCategory(from: entry.category),
            goal: entry.goal,
            xpReward: entry.xpReward,
            item: entry.item,
            isMembership: isMembership(entry.evaluator)
        )
    }

    static func rankLadder(from catalog: ProgressionCatalog) -> RankLadder {
        let ranks = catalog.rankLadder.ranks
            .sorted { $0.level < $1.level }
            .map { rank(from: $0) }
        return RankLadder(ranks: ranks)
    }

    static func rank(from entry: ProgressionCatalogRank) -> Rank {
        Rank(
            level: entry.level,
            title: entry.titleKey.localized,
            xpRequired: entry.xpRequired,
            unlocks: entry.unlocks.map { rankUnlock(from: $0) }
        )
    }

    private static func rankUnlock(from entry: ProgressionCatalogRankUnlock) -> RankUnlock {
        RankUnlock(
            title: entry.titleKey.localized,
            icon: entry.icon,
            kind: rankUnlockKind(from: entry.kind),
            item: entry.item
        )
    }

    private static func isMembership(_ evaluator: ProgressionCatalogAchievementEvaluator) -> Bool {
        switch evaluator {
        case .royaleMember, .goldMember, .founder: return true
        default: return false
        }
    }

    private static func licenseRarity(from rarity: ProgressionCatalogAchievementRarity) -> LicenseRarity {
        switch rarity {
        case .common: return .common
        case .rare: return .rare
        case .epic: return .epic
        case .legendary: return .legendary
        case .mythic: return .mythic
        }
    }

    private static func achievementCategory(from category: ProgressionCatalogAchievementCategory) -> AchievementCategory {
        switch category {
        case .exploration: return .exploration
        case .collection: return .collection
        case .competition: return .competition
        case .milestones: return .milestones
        case .social: return .social
        }
    }

    private static func rankUnlockKind(from kind: ProgressionCatalogRankUnlockKind) -> RankUnlock.Kind {
        switch kind {
        case .cosmetic: return .cosmetic
        case .feature: return .feature
        case .badge: return .badge
        case .title: return .title
        }
    }
}

extension ProgressionCatalogAchievementCategory {
    var localizationKey: String { "achievement.category.\(rawValue)" }
    var localizedTitle: String { localizationKey.localized }
}
