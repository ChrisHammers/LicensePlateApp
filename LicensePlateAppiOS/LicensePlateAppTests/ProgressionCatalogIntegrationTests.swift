//
//  ProgressionCatalogIntegrationTests.swift
//  LicensePlateAppTests
//
//  Phase 7 — rank ladder boundaries and license card alignment.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct ProgressionCatalogIntegrationTests {

    private let ladder = ProgressionCatalogProjection.rankLadder(from: .bundledFile)

    @Test func everyRankStartsExactlyAtItsThreshold() {
        for rank in ladder.ranks {
            #expect(ladder.currentRank(xp: rank.xpRequired).level == rank.level)
            if rank.xpRequired > 0 {
                #expect(ladder.currentRank(xp: rank.xpRequired - 1).level == rank.level - 1)
            }
        }
    }

    @Test func lastRankHasNoNextRankAndFullProgress() throws {
        let last = try #require(ladder.ranks.last)
        #expect(ladder.nextRank(xp: last.xpRequired) == nil)
        #expect(ladder.progress(xp: last.xpRequired) == 1)
    }

    @Test func licenseCardAndLadderAgreeAtEveryThreshold() {
        let user = AppUser(id: "u1", userName: "Tester", firebaseUID: "u1")
        for rank in ladder.ranks {
            let license = UserDriversLicenseBuilder.make(
                from: ProfileLicenseInputs(user: user, totalXp: rank.xpRequired),
                catalogProvider: FixedProgressionCatalogProvider()
            )
            #expect(license.rankLevel == rank.level)
            #expect(license.userName == "Tester")
        }
    }

    @Test func rankProgressUsesMonotonicFraction() {
        let midRankXp = (ladder.ranks[1].xpRequired + ladder.ranks[2].xpRequired) / 2
        let progress = ladder.progress(xp: midRankXp)
        #expect(progress > 0)
        #expect(progress < 1)
    }
}

/// Test-only catalog provider pinned to the shipped file.
private final class FixedProgressionCatalogProvider: ProgressionCatalogProviding, @unchecked Sendable {
    var current: ProgressionCatalog { .bundledFile }
    func refresh(presentationOverrideJSON: String?, xpToastOverrideJSON: String?) {}
}
