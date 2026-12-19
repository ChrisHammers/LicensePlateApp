//
//  AgeGateStoreTests.swift
//  LicensePlateAppTests
//
//  COPPA F-6 (FR-27, flow-scoped rework): age-gate store, derivation, flow-bound
//  declaration lifecycle, profile-write policy, and the age screen view model's
//  minimization contract — including the two owner-reported incident regressions.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct AgeGateStoreTests {

    private func makeStore(suite: String = "AgeGateStoreTests-\(UUID().uuidString)") -> (AgeGateStore, UserDefaults) {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (AgeGateStore(defaults: defaults), defaults)
    }

    // MARK: - Derivation (FR-55 v3.7: month + year, exact boundary)

    /// The full boundary matrix around the 13th birthday, for the SRS's worked example:
    /// born 2014-03 ⇒ 13th birthday in March 2027. The birthday month ITSELF classifies
    /// `.under13` — the day is never asked for, so that person may be 12 or 13, and the
    /// ambiguity resolves protectively. Do not "simplify" the equal-month case.
    @Test func theThirteenthBirthdayBoundaryMatrix() {
        // Strictly before the birthday month — still 12, child.
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2014, currentMonth: 2, currentYear: 2027) == .under13)
        // THE BIRTHDAY MONTH — ambiguous (12 or 13), fails closed to child.
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2014, currentMonth: 3, currentYear: 2027) == .under13)
        // Strictly after — unambiguously 13, adult side.
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2014, currentMonth: 4, currentYear: 2027) == .teenAdult)
        // Year boundaries around the same birth date.
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2014, currentMonth: 12, currentYear: 2026) == .under13)
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2014, currentMonth: 1, currentYear: 2028) == .teenAdult)
        // December birthday crossing a year boundary: born 2013-12 ⇒ marker 202612.
        #expect(AgeGateStore.category(forBirthMonth: 12, birthYear: 2013, currentMonth: 12, currentYear: 2026) == .under13)
        #expect(AgeGateStore.category(forBirthMonth: 12, birthYear: 2013, currentMonth: 1, currentYear: 2027) == .teenAdult)
        // Far sides, unambiguous in both directions.
        #expect(AgeGateStore.category(forBirthMonth: 6, birthYear: 1990, currentMonth: 8, currentYear: 2026) == .teenAdult)
        #expect(AgeGateStore.category(forBirthMonth: 6, birthYear: 2020, currentMonth: 8, currentYear: 2026) == .under13)
    }

    /// FR-110(a): the marker is the 13th-birthday year-month as one comparable integer,
    /// and it agrees with the classifier's boundary by construction (BOUNDARY SYMMETRY —
    /// AGEOUT detection is `marker < currentYearMonth`, strict, so the birthday month is
    /// protected at both ends).
    @Test func theAgeOutMarkerMatchesTheWorkedExample() {
        #expect(AgeGateStore.ageOutYearMonth(forBirthMonth: 3, birthYear: 2014) == 202703)
        #expect(AgeGateStore.ageOutYearMonth(forBirthMonth: 12, birthYear: 2013) == 202612)
        // Reversibility (deliberate, load-bearing for FR-117): subtract 1300.
        #expect(202703 - 1300 == 201403)
    }

    // MARK: - Persistence

    @Test func startsUnresolved() {
        let (store, _) = makeStore()
        #expect(store.isResolved == false)
        #expect(store.category == nil)
        #expect(store.answeredAt == nil)
        #expect(store.hasPendingChildDeclaration == false)
        #expect(store.pendingDeclarationUserIds.isEmpty)
    }

    @Test func recordAnswerPersistsCategoryAndTimestampOnly() {
        let (store, defaults) = makeStore()
        let answeredAt = Date(timeIntervalSince1970: 1_700_000_000)
        store.recordAnswer(.teenAdult, at: answeredAt)

        #expect(store.isResolved == true)
        #expect(store.category == .teenAdult)
        #expect(store.answeredAt == answeredAt)
        #expect(store.hasPendingChildDeclaration == false)

        // D-3: nothing beyond the derived category / timestamp / declaration
        // bookkeeping is persisted — in particular, no birth year.
        let ageGateKeys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("ageGate.") }
        #expect(Set(ageGateKeys).isSubset(of: [
            AgeGateStoreKeys.category,
            AgeGateStoreKeys.answeredAt,
            AgeGateStoreKeys.pendingChildDeclaration,
            AgeGateStoreKeys.pendingDeclarationUserIds,
            AgeGateStoreKeys.declaredChildUserIds,
            // FR-60(c): uids retired because the account behind them is gone server-side.
            // Uid bookkeeping like the two above it — still no birth year, still nothing
            // about the answer beyond the derived category.
            AgeGateStoreKeys.detachedIdentityUserIds,
        ]))
    }

    @Test func under13AnswerMarksDeclarationPending() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)
        #expect(store.category == .under13)
        #expect(store.hasPendingChildDeclaration == true)
        #expect(store.pendingDeclarationUserIds.isEmpty)
    }

    @Test func under13AnswerIsProtectiveDirectionOnly() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)
        store.recordAnswer(.teenAdult)
        #expect(store.category == .under13)
    }

    // MARK: - Flow binding (declaration can only target the flow-created uid)

    @Test func bindThenSendClearsThatUidsHoldAndRecordsIt() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)
        store.bindPendingDeclaration(toUserId: "uid-flow-1")
        #expect(store.pendingDeclarationUserIds == ["uid-flow-1"])
        #expect(store.isPendingDeclaration(userId: "uid-flow-1") == true)

        store.markChildDeclarationSent(userId: "uid-flow-1")
        // The uid's own obligation is discharged...
        #expect(store.isPendingDeclaration(userId: "uid-flow-1") == false)
        #expect(store.pendingDeclarationUserIds.isEmpty)
        #expect(store.hasOutstandingChildDeclaration == false)
        // ...but the EPOCH's answer is NOT spent: any further uid this same flow
        // provisions must be declared too (the second-uid defect).
        #expect(store.hasPendingChildDeclaration == true)
        #expect(store.isDeclaredChildUserId("uid-flow-1") == true)
        #expect(store.isDeclaredChildUserId("uid-other") == false)
        #expect(store.isDeclaredChildUserId(nil) == false)
    }

    @Test func bindIsNoOpWithoutAnUnder13Answer() {
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult)
        store.bindPendingDeclaration(toUserId: "uid-x")
        #expect(store.pendingDeclarationUserIds.isEmpty)
    }

    /// The obligation is a SET: a second uid provisioned inside one epoch binds too,
    /// and binding it must not release the first uid's hold.
    @Test func everyUidProvisionedInOneEpochIsBound() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)
        store.bindPendingDeclaration(toUserId: "uid-guest")
        store.bindPendingDeclaration(toUserId: "uid-registered")

        #expect(store.pendingDeclarationUserIds == ["uid-guest", "uid-registered"])
        store.markChildDeclarationSent(userId: "uid-registered")
        #expect(store.isPendingDeclaration(userId: "uid-guest") == true)
        #expect(store.hasOutstandingChildDeclaration == true)
    }

    // MARK: - Incident regressions (owner device, 2026-08-11)

    /// Incident 1: an existing signed-in captain answered a startup gate under-13 and
    /// the stored answer declared their account a child. The rework makes this
    /// structurally impossible: the profile-write policy takes only the FLOW-BOUND uid
    /// (never the category/answer), so an unbound stale answer can neither hold nor
    /// declare any pre-existing signed-in account.
    @Test func incident1Regression_staleUnder13AnswerNeverHoldsOrTargetsExistingAccount() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13) // stale, unbound answer sitting on the device

        // No flow bound a uid, so NO account's profile write is held — captain included.
        #expect(store.pendingDeclarationUserIds.isEmpty)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "captain-uid",
            pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == false)

        // And the hold can only ever match the uid a flow explicitly bound.
        store.bindPendingDeclaration(toUserId: "uid-flow-child")
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "captain-uid",
            pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == false)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "uid-flow-child",
            pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == true)
    }

    /// Incident 2: after sign-out → new signup, the device-persisted answer silently
    /// carried over and declared the NEW uid a child. Sign-out clears the answer, so
    /// the next registration flow asks fresh; the declared-uid history persists.
    @Test func incident2Regression_clearAnswerResetsFlowStateButKeepsDeclaredHistory() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)
        store.bindPendingDeclaration(toUserId: "uid-old-child")
        store.markChildDeclarationSent(userId: "uid-old-child")
        store.recordAnswer(.under13) // a later stale answer, mid-flow

        store.clearAnswer()

        #expect(store.isResolved == false)
        #expect(store.category == nil)
        #expect(store.answeredAt == nil)
        #expect(store.hasPendingChildDeclaration == false)
        #expect(store.pendingDeclarationUserIds.isEmpty)
        // Uid-bound protective history survives (F-7 ratchet consumes it).
        #expect(store.isDeclaredChildUserId("uid-old-child") == true)
    }

    /// Sign-out ends the epoch, but an UNDELIVERED declaration is a promise about one
    /// specific account and outlives it — otherwise that account's next profile write
    /// would sail through as an adult with no child evidence anywhere.
    @Test func clearAnswerKeepsUndeliveredDeclarationObligations() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)
        store.bindPendingDeclaration(toUserId: "uid-undelivered")

        store.clearAnswer()

        #expect(store.isResolved == false)
        #expect(store.isPendingDeclaration(userId: "uid-undelivered") == true)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "uid-undelivered",
            pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == true)
    }

    /// Pure pins for `GuestProvisioningPolicy`: no NEW anonymous uid without an epoch
    /// answer; ask-sites gate only unprovisioned identities; signed-in sessions never
    /// gate. (The full option-B rebirth narrative lives in
    /// `ChildRestrictedModeServiceTests.signOutRebirth_producesRestrictedGuestNotPrompt`;
    /// the FR-60 under-13 half is `FR60ProvisioningPolicyTests`.)
    @Test func guestProvisioningPolicyMatrix() {
        let (store, _) = makeStore()

        store.recordAnswer(.teenAdult)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: store.category) == true)

        store.clearAnswer()
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: store.category) == false)
        #expect(GuestProvisioningPolicy.requiresAgeGate(
            hasFirebaseUid: false, isResolved: store.isResolved
        ) == true)
        #expect(GuestProvisioningPolicy.requiresAgeGate(
            hasFirebaseUid: true, isResolved: store.isResolved
        ) == false)

        // FR-60(a): an under-13 answer records the epoch's obligation but NO LONGER
        // provisions. Share-code entry is the only caller that may (FR-60(b)).
        store.recordAnswer(.under13)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: store.category) == false)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: store.category, isConsentSeekingRedemption: true
        ) == true)
        #expect(store.hasPendingChildDeclaration == true)
    }

    // MARK: - Profile-write policy

    @Test func profileWriteHeldOnlyForBoundUids() {
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "uid-1", pendingDeclarationUserIds: []
        ) == false)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: nil, pendingDeclarationUserIds: ["uid-1"]
        ) == false)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "uid-2", pendingDeclarationUserIds: ["uid-1"]
        ) == false)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "uid-1", pendingDeclarationUserIds: ["uid-1"]
        ) == true)
        // Every bound uid is held, not just one.
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: "uid-2", pendingDeclarationUserIds: ["uid-1", "uid-2"]
        ) == true)
    }

    /// GAP 1(a): the prefs writers share the profile write's hold, so none of them can
    /// be the creator of a flagless `users/{uid}`.
    @Test func everyUserDocWriterHonorsTheSameHold() {
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: "uid-child", pendingDeclarationUserIds: ["uid-child"]
        ) == true)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: "uid-adult", pendingDeclarationUserIds: ["uid-child"]
        ) == false)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: "uid-adult", pendingDeclarationUserIds: []
        ) == false)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: nil, pendingDeclarationUserIds: ["uid-child"]
        ) == false)
    }

    /// FR-19 provenance gate: only a fresh SERVER snapshot may resolve the projection.
    @Test func onlyServerResolvedSnapshotsMayIngestTheChildFlag() {
        #expect(ChildFlagIngestPolicy.mayIngest(isFromCache: false, hasPendingWrites: false) == true)
        #expect(ChildFlagIngestPolicy.mayIngest(isFromCache: true, hasPendingWrites: false) == false)
        #expect(ChildFlagIngestPolicy.mayIngest(isFromCache: false, hasPendingWrites: true) == false)
        #expect(ChildFlagIngestPolicy.mayIngest(isFromCache: true, hasPendingWrites: true) == false)
    }

    // MARK: - View model (SRS §12: shown/completed only, never the answer)

    @Test func viewModelDerivesAndRecordsWithoutLoggingTheAnswer() {
        let (store, defaults) = makeStore()
        let spy = AnalyticsSpy()
        let vm = AgeGateViewModel(
            source: .launch, store: store, analytics: spy,
            currentYear: 2026, currentMonth: 8
        )

        vm.recordShown()
        vm.recordShown()
        vm.selectedBirthYear = 2014
        vm.selectedBirthMonth = 3
        vm.selectedHomeCountry = .country(.unitedStates)
        vm.selectedHomeRegionId = "us-tx"
        #expect(vm.submit() == true)

        #expect(store.category == .under13)
        #expect(store.hasPendingChildDeclaration == true)
        // SRS L110: the home place chosen with the answer is kept beside it.
        #expect(store.homeRegionId == "us-tx")
        // FR-110(a): the under-13 answer captured the marker at the one moment the
        // inputs existed.
        #expect(store.ageOutYearMonth == 202703)

        // Exactly one shown + one completed; parameters carry the source only —
        // never the answer, the year, or the month.
        #expect(spy.events.count == 2)
        #expect(spy.events[0].name == "age_gate_shown")
        #expect(spy.events[1].name == "age_gate_completed")
        for event in spy.events {
            let values = (event.parameters ?? [:]).values.map { "\($0)" }
            #expect(!values.contains("2014"))
            #expect(!values.contains("3"))
            #expect(!values.contains("under13"))
            #expect(!values.contains("teen_adult"))
            // SRS L110: nor the home place.
            #expect(!values.contains("us-tx"))
            #expect(!values.contains { $0.localizedCaseInsensitiveContains("texas") })
        }
        // Minimization: no raw birth month/year key in the persisted store — only the
        // category, timestamp, declaration flag, the FR-110 marker and the home place.
        let persistedKeys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("ageGate.") }
        #expect(Set(persistedKeys).isSubset(of: [
            AgeGateStoreKeys.category,
            AgeGateStoreKeys.answeredAt,
            AgeGateStoreKeys.pendingChildDeclaration,
            AgeGateStoreKeys.ageOutYearMonth,
            AgeGateStoreKeys.homeRegionId,
        ]))
    }

    /// A teen/adult answer records NO marker — the marker exists solely to detect a
    /// declared child's age-out, and an adult epoch has nothing to age out of.
    @Test func aTeenAdultAnswerPersistsNoAgeOutMarker() {
        let (store, _) = makeStore()
        let vm = AgeGateViewModel(
            source: .launch, store: store, analytics: AnalyticsSpy(),
            currentYear: 2026, currentMonth: 8
        )
        vm.selectedBirthYear = 1990
        vm.selectedBirthMonth = 6
        vm.selectedHomeCountry = .elsewhere
        #expect(vm.submit() == true)
        #expect(store.category == .teenAdult)
        #expect(store.ageOutYearMonth == nil)
    }

    /// FR-110(a): the marker is device-scoped PROTECTION state — it survives
    /// `clearAnswer()` (sign-out, deletion) and a manager correction, like the ratchet
    /// and the declared-uid history, because its inputs are discarded and can never be
    /// backfilled. And a marker-less under-13 re-assert (FR-26 recovery has no birth
    /// data) must not erase it.
    @Test func theAgeOutMarkerSurvivesClearsAndMarkerlessReasserts() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13, ageOutYearMonth: 202703)
        #expect(store.ageOutYearMonth == 202703)

        store.clearAnswer()
        #expect(store.category == nil)
        #expect(store.ageOutYearMonth == 202703)

        // FR-26 re-assert, no birth data in hand: category returns, marker untouched.
        store.recordAnswer(.under13)
        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 202703)

        store.clearUnder13AnswerAfterCorrection()
        #expect(store.ageOutYearMonth == 202703)
    }

    /// Month, year and — SRS L110 — the home place: a country, and its state or province
    /// unless the player lives somewhere else.
    @Test func viewModelRequiresEverySelection() {
        let (store, _) = makeStore()
        let spy = AnalyticsSpy()
        let vm = AgeGateViewModel(
            source: .registration, store: store, analytics: spy,
            currentYear: 2026, currentMonth: 8
        )
        #expect(vm.canContinue == false)
        #expect(vm.submit() == false)
        vm.selectedBirthYear = 2014
        #expect(vm.canContinue == false)
        #expect(vm.submit() == false)
        vm.selectedBirthMonth = 3
        #expect(vm.canContinue == false)
        #expect(vm.submit() == false)
        vm.selectedHomeCountry = .country(.canada)
        #expect(vm.canContinue == false)
        #expect(vm.submit() == false)
        vm.selectedHomeRegionId = "ca-qc"
        #expect(vm.canContinue == true)
        #expect(store.isResolved == false)
    }
}

@MainActor
private final class AnalyticsSpy: AnalyticsLogging {
    var events: [AnalyticsService.Event] = []

    func log(_ event: AnalyticsService.Event) {
        events.append(event)
    }

    func setUserProperty(_ value: String?, forName name: String) {}
}
