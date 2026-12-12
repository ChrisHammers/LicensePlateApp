//
//  UnsyncedPlayGuardTests.swift
//  LicensePlateAppTests
//
//  §3.1.1 item 26 (OD-17; owner ruling 2026-10-06 — warn and allow, never block): every
//  deliberate action that signs a registered adult out on this device asks the guard first.
//  Unsynced play → the warning, "Wait for sync" flushes and stays signed in, "Sign out
//  anyway" proceeds; a clean queue proceeds with no dialog.
//
//  Device-pass only (no unit seam without a live Functions callable): the guardian's
//  "Move anyway" path and its sign_out_anyway event (T3), and an adult transfer-code redeem.
//

import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

/// Records the guard's two side effects.
@MainActor
private final class QueueSpy {
    var sessionIds: [String]
    var readError: Error?
    private(set) var readCount = 0
    private(set) var syncNowCount = 0

    init(sessionIds: [String] = [], readError: Error? = nil) {
        self.sessionIds = sessionIds
        self.readError = readError
    }

    var access: UnsyncedPlayQueueAccess {
        UnsyncedPlayQueueAccess(
            nonTerminalGameplaySessionIds: { [self] in
                readCount += 1
                if let readError { throw readError }
                return sessionIds
            },
            syncNow: { [self] in syncNowCount += 1 }
        )
    }
}

private struct QueueReadFailed: Error {}

@MainActor
private func choiceEvents(
    _ analytics: MockAnalyticsService
) -> [(surface: String, choice: String)] {
    analytics.loggedEvents.compactMap { event in
        if case .unsyncedPlayWarningChoice(let surface, let choice) = event {
            return (surface, choice)
        }
        return nil
    }
}

// MARK: - Pure decision

@MainActor
struct UnsyncedPlayGuardDecisionTests {

    @Test func cleanQueueProceeds() {
        #expect(UnsyncedPlayGuard.decision(nonTerminalSessionIds: []) == .proceed)
    }

    @Test func anyNonTerminalRowConfirmsWithTheSessionCount() {
        #expect(UnsyncedPlayGuard.decision(nonTerminalSessionIds: ["s1"]) == .confirm(sessionCount: 1))
        #expect(UnsyncedPlayGuard.decision(nonTerminalSessionIds: ["s1", "s2", "s3"]) == .confirm(sessionCount: 3))
    }

    @Test func sessionCountIsDistinct() {
        #expect(UnsyncedPlayGuard.decision(nonTerminalSessionIds: ["s1", "s1", "s2"]) == .confirm(sessionCount: 2))
    }

    @Test func readingACleanQueueProceeds() {
        #expect(UnsyncedPlayGuard.decision(reading: { [] }) == .proceed)
    }

    @Test func readingADirtyQueueConfirms() {
        #expect(UnsyncedPlayGuard.decision(reading: { ["s1", "s2"] }) == .confirm(sessionCount: 2))
    }

    /// Warn, never silently purge: the warning only costs a tap.
    @Test func anUnreadableQueueConfirms() {
        #expect(UnsyncedPlayGuard.decision(reading: { throw QueueReadFailed() }) == .confirm(sessionCount: 0))
    }
}

// MARK: - What counts as "not uploaded yet" (the real queue)

/// The guard's input is `SyncQueueRepository.nonTerminalGameplaySessionIds()`. These pin which
/// queue rows make the warning appear, on a real in-memory queue: a gameplay row still
/// pending, in flight, or parked as failed (even with its retry time still ahead) warns;
/// a settled row (completed, rejected, cancelled, recovered) and a non-gameplay row do not.
@MainActor
struct UnsyncedPlayQueueStateTests {

    private func makeQueue() throws -> SyncQueueRepository {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [config]
        )
        let repository = SyncQueueRepository()
        repository.setModelContext(ModelContext(container))
        return repository
    }

    private func row(
        _ id: String,
        state: SyncQueueItemState,
        kind: SyncQueueItemKind = .gameplayEvent,
        session: String? = "s1",
        nextRetryAt: Date? = nil
    ) -> SyncQueueItem {
        SyncQueueItem(
            id: id,
            kind: kind,
            state: state,
            attemptCount: 0,
            createdAt: .now,
            updatedAt: .now,
            nextRetryAt: nextRetryAt,
            payloadSessionId: session,
            payloadEventId: "evt-\(id)"
        )
    }

    private func decision(_ queue: SyncQueueRepository) -> UnsyncedPlayGuard.Decision {
        UnsyncedPlayGuard.decision(reading: { try queue.nonTerminalGameplaySessionIds() })
    }

    @Test func anEmptyQueueProceeds() throws {
        let queue = try makeQueue()
        #expect(decision(queue) == .proceed)
    }

    @Test(arguments: [SyncQueueItemState.pending, .inProgress, .failed])
    func aGameplayRowNotYetUploadedWarns(state: SyncQueueItemState) throws {
        let queue = try makeQueue()
        try queue.enqueue(row("r1", state: state))
        #expect(decision(queue) == .confirm(sessionCount: 1))
    }

    /// A row waiting out a backoff (or a policy hold) is exactly the stuck row most likely
    /// to be lost: it must warn even though the next flush would skip it.
    @Test func aFailedRowStillInBackoffWarns() throws {
        let queue = try makeQueue()
        try queue.enqueue(row("r1", state: .failed, nextRetryAt: .now.addingTimeInterval(3600)))
        #expect(decision(queue) == .confirm(sessionCount: 1))
    }

    @Test(arguments: [SyncQueueItemState.completed, .rejected, .cancelled, .recovered])
    func aSettledGameplayRowDoesNotWarn(state: SyncQueueItemState) throws {
        let queue = try makeQueue()
        try queue.enqueue(row("r1", state: state))
        #expect(decision(queue) == .proceed)
    }

    @Test func aPendingProfileRowDoesNotWarn() throws {
        let queue = try makeQueue()
        try queue.enqueue(row("r1", state: .pending, kind: .userProfile, session: nil))
        #expect(decision(queue) == .proceed)
    }

    @Test func sessionsAreCountedOnceEach() throws {
        let queue = try makeQueue()
        try queue.enqueue(row("r1", state: .pending, session: "s1"))
        try queue.enqueue(row("r2", state: .failed, session: "s1"))
        try queue.enqueue(row("r3", state: .inProgress, session: "s2"))
        try queue.enqueue(row("r4", state: .completed, session: "s3"))
        #expect(decision(queue) == .confirm(sessionCount: 2))
    }

    /// A queue with no store behind it cannot be read: warn rather than purge silently.
    @Test func aQueueWithoutAStoreWarns() {
        let queue = SyncQueueRepository()
        #expect(decision(queue) == .confirm(sessionCount: 0))
    }
}

// MARK: - Profile Sign Out

@MainActor
struct ProfileSignOutViewModelTests {

    private struct Harness {
        let viewModel: ProfileSignOutViewModel
        let queue: QueueSpy
        let analytics: MockAnalyticsService
        let signOutCount: () -> Int
    }

    private func makeHarness(sessionIds: [String], signOutError: Error? = nil) -> Harness {
        let queue = QueueSpy(sessionIds: sessionIds)
        let analytics = MockAnalyticsService()
        var signOuts = 0
        let viewModel = ProfileSignOutViewModel(
            signOut: {
                signOuts += 1
                if let signOutError { throw signOutError }
            },
            queue: queue.access,
            analytics: analytics
        )
        return Harness(viewModel: viewModel, queue: queue, analytics: analytics, signOutCount: { signOuts })
    }

    @Test func cleanQueueSignsOutWithNoDialog() async {
        let harness = makeHarness(sessionIds: [])
        await harness.viewModel.requestSignOut()
        #expect(harness.signOutCount() == 1)
        #expect(harness.viewModel.isUnsyncedWarningPresented == false)
        #expect(harness.queue.readCount == 1)
        #expect(harness.queue.syncNowCount == 0)
        #expect(choiceEvents(harness.analytics).isEmpty)
    }

    @Test func unsyncedPlayPresentsTheWarningAndDoesNotSignOut() async {
        let harness = makeHarness(sessionIds: ["s1"])
        await harness.viewModel.requestSignOut()
        #expect(harness.viewModel.isUnsyncedWarningPresented)
        #expect(harness.signOutCount() == 0)
        #expect(harness.queue.syncNowCount == 0)
        #expect(choiceEvents(harness.analytics).isEmpty)
    }

    @Test func waitForSyncFlushesAndStaysSignedIn() async {
        let harness = makeHarness(sessionIds: ["s1"])
        await harness.viewModel.requestSignOut()
        await harness.viewModel.waitForSync()
        #expect(harness.queue.syncNowCount == 1)
        #expect(harness.signOutCount() == 0)
        #expect(harness.viewModel.isUnsyncedWarningPresented == false)
        let events = choiceEvents(harness.analytics)
        #expect(events.count == 1)
        #expect(events.first?.surface == "profile_sign_out")
        #expect(events.first?.choice == "wait_for_sync")
    }

    @Test func signOutAnywaySignsOutWithoutFlushing() async {
        let harness = makeHarness(sessionIds: ["s1"])
        await harness.viewModel.requestSignOut()
        await harness.viewModel.signOutAnyway()
        #expect(harness.signOutCount() == 1)
        #expect(harness.queue.syncNowCount == 0)
        #expect(harness.viewModel.isUnsyncedWarningPresented == false)
        let events = choiceEvents(harness.analytics)
        #expect(events.count == 1)
        #expect(events.first?.choice == "sign_out_anyway")
    }

    /// The queue is read at the tap: a flush that drained it since the last warning lets the
    /// next tap sign straight out.
    @Test func theQueueIsReReadOnEveryTap() async {
        let harness = makeHarness(sessionIds: ["s1"])
        await harness.viewModel.requestSignOut()
        #expect(harness.viewModel.isUnsyncedWarningPresented)
        await harness.viewModel.waitForSync()

        harness.queue.sessionIds = []
        await harness.viewModel.requestSignOut()
        #expect(harness.queue.readCount == 2)
        #expect(harness.signOutCount() == 1)
        #expect(harness.viewModel.isUnsyncedWarningPresented == false)
    }

    @Test func anUnreadableQueueWarnsRatherThanSigningOut() async {
        let queue = QueueSpy(readError: QueueReadFailed())
        var signOuts = 0
        let viewModel = ProfileSignOutViewModel(
            signOut: { signOuts += 1 },
            queue: queue.access,
            analytics: MockAnalyticsService()
        )
        await viewModel.requestSignOut()
        #expect(viewModel.isUnsyncedWarningPresented)
        #expect(signOuts == 0)
    }

    @Test func aSignOutErrorIsSurfaced() async {
        struct SignOutFailed: LocalizedError {
            var errorDescription: String? { "sign-out failed" }
        }
        let harness = makeHarness(sessionIds: [], signOutError: SignOutFailed())
        await harness.viewModel.requestSignOut()
        #expect(harness.viewModel.errorMessage == "sign-out failed")
        #expect(harness.viewModel.isSigningOut == false)
    }
}

// MARK: - Guardian "Move to this device"

@MainActor
struct FamilyAdoptHereUnsyncedGuardTests {

    private struct Harness {
        let viewModel: FamilySettingsViewModel
        let queue: QueueSpy
        let analytics: MockAnalyticsService
    }

    private func makeHarness(sessionIds: [String]) throws -> Harness {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        let context = ModelContext(container)
        let familyId = "fam-1"
        context.insert(Family(familyId: familyId, name: "Hammers", creatorId: "captain"))
        context.insert(FamilyMember(familyId: familyId, userId: "captain", role: .creator))
        context.insert(FamilyMember(familyId: familyId, userId: "kid", role: .scout))
        try context.save()

        let repository = FamilyRepository()
        repository.setModelContext(context)
        repository.applyChildMemberFlags(["kid": true], familyId: familyId)

        let queue = QueueSpy(sessionIds: sessionIds)
        let analytics = MockAnalyticsService()
        let viewModel = FamilySettingsViewModel(
            familyRepository: repository,
            authService: FirebaseAuthService(),
            childStatusService: MockFamilyChildStatusService(),
            analytics: analytics,
            currentYearProvider: { 2026 },
            unsyncedPlayQueue: queue.access
        )
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "captain", userName: "captain", firebaseUID: "captain")
        viewModel.setAuthService(auth)
        viewModel.loadData(familyId: familyId)
        return Harness(viewModel: viewModel, queue: queue, analytics: analytics)
    }

    private let kid = FamilyChildMemberTarget(memberUserId: "kid", displayName: "Sam")

    @Test func cleanQueueOpensThePlainConfirmation() throws {
        let harness = try makeHarness(sessionIds: [])
        harness.viewModel.beginAdoptChildHere(kid)
        #expect(harness.viewModel.childAdoptHereTarget == kid)
        #expect(harness.viewModel.adoptHereHasUnsyncedPlay == false)
        #expect(harness.queue.readCount == 1)
    }

    @Test func unsyncedPlayAddsTheWarningToTheConfirmation() throws {
        let harness = try makeHarness(sessionIds: ["s1"])
        harness.viewModel.beginAdoptChildHere(kid)
        #expect(harness.viewModel.childAdoptHereTarget == kid)
        #expect(harness.viewModel.adoptHereHasUnsyncedPlay)
    }

    @Test func waitForSyncFlushesAndDoesNotMoveTheChild() async throws {
        let harness = try makeHarness(sessionIds: ["s1"])
        harness.viewModel.beginAdoptChildHere(kid)
        await harness.viewModel.waitForSyncInsteadOfAdoptingHere()
        #expect(harness.queue.syncNowCount == 1)
        #expect(harness.viewModel.childAdoptHereTarget == nil)
        #expect(harness.viewModel.adoptHereHasUnsyncedPlay == false)
        #expect(harness.viewModel.isAdoptingChildHere(memberId: "kid") == false)
        let events = choiceEvents(harness.analytics)
        #expect(events.count == 1)
        #expect(events.first?.surface == "family_adopt_here")
        #expect(events.first?.choice == "wait_for_sync")
    }

    // "Move anyway" (`adoptChildOnThisDevice`) and its sign_out_anyway event are not exercised
    // here: it mints a real transfer code through the Functions callable. Device pass T3.

    /// Re-read every time the confirmation opens: a queue that drained since loses the warning.
    @Test func theQueueIsReReadEachTimeTheConfirmationOpens() async throws {
        let harness = try makeHarness(sessionIds: ["s1"])
        harness.viewModel.beginAdoptChildHere(kid)
        await harness.viewModel.waitForSyncInsteadOfAdoptingHere()
        harness.queue.sessionIds = []
        harness.viewModel.beginAdoptChildHere(kid)
        #expect(harness.queue.readCount == 2)
        #expect(harness.viewModel.adoptHereHasUnsyncedPlay == false)
        #expect(harness.viewModel.childAdoptHereTarget == kid)
    }
}

// MARK: - Adult transfer-code entry (Profile)

@MainActor
struct AdoptDeviceTransferUnsyncedGuardTests {

    // No auth service is configured in any of these, so a redeem can never reach the network —
    // and also returns before it sets any state. These tests therefore check the warning flag
    // and the queue only; that "Wait for sync" never redeems is not observable here.

    @Test func adultWithUnsyncedPlayIsWarnedBeforeTheRedeem() {
        let queue = QueueSpy(sessionIds: ["s1"])
        let viewModel = AdoptDeviceTransferViewModel(unsyncedPlayQueue: queue.access)
        viewModel.guardsUnsyncedPlay = true
        viewModel.enteredCode = "ABC123"
        viewModel.adopt()
        #expect(viewModel.isUnsyncedWarningPresented)
        #expect(queue.syncNowCount == 0)
    }

    @Test func waitForSyncFlushesAndClearsTheWarning() async {
        let queue = QueueSpy(sessionIds: ["s1"])
        let viewModel = AdoptDeviceTransferViewModel(unsyncedPlayQueue: queue.access)
        viewModel.guardsUnsyncedPlay = true
        viewModel.enteredCode = "ABC123"
        viewModel.adopt()
        await viewModel.waitForSync()
        #expect(queue.syncNowCount == 1)
        #expect(viewModel.isUnsyncedWarningPresented == false)
    }

    @Test func adoptAnywayClearsTheWarningWithoutFlushing() {
        let queue = QueueSpy(sessionIds: ["s1"])
        let viewModel = AdoptDeviceTransferViewModel(unsyncedPlayQueue: queue.access)
        viewModel.guardsUnsyncedPlay = true
        viewModel.enteredCode = "ABC123"
        viewModel.adopt()
        #expect(viewModel.isUnsyncedWarningPresented)
        viewModel.adoptAnyway()
        #expect(viewModel.isUnsyncedWarningPresented == false)
        #expect(queue.syncNowCount == 0)
    }

    @Test func adultWithACleanQueueIsNotWarned() {
        let queue = QueueSpy(sessionIds: [])
        let viewModel = AdoptDeviceTransferViewModel(unsyncedPlayQueue: queue.access)
        viewModel.guardsUnsyncedPlay = true
        viewModel.enteredCode = "ABC123"
        viewModel.adopt()
        #expect(queue.readCount == 1)
        #expect(viewModel.isUnsyncedWarningPresented == false)
    }

    /// A child's (or guest's) device moves its local play onto the child's uid, so nothing is
    /// lost and the child-side sheet never reads the queue.
    @Test func theChildSideNeverReadsTheQueue() {
        let queue = QueueSpy(sessionIds: ["s1"])
        let viewModel = AdoptDeviceTransferViewModel(unsyncedPlayQueue: queue.access)
        viewModel.enteredCode = "ABC123"
        viewModel.adopt()
        #expect(viewModel.isUnsyncedWarningPresented == false)
        #expect(queue.readCount == 0)
    }
}
