//
//  AchievementProgressResolver.swift
//  LicensePlateApp
//
//  Pure catalog-driven achievement progress (read path; no persistence). One case per evaluator of
//  `functions/src/achievementProgressCore.ts`, with the same rule: the server works every unlock out
//  again and refuses what it cannot confirm. `AchievementEvaluatorParityFixtures.json` holds the
//  cases both sides must agree on.
//

import Foundation

struct AchievementProgressInputs: Equatable, Sendable {
    /// Totals and `achievementFacts`, the phone's own merged in.
    var progression: UserProgressionEffectiveTotals?
    var lifetimeStats: UserLifetimeStats?
    var isFamilyMember: Bool
    var isRoyale: Bool
    var isFounder: Bool
    var isGold = false
    var isAvatarCustomized = false
    var scopes: PlayerScopeFacts = .empty
}

extension AchievementProgressInputs {
    /// The inputs of a signed-in or local player. `progression` and `ledgerEvents` decide whether the
    /// phone's own play is in them (the live state) or not (what the server alone shows).
    @MainActor
    init(
        user: AppUser,
        entitlement: EntitlementState,
        progression: UserProgressionEffectiveTotals?,
        lifetimeStats: UserLifetimeStats?,
        ledgerEvents: [XpLedgerEvent],
        serverScopeKeys: Set<String>,
        avatarCustomization: AvatarCustomizationStore = .shared
    ) {
        let userId = user.firebaseUID ?? user.id
        self.init(
            progression: progression,
            lifetimeStats: lifetimeStats,
            isFamilyMember: user.activeFamilyId != nil || user.wasEverInFamily,
            isRoyale: entitlement.effectiveTier >= .royale,
            isFounder: entitlement.hasTag("founder"),
            isGold: entitlement.effectiveTier >= .gold,
            isAvatarCustomized: avatarCustomization.isCustomized(userId: userId),
            scopes: PlayerScopeFacts(userId: userId, ledgerEvents: ledgerEvents, serverScopeKeys: serverScopeKeys)
        )
    }
}

enum AchievementProgressResolver {

    static func statuses(
        for achievements: [ProgressionCatalogAchievement],
        inputs: AchievementProgressInputs
    ) -> [String: AchievementStatus] {
        Dictionary(uniqueKeysWithValues: achievements.map { entry in
            let progress = max(0, progress(of: entry, inputs: inputs))
            return (entry.id, AchievementStatus(
                isUnlocked: progress >= entry.goal,
                progress: progress,
                unlockedDate: nil
            ))
        })
    }

    /// The number compared with the entry's goal.
    private static func progress(
        of entry: ProgressionCatalogAchievement,
        inputs: AchievementProgressInputs
    ) -> Int {
        let scopes = inputs.scopes
        let facts = inputs.progression?.achievementFacts ?? .empty
        switch entry.evaluator {
        case .everCompetitiveFirstPlace: return inputs.progression?.everCompetitiveFirstPlace == true ? 1 : 0
        case .competitiveWins: return inputs.progression?.competitiveFirstPlaceFinishes ?? 0
        case .totalDiscoveries: return inputs.lifetimeStats?.totalDiscoveries ?? 0
        case .completedTrips: return inputs.lifetimeStats?.totalCompletedTrips ?? 0

        case .familyMember: return inputs.isFamilyMember ? 1 : 0
        case .royaleMember: return inputs.isRoyale ? 1 : 0
        case .goldMember: return inputs.isGold ? 1 : 0
        case .founder: return inputs.isFounder ? 1 : 0
        case .avatarCustomized: return inputs.isAvatarCustomized ? 1 : 0

        case .regionSetCount: return scopes.foundCount(of: entry.regionIds)
        case .completedGames: return scopes.endedGameIds.count
        case .fullClears: return scopes.fullClearGameIds.count
        case .tripWins: return scopes.wonTripIds.count
        case .recapShares: return scopes.sharedRecapTripIds.count
        case .firstFinderCount: return scopes.firstFinderKeys.count
        case .podiumFinishes: return scopes.podiumKeys.count
        case .tripRegionHaul: return scopes.bestTripRegionCount
        case .tripCountryCount: return scopes.bestTripCountryCount
        case .tripRegionGroups: return scopes.hasTrip(withRegionOfEvery: entry.regionGroups ?? []) ? 1 : 0
        case .returnStreakBest: return scopes.bestReturnStreak
        case .daysPlayed: return scopes.daysPlayed
        case .seasonsPlayed: return scopes.seasonsPlayed

        case .voiceFinds: return facts.voiceFinds
        case .findHours:
            guard let hours = entry.hours else { return facts.hoursSeen.count }
            return facts.hoursSeen.intersection(hours).count
        case .nightDays: return facts.nightDays.count
        case .photoFinishes: return facts.photoFinishes
        case .comebacks: return facts.comebacks
        case .fullCarGames: return facts.fullCarGames
        case .collabGames: return facts.collabGames
        case .winStreak: return facts.bestWinStreak
        case .flawless: return facts.flawlessTrips
        case .quickFive: return facts.quickFiveGames
        case .gameDayHaul: return facts.bestGameDayHaul
        case .longDays: return facts.longDayGames
        case .familyTrips: return facts.familyTrips
        case .gamesWonInTrip: return facts.gamesWonInTripBest
        case .tripsAllCleared: return facts.tripsAllCleared
        }
    }
}
