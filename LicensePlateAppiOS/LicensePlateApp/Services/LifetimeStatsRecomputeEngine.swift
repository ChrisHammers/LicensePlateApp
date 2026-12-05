//
//  LifetimeStatsRecomputeEngine.swift
//  LicensePlateApp
//
//  Pure, Sendable aggregation — runs off the MainActor. See `LifetimeStatsSpec`.
//

import Foundation

enum LifetimeStatsRecomputeEngine {

    static func compute(_ input: LifetimeStatsRecomputeInput) throws -> UserLifetimeStats {
        var totalCompletedTrips = 0
        var totalGamesPlayed = 0
        var totalDiscoveries = 0
        var totalWeightedScore: Double = 0
        var familyOnlyTripsCount = 0
        var friendsOnlyTripsCount = 0
        var mixedFriendsFamilyTripsCount = 0
        var entireFamilyTripsCount = 0
        let now = Date()

        for trip in input.trips {
            let session = trip.session.toTripSession()
            guard session.status == .ended else { continue }

            guard let selfRow = session.participants.first(where: { $0.userId == input.subjectUserId }) else {
                continue
            }
            if selfRow.leftAt != nil {
                continue
            }

            let games = trip.games.map { $0.toGameInstance() }
            let summary = TripSummaryBuilder.build(session: session, games: games, discoveries: trip.discoveries)

            totalCompletedTrips += 1
            totalGamesPlayed += summary.gameCount

            // PLATES FOUND and SCORE count every standing find, late ones included, as the server does.
            // Not `summary.rankedParticipants`: those rows leave late finds out because they set the
            // competitive RESULT, which stays frozen at trip end (FR-28h).
            totalDiscoveries += platesFound(subjectUserId: input.subjectUserId, discoveries: trip.discoveries)
            totalWeightedScore += score(subjectUserId: input.subjectUserId, games: games, discoveries: trip.discoveries)

            let activeRoster = session.participants.filter { $0.leftAt == nil }
            let bucket = LifetimeStatsSocialClassification.classifySocialTrip(
                activeParticipants: activeRoster,
                subjectUserId: input.subjectUserId,
                familyMemberUserIds: input.familyMemberUserIds,
                friendUserIds: input.friendUserIds
            )
            switch bucket {
            case .familyOnly:
                familyOnlyTripsCount += 1
            case .friendsOnly:
                friendsOnlyTripsCount += 1
            case .mixed:
                mixedFriendsFamilyTripsCount += 1
            case .neither:
                break
            }

            if LifetimeStatsSocialClassification.isEntireFamilyTrip(
                activeParticipants: activeRoster,
                familyMemberUserIds: input.familyMemberUserIds
            ) {
                entireFamilyTripsCount += 1
            }
        }

        return UserLifetimeStats(
            totalCompletedTrips: totalCompletedTrips,
            totalGamesPlayed: totalGamesPlayed,
            totalDiscoveries: totalDiscoveries,
            totalWeightedScore: totalWeightedScore,
            familyOnlyTripsCount: familyOnlyTripsCount,
            friendsOnlyTripsCount: friendsOnlyTripsCount,
            mixedFriendsFamilyTripsCount: mixedFriendsFamilyTripsCount,
            entireFamilyTripsCount: entireFamilyTripsCount,
            lastComputedAt: now
        )
    }

    /// PLATES FOUND (`totalDiscoveries`), owner 2026-12-04: in each game, the different plates the
    /// player still has found at the end, added up over the games. `discoveries` is the trip's
    /// replay (`TripActivityEventDiscoveryReplay`), so an undone find is already gone. The same plate
    /// logged twice in one game (a "personal duplicate": the same account on two devices) counts
    /// once; the same plate in two games counts twice; late finds count.
    /// Server parity: `platesFoundByParticipant` in `functions/src/publicLifetimeStatsCore.ts`.
    static func platesFound(subjectUserId: String, discoveries: [GameDiscovery]) -> Int {
        var platesInGames = Set<String>()
        for discovery in discoveries where discovery.participantId == subjectUserId {
            platesInGames.insert("\(discovery.gameInstanceId.uuidString)|\(discovery.targetId)")
        }
        return platesInGames.count
    }

    /// SCORE (`totalWeightedScore`), owner 2026-12-05: "Late finds should count like the server does."
    /// Per game, one point per plate: competitive to the first finder, collaborative split equally among
    /// everyone who found it. Credits come from every standing find, late ones included; an undone find
    /// is already gone, and a plate logged twice in one game still makes one point.
    /// Server parity: `previewTripEndedAggregates` in `functions/src/publicLifetimeStatsCore.ts`.
    static func score(subjectUserId: String, games: [GameInstance], discoveries: [GameDiscovery]) -> Double {
        let credits = TripSummaryBuilder.creditsForTripSummary(games: games, discoveries: discoveries)
        return ParticipantContributionBuilder.contributionSummary(discoveries: discoveries, credits: credits)
            .first { $0.participantId == subjectUserId }?.weightedScore ?? 0
    }
}

private extension LifetimeStatsSessionSnapshot {
    func toTripSession() -> TripSession {
        let status = TripSessionState(rawValue: statusRaw) ?? .ended
        return TripSession(
            id: id,
            name: name,
            status: status,
            createdAt: createdAt,
            createdBy: createdBy,
            startedAt: startedAt,
            endedAt: endedAt,
            endedBy: endedBy,
            participants: participants,
            riskFlags: riskFlags
        )
    }
}

private extension LifetimeStatsGameSnapshot {
    func toGameInstance() -> GameInstance {
        GameInstance(
            id: id,
            definitionId: definitionId,
            sessionId: sessionId,
            startedAt: startedAt,
            endedAt: endedAt,
            ruleSet: ruleSet,
            commonConfig: commonConfig,
            gameSpecificPayloadType: gameSpecificPayloadType,
            gameSpecificPayloadVersion: gameSpecificPayloadVersion,
            gameSpecificPayloadData: gameSpecificPayloadData,
            teams: teams,
            fairnessUiLastAckAt: fairnessUiLastAckAt
        )
    }
}
