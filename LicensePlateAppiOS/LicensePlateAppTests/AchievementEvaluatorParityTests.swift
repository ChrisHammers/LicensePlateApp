//
//  AchievementEvaluatorParityTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

/// The same cases run on the server: `functions/src/achievementEvaluatorParity.test.ts`.
@MainActor
struct AchievementEvaluatorParityTests {

    private struct FixtureFile: Decodable {
        var cases: [FixtureCase]
    }

    private struct FixtureCase: Decodable {
        var achievementId: String
        /// Only for an evaluator no catalog entry uses yet.
        var entry: FixtureEntry?
        var inputs: FixtureInputs
        var expected: FixtureExpected
    }

    private struct FixtureEntry: Decodable {
        var evaluator: ProgressionCatalogAchievementEvaluator
        var goal: Int
    }

    /// A value of the stored `achievementFacts` map: a number, or a map of marked keys.
    private enum FixtureFact: Decodable {
        case number(Int)
        case marks([String: Bool])

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                self = .number(number)
            } else {
                self = .marks(try container.decode([String: Bool].self))
            }
        }

        var stored: Any {
            switch self {
            case .number(let number): return number
            case .marks(let marks): return marks
            }
        }
    }

    private struct FixtureInputs: Decodable {
        var progression: FixtureProgression?
        var lifetimeStats: FixtureLifetimeStats?
        var isFamilyMember: Bool
        var isRoyale: Bool
        var isGold: Bool
        var isFounder: Bool
        var isAvatarCustomized: Bool
        var scopeKeys: [String]
        var facts: [String: FixtureFact]
    }

    private struct FixtureProgression: Decodable {
        var everCompetitiveFirstPlace: Bool?
        var competitiveFirstPlaceFinishes: Int?
    }

    private struct FixtureLifetimeStats: Decodable {
        var totalCompletedTrips: Int?
        var totalDiscoveries: Int?
    }

    private struct FixtureExpected: Decodable {
        var progress: Int
        var unlocked: Bool
    }

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/AchievementEvaluatorParityFixtures.json")

    private static let fixture: FixtureFile = {
        let data = try! Data(contentsOf: fixtureURL)
        return try! JSONDecoder().decode(FixtureFile.self, from: data)
    }()

    private func entry(for testCase: FixtureCase) throws -> ProgressionCatalogAchievement {
        guard let fixture = testCase.entry else {
            return try #require(
                ProgressionCatalog.bundledFile.achievements.first { $0.id == testCase.achievementId },
                "\(testCase.achievementId)"
            )
        }
        return ProgressionCatalogAchievement(
            id: testCase.achievementId, titleKey: "t", detailKey: "d", icon: "star", rarity: .common,
            category: .milestones, goal: fixture.goal, xpReward: 0, hidden: false, evaluator: fixture.evaluator
        )
    }

    private func inputs(from fixture: FixtureInputs) -> AchievementProgressInputs {
        let progression = UserProgressionEffectiveTotals(
            totalXp: 0,
            acceptedRegionFindCount: 0,
            competitiveFirstPlaceFinishes: fixture.progression?.competitiveFirstPlaceFinishes ?? 0,
            everCompetitiveFirstPlace: fixture.progression?.everCompetitiveFirstPlace ?? false,
            hasPendingLocalProgression: false,
            achievementFacts: AchievementFacts(storedMap: fixture.facts.mapValues(\.stored))
        )

        let lifetimeStats: UserLifetimeStats?
        if let stats = fixture.lifetimeStats {
            lifetimeStats = UserLifetimeStats(
                totalCompletedTrips: stats.totalCompletedTrips ?? 0,
                totalGamesPlayed: 0,
                totalDiscoveries: stats.totalDiscoveries ?? 0,
                totalWeightedScore: 0,
                familyOnlyTripsCount: 0,
                lastComputedAt: .now
            )
        } else {
            lifetimeStats = nil
        }

        return AchievementProgressInputs(
            progression: progression,
            lifetimeStats: lifetimeStats,
            isFamilyMember: fixture.isFamilyMember,
            isRoyale: fixture.isRoyale,
            isFounder: fixture.isFounder,
            isGold: fixture.isGold,
            isAvatarCustomized: fixture.isAvatarCustomized,
            scopes: PlayerScopeFacts(userId: "uid1", ledgerEvents: [], serverScopeKeys: Set(fixture.scopeKeys))
        )
    }

    @Test func allFixtureCasesMatchResolver() throws {
        for testCase in Self.fixture.cases {
            let result = AchievementProgressResolver.statuses(
                for: [try entry(for: testCase)],
                inputs: inputs(from: testCase.inputs)
            )[testCase.achievementId] ?? .locked
            #expect(result.progress == testCase.expected.progress, "\(testCase.achievementId)")
            #expect(result.isUnlocked == testCase.expected.unlocked, "\(testCase.achievementId)")
        }
    }

    @Test func everyAchievementHasACaseAtTheGoalAndOneBelow() {
        for achievement in ProgressionCatalog.bundledFile.activeAchievements {
            let progress = Self.fixture.cases.filter { $0.achievementId == achievement.id }.map(\.expected.progress)
            #expect(progress == [achievement.goal, achievement.goal - 1], "\(achievement.id)")
        }
    }

    @Test func everyEvaluatorHasACase() {
        let catalog = ProgressionCatalog.bundledFile
        let covered = Set(Self.fixture.cases.compactMap { testCase in
            testCase.entry?.evaluator ?? catalog.achievements.first { $0.id == testCase.achievementId }?.evaluator
        })
        #expect(covered == Set(ProgressionCatalogAchievementEvaluator.allCases))
    }
}
