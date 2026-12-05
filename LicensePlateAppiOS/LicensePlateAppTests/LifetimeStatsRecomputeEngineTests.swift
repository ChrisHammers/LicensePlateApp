//
//  LifetimeStatsRecomputeEngineTests.swift
//  LicensePlateAppTests
//
//  Deterministic lifetime stats: social classification, leaver exclusion, engine parity.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct LifetimeStatsSocialClassificationTests {

    @Test func emptyFamilySet_isNeverFamilyOnly() {
        let roster = [
            TripParticipant(userId: "u1", role: .owner, joinedAt: .now),
            TripParticipant(userId: "u2", role: .member, joinedAt: .now)
        ]
        #expect(!LifetimeStatsSocialClassification.isFamilyOnlyTrip(activeParticipants: roster, familyMemberUserIds: []))
    }

    @Test func soloParticipant_inFamily_isNotFamilyOnly() {
        let roster = [TripParticipant(userId: "u1", role: .owner, joinedAt: .now)]
        let family: Set<String> = ["u1", "u2"]
        #expect(!LifetimeStatsSocialClassification.isFamilyOnlyTrip(activeParticipants: roster, familyMemberUserIds: family))
        #expect(
            LifetimeStatsSocialClassification.classifySocialTrip(
                activeParticipants: roster,
                subjectUserId: "u1",
                familyMemberUserIds: family,
                friendUserIds: []
            ) == .neither
        )
        #expect(!LifetimeStatsSocialClassification.isEntireFamilyTrip(activeParticipants: roster, familyMemberUserIds: family))
    }

    @Test func multiplayer_allInFamily_isFamilyOnly() {
        let roster = [
            TripParticipant(userId: "u1", role: .owner, joinedAt: .now),
            TripParticipant(userId: "u2", role: .member, joinedAt: .now)
        ]
        let family: Set<String> = ["u1", "u2"]
        #expect(LifetimeStatsSocialClassification.isFamilyOnlyTrip(activeParticipants: roster, familyMemberUserIds: family))
        #expect(
            LifetimeStatsSocialClassification.classifySocialTrip(
                activeParticipants: roster,
                subjectUserId: "u1",
                familyMemberUserIds: family,
                friendUserIds: ["u2"]
            ) == .familyOnly
        )
    }

    @Test func multiplayer_strangerOnRoster_notFamilyOnly() {
        let roster = [
            TripParticipant(userId: "u1", role: .owner, joinedAt: .now),
            TripParticipant(userId: "outsider", role: .member, joinedAt: .now)
        ]
        let family: Set<String> = ["u1", "u2"]
        #expect(!LifetimeStatsSocialClassification.isFamilyOnlyTrip(activeParticipants: roster, familyMemberUserIds: family))
    }

    @Test func leaverExcludedFromActiveRoster_soloRemaining_notFamilyOnly() {
        var leaver = TripParticipant(userId: "u2", role: .member, joinedAt: .now)
        leaver.leftAt = Date()
        let roster = [
            TripParticipant(userId: "u1", role: .owner, joinedAt: .now),
            leaver
        ]
        let family: Set<String> = ["u1", "u2"]
        let active = roster.filter { $0.leftAt == nil }
        #expect(!LifetimeStatsSocialClassification.isFamilyOnlyTrip(activeParticipants: active, familyMemberUserIds: family))
    }

    @Test func friendsOnly_whenAllPeersAreFriendsNotFamily() {
        let roster = [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "pal", role: .member, joinedAt: .now)
        ]
        #expect(
            LifetimeStatsSocialClassification.classifySocialTrip(
                activeParticipants: roster,
                subjectUserId: "me",
                familyMemberUserIds: ["me", "sis"],
                friendUserIds: ["pal"]
            ) == .friendsOnly
        )
    }

    @Test func mixed_whenFamilyPeerAndFriendNotFamilyPeer() {
        let roster = [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "sis", role: .member, joinedAt: .now),
            TripParticipant(userId: "pal", role: .member, joinedAt: .now)
        ]
        #expect(
            LifetimeStatsSocialClassification.classifySocialTrip(
                activeParticipants: roster,
                subjectUserId: "me",
                familyMemberUserIds: ["me", "sis"],
                friendUserIds: ["pal", "sis"]
            ) == .mixed
        )
    }

    @Test func dualOnlyRoster_isFamilyOnly_notMixed() {
        let roster = [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "sis", role: .member, joinedAt: .now)
        ]
        #expect(
            LifetimeStatsSocialClassification.classifySocialTrip(
                activeParticipants: roster,
                subjectUserId: "me",
                familyMemberUserIds: ["me", "sis"],
                friendUserIds: ["sis"]
            ) == .familyOnly
        )
    }

    @Test func entireFamily_whenAllFamilyOnRoster() {
        let roster = [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "sis", role: .member, joinedAt: .now)
        ]
        let family: Set<String> = ["me", "sis"]
        #expect(LifetimeStatsSocialClassification.isEntireFamilyTrip(activeParticipants: roster, familyMemberUserIds: family))
    }

    @Test func entireFamily_partialFamily_isFalse() {
        let roster = [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "sis", role: .member, joinedAt: .now)
        ]
        let family: Set<String> = ["me", "sis", "dad"]
        #expect(!LifetimeStatsSocialClassification.isEntireFamilyTrip(activeParticipants: roster, familyMemberUserIds: family))
        #expect(LifetimeStatsSocialClassification.isFamilyOnlyTrip(activeParticipants: roster, familyMemberUserIds: family))
    }

    @Test func entireFamily_withOutsider_stillEntire() {
        let roster = [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "sis", role: .member, joinedAt: .now),
            TripParticipant(userId: "stranger", role: .member, joinedAt: .now)
        ]
        let family: Set<String> = ["me", "sis"]
        #expect(LifetimeStatsSocialClassification.isEntireFamilyTrip(activeParticipants: roster, familyMemberUserIds: family))
        #expect(!LifetimeStatsSocialClassification.isFamilyOnlyTrip(activeParticipants: roster, familyMemberUserIds: family))
    }

    @Test func relationshipLabel_dualIsFriendAndFamily() {
        #expect(SocialRelationshipLabel.localizedLabel(isFamily: true, isFriend: true) == "Friend & Family".localized)
        #expect(SocialRelationshipLabel.localizedLabel(isFamily: true, isFriend: false) == "Family".localized)
        #expect(SocialRelationshipLabel.localizedLabel(isFamily: false, isFriend: true) == "Friend".localized)
    }
}

struct LifetimeStatsRecomputeEnginePureTests {

    private func baseSessionSnapshot(
        id: UUID = UUID(),
        subject: String,
        participants: [TripParticipant],
        status: TripSessionState = .ended
    ) -> LifetimeStatsSessionSnapshot {
        LifetimeStatsSessionSnapshot(
            id: id,
            name: "Trip",
            statusRaw: status.rawValue,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdBy: subject,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_000_100),
            endedBy: subject,
            participants: participants,
            riskFlags: nil
        )
    }

    @Test func skipsTripWhenSubjectHasLeftAt() throws {
        var left = TripParticipant(userId: "me", role: .member, joinedAt: .now)
        left.leftAt = Date()
        let session = baseSessionSnapshot(subject: "me", participants: [
            TripParticipant(userId: "owner", role: .owner, joinedAt: .now),
            left
        ])
        let trip = LifetimeStatsTripInput(session: session, games: [], discoveries: [])
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: "me",
            familyMemberUserIds: ["me", "owner"],
            friendUserIds: [],
            trips: [trip]
        )
        let out = try LifetimeStatsRecomputeEngine.compute(input)
        #expect(out.totalCompletedTrips == 0)
        #expect(out.familyOnlyTripsCount == 0)
    }

    @Test func countsEndedTripForSubject() throws {
        let session = baseSessionSnapshot(subject: "me", participants: [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now)
        ])
        let trip = LifetimeStatsTripInput(session: session, games: [], discoveries: [])
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: "me",
            familyMemberUserIds: [],
            friendUserIds: [],
            trips: [trip]
        )
        let out = try LifetimeStatsRecomputeEngine.compute(input)
        #expect(out.totalCompletedTrips == 1)
        #expect(out.totalGamesPlayed == 0)
        #expect(out.familyOnlyTripsCount == 0)
        #expect(out.entireFamilyTripsCount == 0)
    }

    @Test func familyOnlyTripCount_whenRosterSubsetOfFamily() throws {
        let session = baseSessionSnapshot(subject: "me", participants: [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "sis", role: .member, joinedAt: .now)
        ])
        let trip = LifetimeStatsTripInput(session: session, games: [], discoveries: [])
        let family: Set<String> = ["me", "sis", "dad"]
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: "me",
            familyMemberUserIds: family,
            friendUserIds: [],
            trips: [trip]
        )
        let out = try LifetimeStatsRecomputeEngine.compute(input)
        #expect(out.totalCompletedTrips == 1)
        #expect(out.familyOnlyTripsCount == 1)
        #expect(out.entireFamilyTripsCount == 0)
    }

    @Test func entireAndFamilyOnly_whenExactFamilyRoster() throws {
        let session = baseSessionSnapshot(subject: "me", participants: [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "sis", role: .member, joinedAt: .now)
        ])
        let trip = LifetimeStatsTripInput(session: session, games: [], discoveries: [])
        let family: Set<String> = ["me", "sis"]
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: "me",
            familyMemberUserIds: family,
            friendUserIds: [],
            trips: [trip]
        )
        let out = try LifetimeStatsRecomputeEngine.compute(input)
        #expect(out.familyOnlyTripsCount == 1)
        #expect(out.entireFamilyTripsCount == 1)
    }

    @Test func friendsOnlyTripCount() throws {
        let session = baseSessionSnapshot(subject: "me", participants: [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "pal", role: .member, joinedAt: .now)
        ])
        let trip = LifetimeStatsTripInput(session: session, games: [], discoveries: [])
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: "me",
            familyMemberUserIds: ["me"],
            friendUserIds: ["pal"],
            trips: [trip]
        )
        let out = try LifetimeStatsRecomputeEngine.compute(input)
        #expect(out.friendsOnlyTripsCount == 1)
        #expect(out.familyOnlyTripsCount == 0)
    }

    @Test func computeIsDeterministicAsideFromTimestamp() throws {
        let session = baseSessionSnapshot(subject: "me", participants: [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now)
        ])
        let trip = LifetimeStatsTripInput(session: session, games: [], discoveries: [])
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: "me",
            familyMemberUserIds: [],
            friendUserIds: [],
            trips: [trip]
        )
        let a = try LifetimeStatsRecomputeEngine.compute(input)
        let b = try LifetimeStatsRecomputeEngine.compute(input)
        #expect(a.totalCompletedTrips == b.totalCompletedTrips)
        #expect(a.totalGamesPlayed == b.totalGamesPlayed)
        #expect(a.totalDiscoveries == b.totalDiscoveries)
        #expect(a.totalWeightedScore == b.totalWeightedScore)
        #expect(a.familyOnlyTripsCount == b.familyOnlyTripsCount)
        #expect(a.friendsOnlyTripsCount == b.friendsOnlyTripsCount)
        #expect(a.mixedFriendsFamilyTripsCount == b.mixedFriendsFamilyTripsCount)
        #expect(a.entireFamilyTripsCount == b.entireFamilyTripsCount)
    }
}

/// PLATES FOUND (`totalDiscoveries`), owner 2026-12-04: "Unfinds should not be included, logged twice
/// should not be included (but the second one should if it wasn't also unfound. Late finds SHOULD count
/// ... finding the same plate twice in a trip is FINE, as long as it's different games. Finding in the
/// same game is what should not count twice." Server parity: `publicLifetimeStatsCore.test.ts`.
@MainActor
struct LifetimeStatsPlatesFoundTests {

    private let sid = UUID()
    private let game1 = UUID()
    private let game2 = UUID()

    private func found(_ id: String, at seconds: TimeInterval, game: UUID, region: String, by uid: String = "me") -> TripActivityEvent {
        TripActivityEvent(id: id, sessionId: sid, kind: .regionFound, timestamp: Date(timeIntervalSince1970: seconds), actorId: uid, payload: [
            TripActivityEventPayloadKey.gameInstanceId: game.uuidString,
            TripActivityEventPayloadKey.regionId: region,
            TripActivityEventPayloadKey.participantId: uid,
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue,
        ])
    }

    private func undo(_ id: String, at seconds: TimeInterval, game: UUID, region: String, removing removedId: String) -> TripActivityEvent {
        TripActivityEvent(id: id, sessionId: sid, kind: .regionRemoved, timestamp: Date(timeIntervalSince1970: seconds), actorId: "me", payload: [
            TripActivityEventPayloadKey.gameInstanceId: game.uuidString,
            TripActivityEventPayloadKey.regionId: region,
            TripActivityEventPayloadKey.participantId: "me",
            TripActivityEventPayloadKey.removedDiscoveryEventId: removedId,
        ])
    }

    /// The real path: events → replay → engine, as `LifetimeStatsCoordinator` feeds it.
    private func plates(_ events: [TripActivityEvent]) throws -> Int {
        try plates(discoveries: TripActivityEventDiscoveryReplay.replay(events: events, gameInstanceFilter: nil).discoveries)
    }

    private func plates(discoveries: [GameDiscovery], trips: Int = 1) throws -> Int {
        let participants = [
            TripParticipant(userId: "me", role: .owner, joinedAt: .now),
            TripParticipant(userId: "pal", role: .member, joinedAt: .now),
        ]
        let trip = { LifetimeStatsTripInput(
            session: LifetimeStatsSessionSnapshot(
                id: UUID(), name: "Trip", statusRaw: TripSessionState.ended.rawValue,
                createdAt: Date(timeIntervalSince1970: 1_700_000_000), createdBy: "me",
                startedAt: Date(timeIntervalSince1970: 1_700_000_000), endedAt: Date(timeIntervalSince1970: 1_700_000_100),
                endedBy: "me", participants: participants, riskFlags: nil
            ),
            games: [],
            discoveries: discoveries
        ) }
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: "me", familyMemberUserIds: [], friendUserIds: [], trips: (0..<trips).map { _ in trip() }
        )
        return try LifetimeStatsRecomputeEngine.compute(input).totalDiscoveries
    }

    @Test func samePlateLoggedTwiceInOneGame_countsOnce() throws {
        #expect(try plates([found("a", at: 10, game: game1, region: "us-tx"), found("b", at: 15, game: game1, region: "us-tx")]) == 1)
    }

    @Test func samePlateInTwoGamesOfOneTrip_countsTwice() throws {
        #expect(try plates([found("a", at: 10, game: game1, region: "us-tx"), found("b", at: 20, game: game2, region: "us-tx")]) == 2)
    }

    @Test func undoneFind_isNotCounted_andFoundAgainCountsOnce() throws {
        #expect(try plates([found("a", at: 10, game: game1, region: "us-tx"), undo("r", at: 11, game: game1, region: "us-tx", removing: "a")]) == 0)
        #expect(try plates([
            found("a", at: 10, game: game1, region: "us-tx"),
            undo("r", at: 11, game: game1, region: "us-tx", removing: "a"),
            found("b", at: 12, game: game1, region: "us-tx"),
        ]) == 1)
    }

    @Test func loggedTwiceAndOneCopyUndone_stillCountsOnce() throws {
        #expect(try plates([
            found("a", at: 10, game: game1, region: "us-tx"),
            found("b", at: 11, game: game1, region: "us-tx"),
            undo("r", at: 12, game: game1, region: "us-tx", removing: "b"),
        ]) == 1)
    }

    /// Before 2026-12-04 the device read the ranked rows, which leave late finds out (they only may
    /// not move a competitive result), while the server counted them.
    @Test func lateFinds_count() throws {
        let finds = [
            GameDiscovery(gameInstanceId: game1, participantId: "me", targetId: "us-tx", inputMethod: .list),
            GameDiscovery(gameInstanceId: game1, participantId: "me", targetId: "us-ca", inputMethod: .list, isLateReplay: true),
        ]
        #expect(try plates(discoveries: finds) == 2)
    }

    @Test func onlyTheSubjectsOwnFindsCount() throws {
        #expect(try plates([
            found("a", at: 10, game: game1, region: "us-tx"),
            found("b", at: 11, game: game1, region: "us-tx", by: "pal"),
            found("c", at: 12, game: game1, region: "us-ca", by: "pal"),
        ]) == 1)
    }

    @Test func tripsAddUp() throws {
        let finds = [GameDiscovery(gameInstanceId: game1, participantId: "me", targetId: "us-tx", inputMethod: .list)]
        #expect(try plates(discoveries: finds, trips: 3) == 3)
    }
}

/// SCORE (`totalWeightedScore`), owner 2026-12-05: "Late finds should count like the server does."
/// Same cases and numbers as the server's `publicLifetimeStatsCore.test.ts` ("SCORE counts late finds").
@MainActor
struct LifetimeStatsScoreLateFindsTests {

    private let game = UUID()

    private func find(_ region: String, by uid: String = "me", at seconds: TimeInterval, late: Bool = false) -> GameDiscovery {
        GameDiscovery(
            id: "\(uid)-\(region)-\(Int(seconds))", gameInstanceId: game, participantId: uid, targetId: region,
            discoveredAt: Date(timeIntervalSince1970: seconds), inputMethod: .list, isLateReplay: late
        )
    }

    private func score(_ discoveries: [GameDiscovery], mode: GameMode, subject: String = "me") throws -> Double {
        let sessionId = UUID()
        let gameSnapshot = LifetimeStatsGameSnapshot(
            id: game, definitionId: "license_plate", sessionId: sessionId, startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_000_100), ruleSet: GameRuleSet(gameDefinitionId: "license_plate"),
            commonConfig: CommonGameConfig(lifecycleState: .ended, gameMode: mode), gameSpecificPayloadType: nil,
            gameSpecificPayloadVersion: nil, gameSpecificPayloadData: nil, teams: [], fairnessUiLastAckAt: nil
        )
        let session = LifetimeStatsSessionSnapshot(
            id: sessionId, name: "Trip", statusRaw: TripSessionState.ended.rawValue,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000), createdBy: "me",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000), endedAt: Date(timeIntervalSince1970: 1_700_000_100), endedBy: "me",
            participants: [
                TripParticipant(userId: "me", role: .owner, joinedAt: .now),
                TripParticipant(userId: "pal", role: .member, joinedAt: .now),
            ],
            riskFlags: nil
        )
        let input = LifetimeStatsRecomputeInput(
            subjectUserId: subject, familyMemberUserIds: [], friendUserIds: [],
            trips: [LifetimeStatsTripInput(session: session, games: [gameSnapshot], discoveries: discoveries)]
        )
        return try LifetimeStatsRecomputeEngine.compute(input).totalWeightedScore
    }

    @Test func lateFindOnANewPlate_addsAPoint_inBothModes() throws {
        for mode in [GameMode.collaborative, .competitive] {
            #expect(try score([find("us-tx", at: 10), find("us-ca", at: 20, late: true)], mode: mode) == 2)
        }
    }

    @Test func lateCopyOfAPlateAlreadyFoundInThatGame_addsNothing() throws {
        #expect(try score([find("us-ut", at: 10), find("us-ut", at: 5, late: true)], mode: .collaborative) == 1)
    }

    /// Collaborative: a partner's late find of a plate already found splits that plate's point, as on the server.
    @Test func collaborativeLateFindOfAPartnersPlate_splitsThePoint() throws {
        let finds = [find("us-tx", by: "pal", at: 10), find("us-tx", by: "me", at: 20, late: true)]
        #expect(try score(finds, mode: .collaborative, subject: "me") == 0.5)
        #expect(try score(finds, mode: .collaborative, subject: "pal") == 0.5)
    }

    @Test func aPlateLoggedTwiceInOneGame_isOnePoint() throws {
        #expect(try score([find("us-tx", at: 10), find("us-tx", at: 15)], mode: .competitive) == 1)
    }
}
