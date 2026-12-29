//
//  ProgressionCatalog.swift
//  LicensePlateApp
//
//  Bundled achievement + rank ladder catalog (Phase 1).
//  Authoritative gameplay XP remains in ProgressionRewardsConfig.
//

import Foundation

// MARK: - Root catalog

struct ProgressionCatalog: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var achievements: [ProgressionCatalogAchievement]
    var rankLadder: ProgressionCatalogRankLadder
    var presentation: ProgressionCatalogPresentation
    var xpToast: ProgressionCatalogXpToast

    static let supportedSchemaVersions: Set<Int> = [1]

    var sortedXpToastGroups: [ProgressionCatalogXpToastGroup] {
        xpToast.groups.sorted {
            if $0.displayOrder != $1.displayOrder { return $0.displayOrder < $1.displayOrder }
            return $0.id < $1.id
        }
    }

    func xpToastGroup(id: String) -> ProgressionCatalogXpToastGroup? {
        xpToast.groups.first { $0.id == id }
    }

    /// Achievements that are switched on: evaluated, unlockable and synced (secret ones included).
    var activeAchievements: [ProgressionCatalogAchievement] {
        achievements.filter { !$0.hidden }
    }

    /// Achievements the list UI shows: the active ones, with a secret one only once it is earned.
    func listedAchievements(earnedIds: Set<String>) -> [ProgressionCatalogAchievement] {
        activeAchievements.filter { !$0.isSecret || earnedIds.contains($0.id) }
    }
}

// MARK: - Item references

enum ProgressionCatalogItemKind: String, Codable, CaseIterable, Sendable {
    case avatar
    case licenseStyle = "license_style"
    case badge
    case background
    case ring
    case avatarVariant = "avatar_variant"
}

/// The item a rank or an achievement gives. `ProgressionItemRegistry` knows which ids exist.
struct ProgressionCatalogItemRef: Codable, Hashable, Sendable {
    var kind: ProgressionCatalogItemKind
    var id: String
}

// MARK: - Achievements

enum ProgressionCatalogAchievementCategory: String, Codable, CaseIterable, Sendable {
    case exploration
    case collection
    case competition
    case milestones
    case social
}

enum ProgressionCatalogAchievementRarity: String, Codable, CaseIterable, Sendable {
    case common
    case rare
    case epic
    case legendary
    case mythic
}

enum ProgressionCatalogAchievementEvaluator: String, Codable, CaseIterable, Sendable {
    case everCompetitiveFirstPlace = "ever_competitive_first_place"
    case totalDiscoveries = "total_discoveries"
    case winStreak = "win_streak"
    case completedTrips = "completed_trips"
    case familyMember = "family_member"
    case competitiveWins = "competitive_wins"
    case royaleMember = "royale_member"
    case flawless = "flawless"
    case founder = "founder"
    case goldMember = "gold_member"
    case avatarCustomized = "avatar_customized"

    // From the player's scope keys (`PlayerScopeFacts`).
    case regionSetCount = "region_set_count"
    case completedGames = "completed_games"
    case fullClears = "full_clears"
    case tripWins = "trip_wins"
    case firstFinderCount = "first_finder_count"
    case tripRegionHaul = "trip_region_haul"
    case tripCountryCount = "trip_country_count"
    case tripRegionGroups = "trip_region_groups"
    case returnStreakBest = "return_streak_best"
    case daysPlayed = "days_played"
    case seasonsPlayed = "seasons_played"
    case podiumFinishes = "podium_finishes"
    case recapShares = "recap_shares"

    // From `AchievementFacts`.
    case voiceFinds = "voice_finds"
    case findHours = "find_hours"
    case nightDays = "night_days"
    case photoFinishes = "photo_finishes"
    case comebacks = "comebacks"
    case fullCarGames = "full_car_games"
    case collabGames = "collab_games"
    case quickFive = "quick_five"
    case gameDayHaul = "game_day_haul"
    case longDays = "long_days"
    case familyTrips = "family_trips"
    case gamesWonInTrip = "games_won_in_trip"
    case tripsAllCleared = "trips_all_cleared"
}

struct ProgressionCatalogAchievement: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var titleKey: String
    var detailKey: String
    var icon: String
    var rarity: ProgressionCatalogAchievementRarity
    var category: ProgressionCatalogAchievementCategory
    var goal: Int
    var xpReward: Int
    /// Switched off: not evaluated on the phone, dropped by the server.
    var hidden: Bool
    var evaluator: ProgressionCatalogAchievementEvaluator
    /// Not listed until earned, but evaluated, unlocked and synced like any other. Nil treats as false.
    var secret: Bool? = nil
    /// `region_set_count`: the `PlateRegion` ids that count; nil counts every region.
    var regionIds: [String]? = nil
    /// `trip_region_groups`: one trip needs a region of EVERY group.
    var regionGroups: [[String]]? = nil
    /// `find_hours`: the phone-local hours (0...23) that count; nil counts all 24.
    var hours: [Int]? = nil
    var item: ProgressionCatalogItemRef? = nil

    var isSecret: Bool { secret ?? false }
}

// MARK: - Rank ladder

enum ProgressionCatalogRankUnlockKind: String, Codable, Sendable {
    case cosmetic
    case feature
    case badge
    case title
}

struct ProgressionCatalogRankUnlock: Codable, Equatable, Sendable, Identifiable {
    var titleKey: String
    var icon: String
    var kind: ProgressionCatalogRankUnlockKind
    var item: ProgressionCatalogItemRef? = nil

    var id: String { "\(kind.rawValue)-\(titleKey)" }
}

struct ProgressionCatalogRank: Codable, Equatable, Sendable, Identifiable {
    var level: Int
    var titleKey: String
    var xpRequired: Int
    var unlocks: [ProgressionCatalogRankUnlock]

    var id: Int { level }
}

struct ProgressionCatalogRankLadder: Codable, Equatable, Sendable {
    var ranks: [ProgressionCatalogRank]
}

// MARK: - Presentation (client-only; Remote Config override in Phase 2)

struct ProgressionCatalogPresentation: Codable, Equatable, Sendable {
    var achievementsEnabled: Bool
    var rankProgressionEnabled: Bool
}

// MARK: - XP toast grouping (Remote Config override supported)

struct ProgressionCatalogXpToast: Codable, Equatable, Sendable {
    var burstDurationSeconds: Int
    var groups: [ProgressionCatalogXpToastGroup]
}

struct ProgressionCatalogXpToastGroup: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var displayOrder: Int
    var titleKeySingle: String
    var titleKeyMulti: String
    var detailKey: String?
    var matchers: ProgressionCatalogXpToastMatchers
    var xpReward: Int?
    /// Minimum streak day count required before `xpReward` is granted. Nil treats as 1.
    var minStreakForXpReward: Int? = nil
}

struct ProgressionCatalogXpToastMatchers: Codable, Equatable, Sendable {
    var ledgerGrantKinds: [String]?
    var ledgerReasonCodes: [String]?
    var grantReasons: [String]?
    var clientEventKinds: [String]?
}

// MARK: - Fallback

extension ProgressionCatalog {

    /// Smallest valid catalog, used only when the bundled JSON is missing, unreadable or invalid.
    /// It keeps the app running; it is not a copy of `ProgressionCatalog.v1.json`.
    /// `return_streak` is kept because its group carries the daily XP amount, not only a text.
    static let bundledDefault = ProgressionCatalog(
        schemaVersion: 1,
        achievements: [],
        rankLadder: ProgressionCatalogRankLadder(ranks: [
            ProgressionCatalogRank(
                level: 1,
                titleKey: "rank.rookie_rider.title",
                xpRequired: 0,
                unlocks: []
            ),
        ]),
        presentation: ProgressionCatalogPresentation(
            achievementsEnabled: true,
            rankProgressionEnabled: true
        ),
        xpToast: ProgressionCatalogXpToast(
            burstDurationSeconds: 4,
            groups: [
                ProgressionCatalogXpToastGroup(
                    id: "return_streak",
                    displayOrder: 30,
                    titleKeySingle: "xp.toast.group.return_streak.single",
                    titleKeyMulti: "xp.toast.group.return_streak.multi",
                    matchers: ProgressionCatalogXpToastMatchers(
                        ledgerGrantKinds: [XpGrantKind.milestoneUnlock.rawValue],
                        ledgerReasonCodes: [XpReasonCode.returnStreakDaily.rawValue],
                        clientEventKinds: ["return_streak"]
                    ),
                    xpReward: 15,
                    minStreakForXpReward: 2
                ),
                ProgressionCatalogXpToastGroup(
                    id: "other",
                    displayOrder: 999,
                    titleKeySingle: "xp.toast.group.other.single",
                    titleKeyMulti: "xp.toast.group.other.multi",
                    matchers: ProgressionCatalogXpToastMatchers()
                ),
            ]
        )
    )
}
