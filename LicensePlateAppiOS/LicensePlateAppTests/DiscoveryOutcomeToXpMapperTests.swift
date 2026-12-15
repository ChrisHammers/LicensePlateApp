//
//  DiscoveryOutcomeToXpMapperTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

struct DiscoveryOutcomeToXpMapperTests {

    @Test func mapsLateToFinalPhase() {
        let r = DiscoveryResolution(
            sourceEventId: "e1",
            sessionId: UUID(),
            gameInstanceId: UUID(),
            itemId: "TX",
            actorUserId: "u1",
            finalOutcome: .acceptedLate,
            tripScoringOutcome: .acceptedLate,
            personalHistoryOutcome: .acceptedLate,
            finalXpAward: 4,
            xpReason: .competitiveLateFinder
        )
        let m = DiscoveryOutcomeToXpMapper.map(resolution: r, gameMode: .competitive, tripMode: .multiplayer)
        // A late find in a Competitive game settles at the base discovery XP (owner 2026-07-31:
        // "default is +10 and +5 is added later"; see XpAwardRuleEngineTests.competitiveLateNet10).
        // The amount comes from the rule engine, not from the resolution's stored `finalXpAward` (4).
        #expect(m.finalNetXp == ProgressionRewardsConfigProvider.shared.current.xp.baseDiscoveryXp)
        #expect(m.reasonCode == .competitiveLateFinder)
        #expect(m.resolvedXpPhase == .final)
    }

    @Test func pendingMapsToProvisionalPhase() {
        let r = DiscoveryResolution(
            sourceEventId: "e1",
            sessionId: UUID(),
            gameInstanceId: UUID(),
            itemId: "TX",
            actorUserId: "u1",
            finalOutcome: .pending,
            tripScoringOutcome: .pending,
            personalHistoryOutcome: .pending,
            finalXpAward: 0,
            xpReason: .discoveryClaimPendingResolution
        )
        let m = DiscoveryOutcomeToXpMapper.map(resolution: r, gameMode: .competitive, tripMode: .multiplayer)
        #expect(m.finalNetXp == 0)
        #expect(m.resolvedXpPhase == .provisional)
    }
}
