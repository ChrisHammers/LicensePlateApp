//
//  LifetimeFoundRegionsTests.swift
//  LicensePlateAppTests
//
//  The explorers license's STATES & PROVINCES counts DIFFERENT regions, read from the set the +20
//  XP "new plate" bonus is paid from (device ledger rows + server `lifetime_unique_region` keys).
//  PLATES FOUND counts every find. Owner 2026-12-03: the front read 726/101 (every find ever).
//

import Foundation
import Testing
@testable import LicensePlateApp

// MARK: - The rule

@MainActor
struct LifetimeFoundRegionsTests {

    private let me = "me"

    private func lifetimeRow(
        user: String,
        region: String,
        status: XpLedgerStatus = .provisional,
        reason: XpReasonCode = .lifetimeUniqueRegion
    ) -> XpLedgerEvent {
        XpLedgerEvent(
            userId: user,
            sessionId: XpLedgerGlobalScope.sessionId,
            gameInstanceId: XpLedgerGlobalScope.gameInstanceId,
            sourceEventId: UUID().uuidString,
            sourceEventType: TripActivityEventKind.regionFound.rawValue,
            itemId: region,
            grantKind: .provisionalDiscoveryXp,
            status: status,
            xpDelta: 20,
            reasonCode: reason,
            xpUniquenessKey: XpReconciliationService.lifetimeUniqueRegionKey(userId: user, regionId: region)
        )
    }

    private func serverKey(_ user: String, _ region: String) -> String {
        "lifetime_unique_region|v1|\(user)|\(region)"
    }

    private func count(rows: [XpLedgerEvent] = [], keys: Set<String> = []) -> Int {
        LifetimeFoundRegions.regionIds(userId: me, ledgerEvents: rows, appliedProgressionScopeKeys: keys).count
    }

    /// Reinstall or a second device: only the server's keys are there.
    @Test func serverKeysOnly_eachRegionCounts() {
        #expect(count(keys: [serverKey(me, "us-tx"), serverKey(me, "us-ca"), serverKey(me, "ca-on")]) == 3)
    }

    /// Offline, or a child who never reaches the server: only the device's rows are there.
    @Test func deviceRowsOnly_countBeforeTheServerAnswers() {
        #expect(count(rows: [lifetimeRow(user: me, region: "us-tx"), lifetimeRow(user: me, region: "us-ca")]) == 2)
    }

    @Test func sameRegionOnDeviceAndServer_countsOnce() {
        let rows = [lifetimeRow(user: me, region: "us-tx")]
        let keys: Set<String> = [serverKey(me, "us-tx"), serverKey(me, "us-ca")]
        #expect(count(rows: rows, keys: keys) == 2)
    }

    /// The bug: one base-discovery key per trip x game x region. 726 of those for one state must
    /// still read 1 — only `lifetime_unique_region` keys and rows count.
    @Test func perFindKeysAndOtherBonuses_neverCount() {
        var keys: Set<String> = [serverKey(me, "us-tx")]
        for trip in 0..<50 {
            keys.insert("xp_scope|v1|\(me)|trip-\(trip)|game-\(trip)|us-tx|base_region_discovery")
            keys.insert("xp_scope|v1|\(me)|trip-\(trip)|game-\(trip)|us-ny|base_region_discovery")
        }
        keys.insert("first_find_of_day|v1|\(me)|2026-12-03")
        keys.insert("achievement_xp|v1|\(me)|explorer_10")
        let rows = [lifetimeRow(user: me, region: "us-wa", reason: .firstFindOfDay)]
        #expect(count(rows: rows, keys: keys) == 1)
    }

    @Test func otherPlayersRowsAndKeys_doNotCount() {
        let rows = [lifetimeRow(user: me, region: "us-tx"), lifetimeRow(user: "pal", region: "us-ny")]
        let keys: Set<String> = [serverKey("pal", "us-wa"), serverKey("\(me)x", "us-or")]
        #expect(count(rows: rows, keys: keys) == 1)
    }

    @Test func voidedRow_doesNotCount() {
        #expect(count(rows: [lifetimeRow(user: me, region: "us-tx", status: .voided)]) == 0)
    }

    @Test func idsOutsideTheCatalog_neverCount() {
        let rows = [lifetimeRow(user: me, region: ""), lifetimeRow(user: me, region: "xx-unknown")]
        let keys: Set<String> = [serverKey(me, "zz-nowhere"), serverKey(me, "us-tx|extra"), serverKey(me, "us-tx")]
        #expect(count(rows: rows, keys: keys) == 1)
    }

    @Test func emptyUser_isZero() {
        let found = LifetimeFoundRegions.regionIds(
            userId: "",
            ledgerEvents: [lifetimeRow(user: "", region: "us-tx")],
            appliedProgressionScopeKeys: [serverKey("", "us-tx")]
        )
        #expect(found.isEmpty)
    }

    @Test func everyCatalogRegion_isTheCatalogSize() {
        let keys = Set(PlateRegion.all.map { serverKey(me, $0.id) })
        #expect(LifetimeFoundRegions.catalogRegionIds.count == 101)
        #expect(count(keys: keys) == 101)
    }

    /// The parser is the inverse of the mirror the XP ledger already joins on.
    @Test func scopeKeyParser_invertsTheLedgerMirror() throws {
        let row = lifetimeRow(user: me, region: "ca-qc")
        let mirrored = try #require(XpServerScopeKey.mirrored(for: row))
        #expect(XpServerScopeKey.regionId(fromLifetimeUniqueScope: mirrored, userId: me) == "ca-qc")
        #expect(XpServerScopeKey.regionId(fromLifetimeUniqueScope: mirrored, userId: "m") == nil)
        #expect(XpServerScopeKey.regionId(fromLifetimeUniqueScope: "first_find_of_day|v1|me|2026-12-03", userId: me) == nil)
    }
}

// MARK: - Through the real find path

/// Finds go through `XpReconciliationService` (the production observer hop) into a ledger, and the
/// profile's `XpProgressViewModel` reads the count — no server, trips still running.
@MainActor
struct LifetimeFoundRegionsThroughFindsTests {

    private let me = "me"

    @MainActor
    private struct World {
        var events = MockTripActivityEventRepository()
        var games = MockGameInstanceRepository()
        var trips = MockTripSessionRepository()
        var ledger = MockXpLedgerRepository()
        var service: XpReconciliationService

        init() {
            service = XpReconciliationService(
                xpLedger: ledger,
                resolutionRepo: DiscoveryResolutionRepository.shared,
                tripActivityEvents: events,
                gameRepository: games,
                tripSessionRepository: trips,
                rewardsConfig: BundledRewardsConfig()
            )
        }
    }

    /// An ACTIVE trip with one game; returns (sessionId, gameId).
    private func startTrip(in world: World, participants: [String], mode: GameMode = .collaborative) throws -> (UUID, UUID) {
        let sessionId = UUID()
        let gameId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "Trip",
            status: .active,
            createdAt: Date(),
            createdBy: participants.first,
            startedAt: Date(),
            participants: participants.enumerated().map { index, id in
                TripParticipant(userId: id, role: index == 0 ? .owner : .member, joinedAt: Date())
            }
        )
        let game = GameInstance(
            id: gameId,
            definitionId: GameType.licensePlate.rawValue,
            sessionId: sessionId,
            ruleSet: GameRuleSet(gameDefinitionId: "license_plate"),
            commonConfig: CommonGameConfig(lifecycleState: .started, gameMode: mode),
            gameSpecificPayloadType: "license_plate",
            gameSpecificPayloadVersion: "1",
            gameSpecificPayloadData: try JSONEncoder().encode(LicensePlateGameConfig())
        )
        world.trips.seed(session)
        world.games.seed(game)
        return (sessionId, gameId)
    }

    @discardableResult
    private func find(_ region: String, by participant: String, in trip: (UUID, UUID), world: World) throws -> String {
        let id = UUID().uuidString
        let event = TripActivityEvent(
            id: id,
            sessionId: trip.0,
            kind: .regionFound,
            timestamp: Date(),
            actorId: participant,
            payload: [
                TripActivityEventPayloadKey.regionId: region,
                TripActivityEventPayloadKey.gameInstanceId: trip.1.uuidString,
                TripActivityEventPayloadKey.participantId: participant,
                TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
            ]
        )
        try world.events.append(event)
        world.service.handleCommittedActivityEvent(event)
        return id
    }

    private func undo(_ findId: String, region: String, by participant: String, in trip: (UUID, UUID), world: World) throws {
        let event = TripActivityEvent(
            id: UUID().uuidString,
            sessionId: trip.0,
            kind: .regionRemoved,
            timestamp: Date(),
            actorId: participant,
            payload: [
                TripActivityEventPayloadKey.regionId: region,
                TripActivityEventPayloadKey.gameInstanceId: trip.1.uuidString,
                TripActivityEventPayloadKey.removedDiscoveryEventId: findId
            ]
        )
        try world.events.append(event)
        world.service.handleCommittedActivityEvent(event)
    }

    private func profile(_ world: World, serverKeys: Set<String> = []) -> XpProgressViewModel {
        XpProgressViewModel(
            userId: me,
            xpLedger: world.ledger,
            snapshotProvider: { nil },
            verifiedProvider: { (nil, false) },
            appliedScopeKeysProvider: { serverKeys },
            wiresLiveUpdates: false
        )
    }

    @Test func texasOnTwoRunningTrips_isOneState_andCaliforniaMakesTwo() throws {
        let world = World()
        let tripA = try startTrip(in: world, participants: [me])
        let tripB = try startTrip(in: world, participants: [me])
        try find("us-tx", by: me, in: tripA, world: world)
        #expect(profile(world).foundRegionCount == 1)

        try find("us-tx", by: me, in: tripB, world: world)
        #expect(profile(world).foundRegionCount == 1)

        try find("us-ca", by: me, in: tripB, world: world)
        #expect(profile(world).foundRegionCount == 2)
    }

    @Test func partnersFindsInASharedTrip_doNotCount() throws {
        let world = World()
        let trip = try startTrip(in: world, participants: [me, "pal"])
        try find("us-tx", by: me, in: trip, world: world)
        try find("us-ny", by: "pal", in: trip, world: world)
        try find("us-wa", by: "pal", in: trip, world: world)
        #expect(profile(world).foundRegionCount == 1)
    }

    /// OD-17: an undone find keeps its "new plate" XP, so it keeps its place in the count.
    @Test func undoneFind_staysCounted() throws {
        let world = World()
        let trip = try startTrip(in: world, participants: [me])
        let findId = try find("us-tx", by: me, in: trip, world: world)
        try undo(findId, region: "us-tx", by: me, in: trip, world: world)
        #expect(profile(world).foundRegionCount == 1)
    }

    /// A region found on another device arrives only as a server key; the device's own finds add to it.
    @Test func serverKeysFromAnotherDevice_addToTheDevicesFinds() throws {
        let world = World()
        let trip = try startTrip(in: world, participants: [me])
        try find("us-tx", by: me, in: trip, world: world)
        let keys: Set<String> = ["lifetime_unique_region|v1|\(me)|us-tx", "lifetime_unique_region|v1|\(me)|ca-on"]
        #expect(profile(world, serverKeys: keys).foundRegionCount == 2)
    }
}

// MARK: - The card

/// Front = different regions (drives completion and CLASS); back PLATES FOUND = every find.
@MainActor
struct UserDriversLicenseRegionCountTests {

    private let user = AppUser(id: "me", userName: "Tester", firebaseUID: "me")

    private func stats(totalDiscoveries: Int) -> UserLifetimeStats {
        UserLifetimeStats(
            totalCompletedTrips: 40,
            totalGamesPlayed: 60,
            totalDiscoveries: totalDiscoveries,
            totalWeightedScore: 700,
            familyOnlyTripsCount: 0,
            lastComputedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    private func license(finds: Int, regions: Int?) -> UserDriversLicense {
        UserDriversLicenseBuilder.make(
            from: ProfileLicenseInputs(user: user, lifetimeStats: stats(totalDiscoveries: finds), uniqueRegionCount: regions),
            catalogProvider: PinnedProgressionCatalogProvider()
        )
    }

    /// The owner's dev account 2026-12-03: 733 plates found, 69 different regions.
    @Test func manyFindsOfFewerStates_frontShowsUniqueBackShowsTotal() {
        let card = license(finds: 733, regions: 69)
        #expect(card.statesProvincesFound == 69)
        #expect(card.totalStatesProvinces == 101)
        #expect(card.platesFound == 733)
        #expect(card.completion == 69.0 / 101.0)
        #expect(card.licenseClass == "B")
    }

    @Test func oneStateFoundRepeatedly_frontIsOne() {
        let card = license(finds: 4, regions: 1)
        #expect(card.statesProvincesFound == 1)
        #expect(card.platesFound == 4)
        #expect(card.licenseClass == "D")
    }

    @Test func classLetterFollowsUniqueRegions_notFinds() {
        #expect(license(finds: 5_000, regions: 80).licenseClass == "A")
        #expect(license(finds: 5_000, regions: 10).licenseClass == "D")
    }

    @Test func frontNeverExceedsCatalog() {
        let card = license(finds: 726, regions: 726)
        #expect(card.statesProvincesFound == 101)
        #expect(card.completion == 1)
    }
}

// MARK: - Stubs

private struct BundledRewardsConfig: ProgressionRewardsConfigProviding {
    var current: ProgressionRewardsConfig { .bundledDefault }
    func refresh(presentationOverrideJSON: String?) {}
}

/// Test-only catalog provider pinned to bundled defaults.
private final class PinnedProgressionCatalogProvider: ProgressionCatalogProviding, @unchecked Sendable {
    var current: ProgressionCatalog { .bundledDefault }
    func refresh(presentationOverrideJSON: String?, xpToastOverrideJSON: String?) {}
}
