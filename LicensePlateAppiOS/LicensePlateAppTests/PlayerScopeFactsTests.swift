//
//  PlayerScopeFactsTests.swift
//  LicensePlateAppTests
//
//  What the achievements count from: server scope keys and this phone's own XP rows, one award once.
//  The counting rules themselves are pinned by AchievementEvaluatorParityTests.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct PlayerScopeFactsTests {

    private let me = "me"
    private let session = UUID()
    private let game = UUID()

    private func row(
        _ reason: XpReasonCode,
        kind: XpGrantKind,
        item: String,
        user: String = "me",
        session: UUID = XpLedgerGlobalScope.sessionId,
        game: UUID = XpLedgerGlobalScope.gameInstanceId,
        status: XpLedgerStatus = .provisional
    ) -> XpLedgerEvent {
        XpLedgerEvent(
            userId: user, sessionId: session, gameInstanceId: game, sourceEventId: UUID().uuidString,
            sourceEventType: "test", itemId: item, grantKind: kind, status: status, xpDelta: 10,
            reasonCode: reason, xpUniquenessKey: UUID().uuidString
        )
    }

    private func facts(_ rows: [XpLedgerEvent] = [], server: Set<String> = []) -> PlayerScopeFacts {
        PlayerScopeFacts(userId: me, ledgerEvents: rows, serverScopeKeys: server)
    }

    /// Every fact this phone has a row for, as a child who never reaches the server has them.
    private var localRows: [XpLedgerEvent] {
        [
            row(.lifetimeUniqueRegion, kind: .provisionalDiscoveryXp, item: "us-tx"),
            row(.firstFindOfDay, kind: .provisionalDiscoveryXp, item: "2026-08-14"),
            row(.soloNewDiscovery, kind: .provisionalDiscoveryXp, item: "us-tx", session: session, game: game),
            row(.gameEnded, kind: .tripCompletion, item: "game_ended", session: session, game: game),
            row(.gameFullClear, kind: .tripCompletion, item: "game_full_clear", session: session, game: game),
            row(.returnStreakDaily, kind: .milestoneUnlock, item: "2026-08-14", status: .final),
            row(.recapShared, kind: .milestoneUnlock, item: "recap_shared", session: session, status: .final),
        ]
    }

    /// The same awards as the server writes them.
    private var serverKeys: Set<String> {
        let s = session.uuidString, g = game.uuidString
        return [
            "lifetime_unique_region|v1|me|us-tx",
            "first_find_of_day|v1|me|2026-08-14",
            "xp_scope|v1|me|\(s)|\(g)|us-tx|base_region_discovery",
            "game_ended|v1|me|\(g)",
            "game_full_clear|v1|me|\(g)",
            "return_streak_daily|v1|me|2026-08-14",
            "recap_shared|v1|me|\(s)",
        ]
    }

    @Test func phoneOnlyServerOnlyAndBothAreTheSameFacts() {
        let local = facts(localRows)
        #expect(local.foundRegionIds == ["us-tx"])
        #expect(local.findDays == ["2026-08-14"])
        #expect(local.regionIdsByTrip == [session.uuidString: ["us-tx"]])
        #expect(local.endedGameIds == [game.uuidString])
        #expect(local.fullClearGameIds == [game.uuidString])
        #expect(local.bestReturnStreak == 2)
        #expect(local.sharedRecapTripIds == [session.uuidString])
        #expect(facts(server: serverKeys) == local)
        #expect(facts(localRows, server: serverKeys) == local)
    }

    @Test func voidedRowsAndOtherPlayersDoNotCount() {
        let voided = localRows.map { row -> XpLedgerEvent in
            var copy = row
            copy.status = .voided
            return copy
        }
        #expect(facts(voided) == .empty)
        #expect(facts([row(.gameEnded, kind: .tripCompletion, item: "game_ended", user: "pal", session: session, game: game)]) == .empty)
        #expect(facts(server: ["game_ended|v1|pal|g", "xp_scope|v1|pal|s|g|us-tx|base_region_discovery"]) == .empty)
        #expect(PlayerScopeFacts(userId: "", ledgerEvents: localRows, serverScopeKeys: serverKeys) == .empty)
    }

    /// The row gets this label only after the server confirmed the find as first.
    @Test func aConfirmedFirstFinderRowIsTheFindAndTheBonus() {
        func finder(_ reason: XpReasonCode) -> PlayerScopeFacts {
            facts([row(reason, kind: .finalDiscoveryAward, item: "us-tx", session: session, game: game, status: .final)])
        }
        let first = finder(.competitiveFirstFinder)
        #expect(first.firstFinderKeys.count == 1)
        #expect(first.bestTripRegionCount == 1)
        let serverKey = "xp_scope|v1|me|\(session.uuidString)|\(game.uuidString)|us-tx|competitive_first_finder"
        #expect(first.firstFinderKeys == [serverKey])
        #expect(finder(.competitiveLateFinder).firstFinderKeys.isEmpty)
        #expect(finder(.discoveryClaimPendingResolution).firstFinderKeys.isEmpty)
    }

    /// Competitive places and winning the trip have no local row: they wait for the server.
    @Test func serverDecidedAwardsComeFromTheServerOnly() {
        for reason in XpReasonCode.serverDecidedCompletion {
            #expect(XpServerScopeKey.achievementScopes(
                for: row(reason, kind: .tripCompletion, item: reason.rawValue, session: session, game: game)
            ).isEmpty, "\(reason.rawValue)")
        }
        let decided = facts(server: ["trip_competitive_first|v1|me|s1", "competitive_place|2|v1|me|g1"])
        #expect(decided.wonTripIds == ["s1"])
        #expect(decided.podiumKeys.count == 1)
    }

    @Test func aStreakRunJoinsServerAndPhoneDays() {
        let rows = ["2028-02-29", "2028-03-01"].map { row(.returnStreakDaily, kind: .milestoneUnlock, item: $0, status: .final) }
        #expect(facts(rows, server: ["return_streak_daily|v1|me|2028-02-28"]).bestReturnStreak == 4)
    }

    @Test func dayNumbersAreRealCalendarDays() {
        #expect(ScopeCalendarDay.dayNumber("1970-01-01") == 0)
        #expect(ScopeCalendarDay.dayNumber("2026-12-29") == 20_816)
        #expect(ScopeCalendarDay.dayNumber("2028-03-01") == ScopeCalendarDay.dayNumber("2028-02-29").map { $0 + 1 })
        #expect(ScopeCalendarDay.dayNumber("2027-01-01") == ScopeCalendarDay.dayNumber("2026-12-31").map { $0 + 1 })
        for bad in ["2026-02-29", "2026-13-01", "2026-00-10", "2026-01-00", "2026-1-01", "26-01-01", "", "2026-01-0x"] {
            #expect(ScopeCalendarDay.dayNumber(bad) == nil, "\(bad)")
        }
    }

    @Test func theFoundRegionsAreTheLicenseCardsSet() {
        let keys = Set(["us-tx", "ca-on"].map { "lifetime_unique_region|v1|me|\($0)" })
        #expect(facts(localRows, server: keys).foundRegionIds
            == LifetimeFoundRegions.regionIds(userId: me, ledgerEvents: localRows, appliedProgressionScopeKeys: keys))
    }
}
