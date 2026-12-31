//
//  PaidFindMarksTests.swift
//  LicensePlateAppTests
//
//  SRS L140, stage 1 (owner 2026-12-30). The server takes old per-find marks off the progress
//  record; the phone completes its list from the payment documents it already downloads.
//
//  Pinned here:
//    * the list rule: which payment documents count, and that one newer than the record does not;
//    * that the completed list gives every calculation the same number as the complete record
//      (the pending XP of a row, the six milestones that count finds);
//    * the wait: a thinned record never goes out, and never raises a "received" flag, before its
//      payment documents are there, unless they will not come; and the shown XP never drops on
//      the way;
//    * that a record which was never thinned is published exactly as before.
//  No backend: the repositories take a fake listener and fake payment documents.
//

import Combine
import Foundation
import Testing
import FirebaseFirestore
@testable import LicensePlateApp

// MARK: - Fakes

private final class InertRegistration: NSObject, ListenerRegistration {
    func remove() {}
}

@MainActor
private final class FakePaymentDocuments: PaymentDocumentsSource {
    var onPaymentDocumentsChanged: (@MainActor () -> Void)?
    var userId = "me"
    private(set) var documents = PaymentDocuments(state: .loading, grants: [])

    func paymentDocuments(for userId: String) -> PaymentDocuments {
        userId == self.userId ? documents : .unavailable
    }

    /// Changes the answer and says so, as `XpGrantRemoteRepository` does after each change.
    func set(_ state: PaymentDocuments.State, _ grants: [UserXpGrant] = []) {
        documents = PaymentDocuments(state: state, grants: grants)
        onPaymentDocumentsChanged?()
    }
}

// MARK: - Fixtures

private let me = "me"
private let trip = UUID()
private let game = UUID()
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func baseMark(_ region: String, trip: UUID = trip, game: UUID = game, user: String = me) -> String {
    "xp_scope|v1|\(user)|\(trip.uuidString)|\(game.uuidString)|\(region)|base_region_discovery"
}

private func firstFinderMark(_ region: String) -> String {
    "xp_scope|v1|\(me)|\(trip.uuidString)|\(game.uuidString)|\(region)|competitive_first_finder"
}

private func grant(_ key: String, at date: Date?, amount: Int = 10) -> UserXpGrant {
    UserXpGrant(
        grantId: "activity|ev|\(me)|\(key)", amount: amount, reason: "region_found_base_discovery",
        sourceType: "activity_event", sourceId: "ev", idempotencyKey: key, sessionId: trip.uuidString,
        achievementId: nil, xpRewardAtGrant: nil, grantedAt: date
    )
}

/// A record document as Firestore hands it over.
private func recordData(
    totalXp: Int = 500,
    marks: [String],
    events: [String] = ["ev-1"],
    updatedAt: Date? = t0,
    thinned: Bool
) -> [String: Any] {
    var data: [String: Any] = [
        "totalXp": totalXp,
        "acceptedRegionFindCount": 7,
        "appliedProgressionEvents": Dictionary(uniqueKeysWithValues: events.map { ($0, Timestamp(date: t0)) }),
        "appliedProgressionScopes": Dictionary(uniqueKeysWithValues: marks.map { ($0, Timestamp(date: t0)) }),
    ]
    if let updatedAt { data["lastUpdatedAt"] = Timestamp(date: updatedAt) }
    if thinned { data[UserProgressionRepository.thinnedField] = Timestamp(date: t0.addingTimeInterval(-86_400 * 40)) }
    return data
}

// MARK: - The list rule

@MainActor
struct PaidFindMarksTests {

    @Test func onlyTheTwoMarksThatExistOncePerFindAreCompleted() {
        #expect(PaidFindMarks.isPerFindMark(baseMark("us-ca")))
        #expect(PaidFindMarks.isPerFindMark(firstFinderMark("us-ca")))
        for other in [
            "lifetime_unique_region|v1|me|us-ca",
            "first_find_of_day|v1|me|2026-12-30",
            "game_ended|v1|me|g",
            "game_full_clear|v1|me|g",
            "competitive_place|1|v1|me|g",
            "trip_ended|v1|me|t",
            "trip_participation|v1|me|t",
            "trip_competitive_first|v1|me|t",
            "achievement_xp|v1|me|border_run",
            "return_streak_daily|v1|me|2026-12-30",
            "recap_shared|v1|me|t",
            "legacy_unledgered_balance|v1",
            "xp_scope|v1|me|t|g|us-ca|something_else",
            "xp_scope|v2|me|t|g|us-ca|base_region_discovery",
            "xp_scope|v1|me|t|g|base_region_discovery",
            "xp_scope|v1|me|t|g|us-ca|extra|base_region_discovery",
            "xp_scope|v1|base_region_discovery",
            "",
        ] {
            #expect(!PaidFindMarks.isPerFindMark(other), "\(other)")
        }
    }

    @Test func aPaymentCountsOnlyWhenItIsNotNewerThanTheRecord() {
        let grants = [
            grant(baseMark("us-old"), at: t0.addingTimeInterval(-86_400 * 60)),
            grant(baseMark("us-same"), at: t0),
            grant(baseMark("us-newer"), at: t0.addingTimeInterval(0.001)),
            grant(baseMark("us-untimed"), at: nil),
            grant(firstFinderMark("us-old"), at: t0.addingTimeInterval(-86_400 * 60), amount: 5),
            grant("lifetime_unique_region|v1|me|us-old", at: t0.addingTimeInterval(-86_400 * 60)),
            grant("achievement_xp|v1|me|border_run", at: t0.addingTimeInterval(-86_400 * 60)),
        ]
        #expect(PaidFindMarks.marks(in: grants, notNewerThan: t0) == [
            baseMark("us-old"), baseMark("us-same"), firstFinderMark("us-old"),
        ])
        // A record without a time says nothing about what it contains: nothing is added.
        #expect(PaidFindMarks.marks(in: grants, notNewerThan: nil).isEmpty)
        #expect(PaidFindMarks.marks(in: [], notNewerThan: t0).isEmpty)
    }

    @Test func onlyAThinnedRecordEverWaits() {
        for state in [PaymentDocuments.State.loading, .fromCache, .confirmed, .unavailable] {
            for fromServer in [false, true] {
                #expect(!PaidFindMarks.mustWait(recordIsThinned: false, recordIsFromServer: fromServer, payments: state))
            }
        }
        // Thinned: until the payment documents are at least as certain as the record itself.
        #expect(PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: false, payments: .loading))
        #expect(PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: true, payments: .loading))
        #expect(!PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: false, payments: .fromCache))
        #expect(PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: true, payments: .fromCache))
        #expect(!PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: false, payments: .confirmed))
        #expect(!PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: true, payments: .confirmed))
        // They cannot arrive: nothing waits.
        #expect(!PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: false, payments: .unavailable))
        #expect(!PaidFindMarks.mustWait(recordIsThinned: true, recordIsFromServer: true, payments: .unavailable))
    }

    // MARK: The same numbers as the complete record

    /// A player's complete marks, and the same player after the server took the old per-find
    /// marks off the record: those are now only in payment documents.
    private struct Split {
        let complete: Set<String>
        let onRecord: Set<String>
        let grants: [UserXpGrant]
        var completed: Set<String> { onRecord.union(PaidFindMarks.marks(in: grants, notNewerThan: t0)) }
    }

    private func split() -> Split {
        let otherTrip = UUID()
        let old: [String] =
            (0..<32).map { baseMark("us-r\($0)") }
            + [baseMark("us-ca"), baseMark("us-ny"), baseMark("ca-on"), baseMark("mx-mor")]
            + (0..<26).map { firstFinderMark("us-r\($0)") }
        let young = [baseMark("us-tx", trip: otherTrip), baseMark("us-nm", trip: otherTrip)]
        let slow: Set<String> = [
            "lifetime_unique_region|v1|me|us-ca", "lifetime_unique_region|v1|me|ca-on",
            "first_find_of_day|v1|me|2026-08-14", "game_ended|v1|me|\(game.uuidString)",
            "competitive_place|1|v1|me|\(game.uuidString)", "achievement_xp|v1|me|first_plate",
            "return_streak_daily|v1|me|2026-08-14",
        ]
        return Split(
            complete: slow.union(old).union(young),
            onRecord: slow.union(young),
            grants: old.map { grant($0, at: t0.addingTimeInterval(-86_400 * 45)) }
                + young.map { grant($0, at: t0.addingTimeInterval(-3600)) }
                + [grant("lifetime_unique_region|v1|me|us-ca", at: t0.addingTimeInterval(-86_400 * 45), amount: 25)]
        )
    }

    @Test func theCompletedListIsTheListTheRecordHeldBefore() {
        let s = split()
        #expect(s.completed == s.complete)
        #expect(s.onRecord != s.complete)
    }

    @Test func theSixMilestonesCountTheSameFromTheCompletedList() {
        let s = split()
        let before = PlayerScopeFacts(userId: me, ledgerEvents: [], serverScopeKeys: s.complete)
        let after = PlayerScopeFacts(userId: me, ledgerEvents: [], serverScopeKeys: s.completed)
        #expect(after == before)
        // The numbers the six milestones read: most plates and countries in one trip, both coasts,
        // first finds.
        #expect(after.bestTripRegionCount == 36)
        #expect(after.bestTripCountryCount == 3)
        #expect(after.firstFinderKeys.count == 26)
        #expect(after.hasTrip(withRegionOfEvery: [["us-ny"], ["us-ca"]]))
        // What the phone would show from the thinned record alone: the reason for all of this.
        let short = PlayerScopeFacts(userId: me, ledgerEvents: [], serverScopeKeys: s.onRecord)
        #expect(short.bestTripRegionCount == 2)
        #expect(short.firstFinderKeys.isEmpty)
    }

    /// The one row that retires on a per-find mark: the same plate logged on a second phone of the
    /// account, before that phone's own event is handled (§3.1.1 item 29a).
    @Test func aRowOfASecondPhoneRetiresOnAMarkThatIsOnlyInAPaymentDocument() {
        let s = split()
        let row = XpLedgerEvent(
            userId: me, sessionId: trip, gameInstanceId: game, sourceEventId: "second-phone-event",
            sourceEventType: "test", itemId: "us-ca", grantKind: .finalDiscoveryAward, status: .final,
            xpDelta: 10, reasonCode: .soloNewDiscovery, xpUniquenessKey: UUID().uuidString
        )
        func pending(_ marks: Set<String>) -> Int {
            LedgerPendingXpTotals.openProvisionalSum(
                from: [row], appliedProgressionEventIds: ["ev-1"], appliedProgressionScopeKeys: marks
            )
        }
        #expect(pending(s.complete) == 0)
        #expect(pending(s.completed) == 0)
        #expect(pending(s.onRecord) == 10)
    }

    /// A find's own row retires on its EVENT mark, which is never thinned: the shown XP of a
    /// thinned record does not depend on the payment documents at all.
    @Test func aFindsOwnRowRetiresOnItsEventMarkWhateverTheMarks() {
        let row = XpLedgerEvent(
            userId: me, sessionId: trip, gameInstanceId: game, sourceEventId: "ev-1",
            sourceEventType: "test", itemId: "us-ca", grantKind: .finalDiscoveryAward, status: .final,
            xpDelta: 10, reasonCode: .soloNewDiscovery, xpUniquenessKey: UUID().uuidString
        )
        #expect(LedgerPendingXpTotals.openProvisionalSum(
            from: [row], appliedProgressionEventIds: ["ev-1"], appliedProgressionScopeKeys: []
        ) == 0)
    }
}

// MARK: - The record repository

@MainActor
struct ThinnedProgressRecordTests {

    private func makeRepository(payments: FakePaymentDocuments?) -> UserProgressionRepository {
        let repository = UserProgressionRepository(
            attach: { _, _ in InertRegistration() },
            rebindScheduler: ListenerRebindScheduler(sleep: { _ in }),
            payments: payments
        )
        repository.startListening(userId: me)
        return repository
    }

    private let oldGrant = grant(baseMark("us-old"), at: t0.addingTimeInterval(-86_400 * 60))

    // MARK: A record that was never thinned

    @Test func aRecordThatWasNeverThinnedIsPublishedAtOnceWhateverThePaymentDocuments() {
        for state in [PaymentDocuments.State.loading, .fromCache, .confirmed, .unavailable] {
            let payments = FakePaymentDocuments()
            let repository = makeRepository(payments: payments)
            payments.set(state, [oldGrant])

            #expect(repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: false), isFromCache: false))
            // Its own marks and nothing else: no payment document is added to it.
            #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx")])
            #expect(repository.snapshot?.totalXp == 500)
            #expect(repository.hasReceivedInitialSnapshot)
            #expect(repository.hasReceivedServerSnapshot)
            #expect(!repository.isWaitingForPaymentDocuments)
        }
    }

    /// The order the readers were built on: the data, then "the server has answered", then
    /// "something has arrived". `@Published` emits in willSet, so each sink sees what is already set.
    @Test func aRecordThatWasNeverThinnedKeepsTheOrderOfItsThreeChanges() {
        let repository = makeRepository(payments: FakePaymentDocuments())
        var order: [String] = []
        var cancellables: Set<AnyCancellable> = []
        repository.$snapshot.dropFirst().sink { _ in order.append("data") }.store(in: &cancellables)
        repository.$hasReceivedServerSnapshot.dropFirst().sink { value in
            order.append("server:\(value) data:\(repository.snapshot != nil)")
        }.store(in: &cancellables)
        repository.$hasReceivedInitialSnapshot.dropFirst().sink { value in
            order.append("initial:\(value) server:\(repository.hasReceivedServerSnapshot)")
        }.store(in: &cancellables)

        repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: false), isFromCache: false)
        #expect(order == ["data", "server:true data:true", "initial:true server:true"])
    }

    @Test func aMissingDocumentIsAnAnswerAndNeverWaits() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        #expect(repository.receive(recordData: nil, isFromCache: false))
        #expect(repository.snapshot == nil)
        #expect(repository.hasReceivedInitialSnapshot)
        #expect(repository.hasReceivedServerSnapshot)
    }

    // MARK: A thinned record, nothing shown yet

    @Test func aThinnedRecordWaitsForItsPaymentDocumentsAndTheFlagsWaitWithIt() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)

        #expect(!repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: true))
        #expect(repository.snapshot == nil)
        #expect(!repository.hasReceivedInitialSnapshot)
        #expect(!repository.hasReceivedServerSnapshot)
        #expect(repository.isWaitingForPaymentDocuments)

        // The phone's own copy of the payment documents arrives: the cached record goes out, complete.
        payments.set(.fromCache, [oldGrant])
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx"), baseMark("us-old")])
        #expect(repository.hasReceivedInitialSnapshot)
        #expect(!repository.hasReceivedServerSnapshot)
        #expect(!repository.isWaitingForPaymentDocuments)
    }

    /// A new phone with a long list of payments: the record waits as long as they take. No timer
    /// lets a short list out (a short list is how a shown number could drop afterwards).
    @Test func theWaitHasNoTimeLimit() async {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        #expect(!repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false))
        for _ in 0..<200 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(repository.snapshot == nil)
        #expect(!repository.hasReceivedInitialSnapshot)
        #expect(repository.isWaitingForPaymentDocuments)

        // The phone's own copy is not enough for a record the server confirmed.
        payments.set(.fromCache, [oldGrant])
        #expect(repository.snapshot == nil)
        payments.set(.confirmed, [oldGrant])
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx"), baseMark("us-old")])
        #expect(repository.hasReceivedInitialSnapshot)
        #expect(repository.hasReceivedServerSnapshot)
    }

    @Test func whenThePaymentDocumentsWillNotComeTheRecordIsShownAtOnce() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.unavailable)
        #expect(repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: true))
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx")])
        #expect(repository.hasReceivedInitialSnapshot)

        // A repository without payment documents at all (the listen-lifecycle tests) does the same.
        let alone = makeRepository(payments: nil)
        #expect(alone.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false))
        #expect(alone.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx")])
        #expect(alone.hasReceivedServerSnapshot)
    }

    @Test func aWaitingRecordGoesOutOnceThePaymentsWillNotCome() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        #expect(!repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false))
        // The rebind budget is spent, or nobody is signed in: `XpGrantRemoteRepository` says so.
        payments.set(.unavailable)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx")])
        #expect(repository.hasReceivedInitialSnapshot)
        #expect(repository.hasReceivedServerSnapshot)
        #expect(!repository.isWaitingForPaymentDocuments)
    }

    // MARK: A thinned record while another one is on screen

    @Test func aRecordTheServerConfirmedWaitsUntilTheServerConfirmedThePaymentDocuments() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.fromCache, [])
        #expect(repository.receive(recordData: recordData(totalXp: 400, marks: [baseMark("us-tx")], thinned: true), isFromCache: true))
        #expect(repository.snapshot?.totalXp == 400)

        // The server's record arrives first. The cached one stays on screen; "the server has
        // answered" is not said yet, because the phone's copy of the payments may be short.
        #expect(!repository.receive(recordData: recordData(totalXp: 500, marks: [baseMark("us-tx")], thinned: true), isFromCache: false))
        #expect(repository.snapshot?.totalXp == 400)
        #expect(!repository.hasReceivedServerSnapshot)

        payments.set(.confirmed, [oldGrant])
        #expect(repository.snapshot?.totalXp == 500)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx"), baseMark("us-old")])
        #expect(repository.hasReceivedServerSnapshot)
    }

    /// The shown XP, as the profile works it out, through every step of the worst case: this phone
    /// still counts a row for a plate that the account's other phone was paid for long ago. The
    /// server's thinned record already holds that award and its mark is only in a payment document.
    /// A short list would show the new total PLUS the row and drop by 10 when the payments arrive.
    @Test func theShownXpNeverDropsWhileAThinnedRecordWaitsForSlowPayments() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        let secondPhoneRow = XpLedgerEvent(
            userId: me, sessionId: trip, gameInstanceId: game, sourceEventId: "event-of-this-phone",
            sourceEventType: "test", itemId: "us-old", grantKind: .finalDiscoveryAward, status: .final,
            xpDelta: 10, reasonCode: .soloNewDiscovery, xpUniquenessKey: UUID().uuidString
        )
        func shownXp() -> Int {
            ProgressionDisplayTotalsResolver.resolve(
                userId: me, ledgerEvents: [secondPhoneRow], serverSnapshot: repository.snapshot,
                verifiedGrantSum: nil, hasReceivedGrantSnapshot: false
            ).displayedTotalXp
        }
        var seen: [Int] = [shownXp()]
        func step(_ change: () -> Void) {
            change()
            seen.append(shownXp())
        }

        // The phone's own copy from before the other phone was paid: 400, plus its own row.
        step { payments.set(.fromCache, []) }
        step { repository.receive(recordData: recordData(totalXp: 400, marks: [], thinned: false), isFromCache: true) }
        // Online. The server's record is thinned and holds the award (410); the payments are slow.
        step { repository.receive(recordData: recordData(totalXp: 410, marks: [], thinned: true), isFromCache: false) }
        // The payment listen even fails and is tried again (still "loading").
        step { payments.set(.loading) }
        step { repository.receive(recordData: recordData(totalXp: 410, marks: [], updatedAt: t0.addingTimeInterval(1), thinned: true), isFromCache: false) }
        // The payments arrive: the record goes out complete and the row retires in the same step.
        step { payments.set(.confirmed, [self.oldGrant]) }

        #expect(seen == [10, 10, 410, 410, 410, 410, 410])
        #expect(zip(seen, seen.dropFirst()).allSatisfy { $0 <= $1 }, "the shown XP went down: \(seen)")
        #expect(repository.hasReceivedServerSnapshot)
    }

    @Test func withARecordOnScreenAShortListNeverGoesOutHoweverSlowThePaymentsAre() async {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.fromCache, [])
        repository.receive(recordData: recordData(totalXp: 400, marks: [baseMark("us-old")], thinned: false), isFromCache: true)

        #expect(!repository.receive(recordData: recordData(totalXp: 410, marks: [], thinned: true), isFromCache: false))
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(repository.snapshot?.totalXp == 400)
        #expect(!repository.hasReceivedServerSnapshot)

        // A second server record in that time waits as well.
        #expect(!repository.receive(recordData: recordData(totalXp: 420, marks: [], thinned: true), isFromCache: false))
        #expect(repository.snapshot?.totalXp == 400)

        payments.set(.confirmed, [])
        #expect(repository.snapshot?.totalXp == 420)
        // The mark the first record held is still known, although no payment document brought it.
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-old")])
        #expect(repository.hasReceivedServerSnapshot)
    }

    /// The record is thinned for the first time while the payment listen is down for good. The
    /// mark the phone already had from the record must not be lost.
    @Test func aMarkTheRecordOnceHeldStaysKnownWhenTheRecordIsThinnedWithoutPayments() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.confirmed, [])
        repository.receive(recordData: recordData(totalXp: 400, marks: [baseMark("us-old"), "game_ended|v1|me|g"], thinned: false), isFromCache: false)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-old"), "game_ended|v1|me|g"])

        payments.set(.unavailable)
        #expect(repository.receive(
            recordData: recordData(totalXp: 410, marks: [baseMark("us-new"), "game_ended|v1|me|g"], thinned: true),
            isFromCache: false
        ))
        #expect(repository.snapshot?.totalXp == 410)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-old"), baseMark("us-new"), "game_ended|v1|me|g"])
    }

    @Test func aPaymentNewerThanTheRecordIsLeftOutUntilTheRecordHoldsIt() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        let newPayment = grant(baseMark("us-new"), at: t0.addingTimeInterval(5))
        payments.set(.confirmed, [oldGrant, newPayment])

        // The payment listener is ahead: the record of `t0` does not hold that XP yet.
        repository.receive(recordData: recordData(totalXp: 500, marks: [], updatedAt: t0, thinned: true), isFromCache: false)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-old")])

        // The record that contains it arrives (the server wrote both in one transaction).
        repository.receive(
            recordData: recordData(totalXp: 510, marks: [baseMark("us-new")], updatedAt: t0.addingTimeInterval(5), thinned: true),
            isFromCache: false
        )
        #expect(repository.snapshot?.totalXp == 510)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-old"), baseMark("us-new")])
    }

    @Test func aPaymentThatArrivesLaterIsAddedToARecordAlreadyShown() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.confirmed, [])
        repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx")])
        payments.set(.confirmed, [oldGrant])
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx"), baseMark("us-old")])
    }

    @Test func aPaymentListenThatFailsInMidSessionNeitherShortensTheListNorLosesARecord() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.confirmed, [oldGrant])
        repository.receive(recordData: recordData(totalXp: 500, marks: [baseMark("us-tx")], thinned: true), isFromCache: false)
        let complete: Set<String> = [baseMark("us-tx"), baseMark("us-old")]
        #expect(repository.snapshot?.appliedProgressionScopeKeys == complete)

        // The listen fails and is tried again: `XpGrantRemoteRepository` empties its list and says
        // "loading". The shown record keeps its marks; a new record waits behind it.
        payments.set(.loading)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == complete)
        #expect(!repository.receive(
            recordData: recordData(totalXp: 525, marks: [baseMark("us-tx")], updatedAt: t0.addingTimeInterval(60), thinned: true),
            isFromCache: false
        ))
        #expect(repository.snapshot?.totalXp == 500)

        // The tries are used up: the record goes out with the marks already known.
        payments.set(.unavailable)
        #expect(repository.snapshot?.totalXp == 525)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == complete)

        // A later start of the listen brings the documents back.
        payments.set(.confirmed, [oldGrant])
        #expect(repository.snapshot?.appliedProgressionScopeKeys == complete)
    }

    /// Going offline while a server record waits: the phone's own copy of the same record goes
    /// out (the payments of the phone's own copy are enough for it). The server flag waits for
    /// the next answer of the server.
    @Test func aCachedCopyThatReplacesAWaitingServerRecordGoesOutWithoutTheServerFlag() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.fromCache, [oldGrant])
        repository.receive(recordData: recordData(totalXp: 400, marks: [], thinned: true), isFromCache: true)
        #expect(!repository.receive(recordData: recordData(totalXp: 500, marks: [], thinned: true), isFromCache: false))

        #expect(repository.receive(recordData: recordData(totalXp: 500, marks: [], thinned: true), isFromCache: true))
        #expect(repository.snapshot?.totalXp == 500)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-old")])
        #expect(!repository.hasReceivedServerSnapshot)

        payments.set(.confirmed, [oldGrant])
        #expect(!repository.hasReceivedServerSnapshot, "a cached record never raises the server flag")
        repository.receive(recordData: recordData(totalXp: 500, marks: [], thinned: true), isFromCache: false)
        #expect(repository.hasReceivedServerSnapshot)
    }

    @Test func theDataIsPublishedBeforeEitherFlag() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        var seenAtInitialFlag: Set<String>?
        var seenAtServerFlag: Set<String>?
        var cancellables: Set<AnyCancellable> = []
        // `@Published` emits in willSet: the flag is not set yet, the data must already be.
        repository.$hasReceivedInitialSnapshot.dropFirst().filter { $0 }.sink { _ in
            seenAtInitialFlag = repository.snapshot?.appliedProgressionScopeKeys
        }.store(in: &cancellables)
        repository.$hasReceivedServerSnapshot.dropFirst().filter { $0 }.sink { _ in
            seenAtServerFlag = repository.snapshot?.appliedProgressionScopeKeys
        }.store(in: &cancellables)

        repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false)
        #expect(seenAtInitialFlag == nil)
        payments.set(.confirmed, [oldGrant])
        let complete: Set<String> = [baseMark("us-tx"), baseMark("us-old")]
        #expect(seenAtInitialFlag == complete)
        #expect(seenAtServerFlag == complete)
    }

    @Test func aStopDropsAWaitingRecordAndTheNextPlayerStartsWithNothingOfThisOne() {
        let payments = FakePaymentDocuments()
        let repository = makeRepository(payments: payments)
        payments.set(.confirmed, [oldGrant])
        repository.receive(recordData: recordData(marks: [baseMark("us-mine")], thinned: true), isFromCache: false)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-mine"), baseMark("us-old")])

        // A second record waits; the player signs out.
        payments.set(.loading)
        #expect(!repository.receive(recordData: recordData(totalXp: 900, marks: [], thinned: true), isFromCache: false))
        repository.stopListening()
        #expect(repository.snapshot == nil)
        #expect(!repository.hasReceivedInitialSnapshot)
        #expect(!repository.isWaitingForPaymentDocuments)
        // The payments of the player who left arrive late: nothing is published for anybody.
        payments.set(.confirmed, [oldGrant])
        #expect(repository.snapshot == nil)

        // Another player on this phone: none of the first player's marks.
        payments.userId = "other"
        repository.startListening(userId: "other")
        payments.set(.confirmed, [])
        repository.receive(recordData: recordData(totalXp: 30, marks: [], thinned: true), isFromCache: false)
        #expect(repository.snapshot?.totalXp == 30)
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [])
    }

    @Test func paymentDocumentsOfAnotherPlayerAreNeverUsed() {
        let payments = FakePaymentDocuments()
        payments.userId = "someone-else"
        let repository = makeRepository(payments: payments)
        payments.set(.confirmed, [oldGrant])
        #expect(repository.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false))
        #expect(repository.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx")])
    }
}

// MARK: - The two real repositories together

@MainActor
struct PaymentDocumentsSourceTests {

    @MainActor
    private final class Recorder<Snapshot> {
        private(set) var attachCount = 0
        var handler: ((Snapshot?, Error?) -> Void)?
        func attach(_ userId: String, _ onEvent: @escaping (Snapshot?, Error?) -> Void) -> ListenerRegistration {
            attachCount += 1
            handler = onEvent
            return InertRegistration()
        }
        /// The server refuses (a token that is not there yet): a rebind can help.
        func fail() {
            handler?(nil, NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.permissionDenied.rawValue))
        }
        /// The phone itself refuses because nobody is signed in: no rebind can help.
        func refuseForNoSignIn() {
            handler?(nil, NoSignInRequestSkipped())
        }
    }

    /// A sleep that returns when the test says so (the rebind after a listen error).
    @MainActor
    private final class ManualClock {
        private var waiters: [CheckedContinuation<Void, Never>] = []
        var pending: Int { waiters.count }
        func sleep(_ seconds: TimeInterval) async { await withCheckedContinuation { waiters.append($0) } }
        func fire() { if !waiters.isEmpty { waiters.removeFirst().resume() } }
    }

    private func settle(until done: () -> Bool = { false }) async {
        for _ in 0..<50 {
            if done() { return }
            await Task.yield()
        }
    }

    private let oldGrant = grant(baseMark("us-old"), at: t0.addingTimeInterval(-86_400 * 60))

    @Test func theAppsOwnTwoRepositoriesAreWiredTogether() {
        // Without this line of the shared instance the whole feature is off in the app.
        _ = UserProgressionRepository.shared
        #expect(XpGrantRemoteRepository.shared.onPaymentDocumentsChanged != nil)
    }

    @Test func theStatesOfTheRealPaymentRepository() async {
        let recorder = Recorder<QuerySnapshot>()
        let clock = ManualClock()
        let repository = XpGrantRemoteRepository(
            attach: { recorder.attach($0, $1) },
            rebindScheduler: ListenerRebindScheduler(delays: [1], sleep: { _ in await clock.sleep(1) })
        )
        var states: [PaymentDocuments.State] = []
        repository.onPaymentDocumentsChanged = { states.append(repository.paymentDocuments(for: me).state) }

        // Not asked for anybody yet.
        #expect(repository.paymentDocuments(for: me) == .unavailable)

        // Asked: loading, and the hook says so AFTER the listen is attached.
        repository.startListening(userId: me)
        #expect(states.last == .loading)
        #expect(repository.paymentDocuments(for: me) == PaymentDocuments(state: .loading, grants: []))
        #expect(repository.paymentDocuments(for: "someone-else") == .unavailable)
        #expect(repository.paymentDocuments(for: "") == .unavailable)

        // The phone's own copy, then the server's answer.
        repository.receive(grants: [oldGrant], isFromCache: true)
        #expect(states.last == .fromCache)
        #expect(repository.paymentDocuments(for: me) == PaymentDocuments(state: .fromCache, grants: [oldGrant]))
        repository.receive(grants: [oldGrant], isFromCache: false)
        #expect(states.last == .confirmed)
        // A later event from the phone's own copy does not take the confirmation back.
        repository.receive(grants: [oldGrant], isFromCache: true)
        #expect(repository.paymentDocuments(for: me).state == .confirmed)

        // The listen fails and a rebind is on its way: still "loading", with nothing in hand.
        let before = states.count
        recorder.fail()
        await settle { states.count > before }
        #expect(states.last == .loading)
        #expect(repository.paymentDocuments(for: me) == PaymentDocuments(state: .loading, grants: []))

        // The rebind asks again.
        await settle { clock.pending == 1 }
        clock.fire()
        await settle { recorder.attachCount == 2 }
        #expect(recorder.attachCount == 2)
        #expect(repository.paymentDocuments(for: me).state == .loading)

        // It fails again and the tries are used up: now they will not come.
        recorder.fail()
        await settle { states.last == .unavailable }
        #expect(states.last == .unavailable)
        #expect(repository.paymentDocuments(for: me) == .unavailable)

        repository.stopListening()
        #expect(repository.paymentDocuments(for: me) == .unavailable)
    }

    /// Nobody is signed in: the phone refuses the listen itself, and trying again cannot help. The
    /// record of the phone's own copy must then be shown at once, not after the last try.
    @Test func aListenThePhoneRefusesForNoSignInIsUnavailableAtOnce() async {
        let recorder = Recorder<QuerySnapshot>()
        let clock = ManualClock()
        let repository = XpGrantRemoteRepository(
            attach: { recorder.attach($0, $1) },
            rebindScheduler: ListenerRebindScheduler(delays: [1, 2, 4], sleep: { _ in await clock.sleep(1) })
        )
        var states: [PaymentDocuments.State] = []
        repository.onPaymentDocumentsChanged = { states.append(repository.paymentDocuments(for: me).state) }
        repository.startListening(userId: me)
        #expect(states.last == .loading)

        recorder.refuseForNoSignIn()
        await settle { states.last == .unavailable }
        #expect(states.last == .unavailable)
        repository.stopListening()
    }

    /// Both real repositories at a sign-in boundary: the payment listen is refused once (the token
    /// is not there yet) and is tried again a second later. The ONE record document arrives in
    /// between, before the many payments.
    @Test func aRecordThatArrivesWhileThePaymentListenIsTriedAgainWaitsForThePayments() async {
        let paymentRecorder = Recorder<QuerySnapshot>()
        let clock = ManualClock()
        let payments = XpGrantRemoteRepository(
            attach: { paymentRecorder.attach($0, $1) },
            rebindScheduler: ListenerRebindScheduler(delays: [1], sleep: { _ in await clock.sleep(1) })
        )
        let records = UserProgressionRepository(
            attach: { _, _ in InertRegistration() },
            rebindScheduler: ListenerRebindScheduler(sleep: { _ in }),
            payments: payments
        )
        records.startListening(userId: me)
        payments.startListening(userId: me)

        // A record is already waiting when the payment listen fails: it must not go out short.
        #expect(!records.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false))
        paymentRecorder.fail()
        await settle { clock.pending == 1 }
        #expect(payments.paymentDocuments(for: me).state == .loading)
        #expect(records.snapshot == nil)
        #expect(!records.hasReceivedInitialSnapshot)
        #expect(!records.hasReceivedServerSnapshot)

        // Another record arrives before the rebind: it waits too.
        #expect(!records.receive(recordData: recordData(totalXp: 510, marks: [baseMark("us-tx")], thinned: true), isFromCache: false))

        clock.fire()
        await settle { paymentRecorder.attachCount == 2 }
        #expect(records.snapshot == nil)

        // The payments arrive: the hook of the real repository lets the record out, complete.
        payments.receive(grants: [oldGrant], isFromCache: false)
        #expect(records.snapshot?.totalXp == 510)
        #expect(records.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx"), baseMark("us-old")])
        #expect(records.hasReceivedInitialSnapshot)
        #expect(records.hasReceivedServerSnapshot)

        // A payment that arrives later is added through the same hook.
        let later = grant(baseMark("us-later"), at: t0.addingTimeInterval(-10))
        payments.receive(grants: [oldGrant, later], isFromCache: false)
        #expect(records.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx"), baseMark("us-old"), baseMark("us-later")])

        records.stopListening()
        payments.stopListening()
    }

    /// The tries are used up while a record waits: it goes out with what is known.
    @Test func aWaitingRecordGoesOutWhenTheLastTryOfThePaymentListenFails() async {
        let paymentRecorder = Recorder<QuerySnapshot>()
        let payments = XpGrantRemoteRepository(
            attach: { paymentRecorder.attach($0, $1) },
            rebindScheduler: ListenerRebindScheduler(delays: [], sleep: { _ in })
        )
        let records = UserProgressionRepository(
            attach: { _, _ in InertRegistration() },
            rebindScheduler: ListenerRebindScheduler(sleep: { _ in }),
            payments: payments
        )
        records.startListening(userId: me)
        payments.startListening(userId: me)
        #expect(!records.receive(recordData: recordData(marks: [baseMark("us-tx")], thinned: true), isFromCache: false))

        paymentRecorder.fail()
        await settle { records.snapshot != nil }
        #expect(records.snapshot?.appliedProgressionScopeKeys == [baseMark("us-tx")])
        #expect(records.hasReceivedServerSnapshot)

        records.stopListening()
        payments.stopListening()
    }
}
