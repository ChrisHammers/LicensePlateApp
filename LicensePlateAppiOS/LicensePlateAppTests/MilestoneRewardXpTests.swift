//
//  MilestoneRewardXpTests.swift
//  LicensePlateAppTests
//
//  SRS L145 (owner 2026-12-31). A milestone's reward XP counts on the phone at once, as XP the
//  server has not recorded yet, and stops counting when the server's record carries the payment.
//
//  Pinned here:
//    * the row: one per milestone, none for a milestone without reward XP;
//    * the mark it stands for, byte for byte the server's;
//    * the total: counted until the server pays, the shown number equal before and after the
//      payment, and kept for a milestone the server does not confirm;
//    * which milestones are owed a row: a new unlock at once, an older one only once the server's
//      record has arrived, never one the server has paid.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct MilestoneRewardXpTests {

    private let userId = "u1"

    private func server(totalXp: Int, scopes: Set<String> = []) -> UserProgressionSnapshot {
        UserProgressionSnapshot(
            totalXp: totalXp,
            acceptedRegionFindCount: 0,
            competitiveFirstPlaceFinishes: 0,
            everCompetitiveFirstPlace: false,
            lastUpdatedAt: nil,
            appliedProgressionEventIds: [],
            appliedProgressionScopeKeys: scopes
        )
    }

    private func shownTotal(rows: [XpLedgerEvent], server: UserProgressionSnapshot) -> ProgressionDisplayTotals {
        ProgressionDisplayTotalsResolver.resolve(
            userId: userId,
            ledgerEvents: rows,
            serverSnapshot: server,
            verifiedGrantSum: nil,
            hasReceivedGrantSnapshot: false
        )
    }

    private func owed(
        unlocked: Set<String> = [],
        unlockedNow: Set<String> = [],
        rewards: [String: Int] = ["first_collab": 100, "blink": 100, "founder": 0],
        scopes: Set<String> = [],
        serverRecordArrived: Bool,
        rows: [XpLedgerEvent] = []
    ) -> [String] {
        MilestoneRewardXp.idsOwedARow(
            unlockedIds: unlocked,
            unlockedNowIds: unlockedNow,
            xpRewardById: rewards,
            userId: userId,
            serverScopeKeys: scopes,
            serverRecordArrived: serverRecordArrived,
            rows: rows
        )
    }

    // MARK: - The row

    @Test func oneRowPerMilestoneForTheWholeAccount() throws {
        let row = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "first_collab", xpReward: 100))
        #expect(row.userId == userId)
        #expect(row.itemId == "first_collab")
        #expect(row.xpDelta == 100)
        #expect(row.grantKind == .milestoneUnlock)
        #expect(row.reasonCode == .milestoneUnlock)
        #expect(row.status == .final)
        #expect(row.sessionId == XpLedgerGlobalScope.sessionId)
        #expect(row.gameInstanceId == XpLedgerGlobalScope.gameInstanceId)
        #expect(MilestoneRewardXp.isRewardRow(row))

        // The same milestone a second time is the same slot; another milestone is another.
        let again = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "first_collab", xpReward: 100))
        let other = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "blink", xpReward: 100))
        #expect(again.xpUniquenessKey == row.xpUniquenessKey)
        #expect(other.xpUniquenessKey != row.xpUniquenessKey)
    }

    @Test func noRowWithoutRewardXpOrWithoutAPlayer() {
        #expect(MilestoneRewardXp.row(userId: userId, achievementId: "founder", xpReward: 0) == nil)
        #expect(MilestoneRewardXp.row(userId: userId, achievementId: "founder", xpReward: -5) == nil)
        #expect(MilestoneRewardXp.row(userId: "", achievementId: "blink", xpReward: 100) == nil)
        #expect(MilestoneRewardXp.row(userId: userId, achievementId: "", xpReward: 100) == nil)
    }

    /// Every milestone of the shipped list with reward XP gets a row; the three without get none.
    @Test func theShippedListGivesARowExactlyWhereThereIsRewardXp() {
        let achievements = ProgressionCatalog.bundledFile.achievements
        #expect(!achievements.isEmpty)
        for achievement in achievements {
            let row = MilestoneRewardXp.row(userId: userId, achievementId: achievement.id, xpReward: achievement.xpReward)
            #expect((row != nil) == (achievement.xpReward > 0), "unexpected row state for \(achievement.id)")
        }
        let withoutReward = Set(achievements.filter { $0.xpReward <= 0 }.map(\.id))
        #expect(withoutReward == ["founder", "royale", "gold"])
    }

    /// The streak's daily XP and the shared-recap mark use the same grant kind; they are not reward rows.
    @Test func theStreakAndTheRecapMarkAreNotRewardRows() {
        func row(reason: XpReasonCode) -> XpLedgerEvent {
            XpLedgerEvent(
                userId: userId,
                sessionId: XpLedgerGlobalScope.sessionId,
                gameInstanceId: XpLedgerGlobalScope.gameInstanceId,
                sourceEventId: "probe",
                sourceEventType: "probe",
                itemId: "2026-12-31",
                grantKind: .milestoneUnlock,
                status: .final,
                xpDelta: 5,
                reasonCode: reason,
                xpUniquenessKey: "probe-\(reason.rawValue)"
            )
        }
        #expect(!MilestoneRewardXp.isRewardRow(row(reason: .returnStreakDaily)))
        #expect(!MilestoneRewardXp.isRewardRow(row(reason: .recapShared)))
        #expect(XpServerScopeKey.mirrored(for: row(reason: .returnStreakDaily)) == nil)
        #expect(XpServerScopeKey.mirrored(for: row(reason: .recapShared)) == nil)
    }

    // MARK: - The server's mark

    /// The row stands for the mark the server writes with the payment. Changing the template on
    /// either side fails this test. Build-machine-only by nature (reads the functions source via
    /// #filePath), like `baseGrantIdempotencyKeyIsPinnedToTheFunctionsSource`.
    @Test func theRowStandsForTheServersPaymentMark() throws {
        let functionsSource = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("functions/src")
        let core = try String(
            contentsOf: functionsSource.appendingPathComponent("progressionCore.ts"),
            encoding: .utf8
        )
        let sync = try String(
            contentsOf: functionsSource.appendingPathComponent("syncUserAchievementUnlocks.ts"),
            encoding: .utf8
        )
        #expect(core.contains(#"return `achievement_xp|v1|${userId}|${achievementId}`;"#))
        #expect(sync.contains("[plan.progressionWrite.scopeKey]: admin.firestore.FieldValue.serverTimestamp(),"))
        #expect(sync.contains("idempotencyKey: plan.progressionWrite.scopeKey,"))

        let key = "achievement_xp|v1|u1|first_collab"
        #expect(MilestoneRewardXp.serverScopeKey(userId: userId, achievementId: "first_collab") == key)
        let row = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "first_collab", xpReward: 100))
        #expect(XpServerScopeKey.mirrored(for: row) == key)
        #expect(XpGainToastEligibility.mirroredServerScopeKey(for: row) == key)
        // It is no find and no streak day: the milestone counts read nothing from it.
        #expect(XpServerScopeKey.baseDiscoveryTotalOnlyScope(for: row) == nil)
        #expect(XpServerScopeKey.achievementScopes(for: row) == [key])
    }

    // MARK: - The total

    @Test func theRewardCountsAtOnceAndTheShownNumberDoesNotMoveAtThePayment() throws {
        let row = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "first_collab", xpReward: 100))

        // Unlocked on the phone, the server has not paid.
        let before = shownTotal(rows: [row], server: server(totalXp: 1_000))
        #expect(before.serverXp == 1_000)
        #expect(before.openProvisionalXp == 100)
        #expect(before.displayedTotalXp == 1_100)

        // The server pays: its total grows and the mark arrives in the same record update.
        let key = MilestoneRewardXp.serverScopeKey(userId: userId, achievementId: "first_collab")
        let after = shownTotal(rows: [row], server: server(totalXp: 1_100, scopes: [key]))
        #expect(after.serverXp == 1_100)
        #expect(after.openProvisionalXp == 0)
        #expect(after.displayedTotalXp == before.displayedTotalXp)
    }

    /// The server does not confirm the milestone: other XP arrives, this reward stays not synced.
    @Test func aMilestoneTheServerDoesNotConfirmKeepsItsXpOnThePhone() throws {
        let row = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "blink", xpReward: 100))
        let otherMark = MilestoneRewardXp.serverScopeKey(userId: userId, achievementId: "first_plate")
        let later = shownTotal(rows: [row], server: server(totalXp: 1_050, scopes: [otherMark]))
        #expect(later.openProvisionalXp == 100)
        #expect(later.displayedTotalXp == 1_150)
    }

    @Test func aMarkOfAnotherPlayerOrAVoidedRowChangesNothing() throws {
        var row = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "blink", xpReward: 100))
        let foreignMark = MilestoneRewardXp.serverScopeKey(userId: "someone-else", achievementId: "blink")
        #expect(shownTotal(rows: [row], server: server(totalXp: 10, scopes: [foreignMark])).displayedTotalXp == 110)

        row.status = .voided
        #expect(shownTotal(rows: [row], server: server(totalXp: 10)).displayedTotalXp == 10)
    }

    // MARK: - Which milestones are owed a row

    @Test func aNewUnlockIsOwedItsRowAtOnceAlsoWithoutTheServersRecord() {
        #expect(owed(unlockedNow: ["first_collab"], serverRecordArrived: false) == ["first_collab"])
        #expect(owed(unlocked: ["first_collab"], unlockedNow: ["first_collab"], serverRecordArrived: false) == ["first_collab"])
    }

    @Test func anOlderUnlockWaitsForTheServersRecord() {
        // No record from the server yet: a milestone paid long ago would look unpaid.
        #expect(owed(unlocked: ["first_collab", "blink"], serverRecordArrived: false).isEmpty)
        // The record has arrived and shows no payment for either.
        #expect(owed(unlocked: ["first_collab", "blink"], serverRecordArrived: true) == ["blink", "first_collab"])
    }

    @Test func aPaidMilestoneIsOwedNothing() {
        let paid = MilestoneRewardXp.serverScopeKey(userId: userId, achievementId: "first_collab")
        #expect(owed(unlocked: ["first_collab", "blink"], scopes: [paid], serverRecordArrived: true) == ["blink"])
        // Also when it unlocks in this very check: the mark is in the copy of the record the phone holds.
        #expect(owed(unlockedNow: ["first_collab"], scopes: [paid], serverRecordArrived: false).isEmpty)
    }

    @Test func aMilestoneWithItsRowOrWithoutRewardXpIsOwedNothing() throws {
        let row = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "first_collab", xpReward: 100))
        #expect(owed(unlocked: ["first_collab", "founder"], serverRecordArrived: true, rows: [row]).isEmpty)
        #expect(owed(unlockedNow: ["founder", "not_in_the_list"], serverRecordArrived: true).isEmpty)
    }

    @Test func aVoidedRowOrAnotherPlayersRowDoesNotStandInForIt() throws {
        var voided = try #require(MilestoneRewardXp.row(userId: userId, achievementId: "first_collab", xpReward: 100))
        voided.status = .voided
        let foreign = try #require(MilestoneRewardXp.row(userId: "someone-else", achievementId: "first_collab", xpReward: 100))
        #expect(owed(unlocked: ["first_collab"], serverRecordArrived: true, rows: [voided, foreign]) == ["first_collab"])
    }

    @Test func nobodyIsOwedARowWithoutAPlayer() {
        let ids = MilestoneRewardXp.idsOwedARow(
            unlockedIds: ["first_collab"],
            unlockedNowIds: ["first_collab"],
            xpRewardById: ["first_collab": 100],
            userId: "",
            serverScopeKeys: [],
            serverRecordArrived: true,
            rows: []
        )
        #expect(ids.isEmpty)
    }
}
