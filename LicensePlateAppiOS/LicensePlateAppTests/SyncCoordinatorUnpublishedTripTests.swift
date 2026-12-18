//
//  SyncCoordinatorUnpublishedTripTests.swift
//  LicensePlateAppTests
//
//  SRS L99 (2026-12-18): an own trip the server lacked went up late. With no Firebase user the
//  drain spent attempts on a refusal the phone gave itself, nothing flushed when the user
//  appeared, and the retry wake-up lived in memory only. No timing here: no sleeps, no waits.
//

import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

/// The provider closure is @Sendable: the signed-in uid changes through a box.
private final class SignedInUidBox: @unchecked Sendable {
    var uid: String?
    init(_ uid: String? = nil) { self.uid = uid }
}

/// A real queue behind a spy: every call goes to `inner`, except where a test changes one answer.
@MainActor
private final class SpyQueue: SyncQueueRepositoryProtocol {
    let inner: SyncQueueRepository
    /// The session-id read throws, as with no ModelContext yet.
    var sessionIdsReadThrows = false
    /// The drain's pending read answers nothing (the stored rows stay unseen by the drain).
    var drainSeesNoPendingRows = false
    /// Replaces the stored answer of the future-retry read.
    var futureRetryAnswer: [String: Date]?
    private(set) var futureRetryReadAfter: [Date] = []

    init(_ inner: SyncQueueRepository) { self.inner = inner }

    func setModelContext(_ context: ModelContext) { inner.setModelContext(context) }
    func enqueue(_ item: SyncQueueItem) throws { try inner.enqueue(item) }
    func fetchPending(limit: Int) throws -> [SyncQueueItem] {
        drainSeesNoPendingRows ? [] : try inner.fetchPending(limit: limit)
    }
    func fetchFailedRetryDue() throws -> [SyncQueueItem] {
        drainSeesNoPendingRows ? [] : try inner.fetchFailedRetryDue()
    }
    func markInProgress(id: String) throws { try inner.markInProgress(id: id) }
    func markCompleted(id: String) throws { try inner.markCompleted(id: id) }
    func markFailed(id: String, nextRetryAt: Date?) throws { try inner.markFailed(id: id, nextRetryAt: nextRetryAt) }
    func markHeld(id: String, nextRetryAt: Date?) throws { try inner.markHeld(id: id, nextRetryAt: nextRetryAt) }
    func markCancelled(id: String) throws { try inner.markCancelled(id: id) }
    func markRejected(id: String) throws { try inner.markRejected(id: id) }
    func metadata(key: String) throws -> RemoteSyncMetadata? { try inner.metadata(key: key) }
    func saveMetadata(_ metadata: RemoteSyncMetadata) throws { try inner.saveMetadata(metadata) }
    func hasNonTerminalGameplayItem(forEventId eventId: String) throws -> Bool {
        try inner.hasNonTerminalGameplayItem(forEventId: eventId)
    }
    func hasPendingOrRetryDueGameplayItems() throws -> Bool {
        drainSeesNoPendingRows ? false : try inner.hasPendingOrRetryDueGameplayItems()
    }
    func futureGameplayRetryDueByItemId(after now: Date) throws -> [String: Date] {
        futureRetryReadAfter.append(now)
        return try futureRetryAnswer ?? inner.futureGameplayRetryDueByItemId(after: now)
    }
    func resetStuckInProgressSyncItemsToPending() throws { try inner.resetStuckInProgressSyncItemsToPending() }
    func clearGameplayRetryBackoff() throws -> Int { try inner.clearGameplayRetryBackoff() }
    func resetGameplayRetryBudget() throws -> Int { try inner.resetGameplayRetryBudget() }
    func unrecoveredCancelledGameplayItems() throws -> [SyncQueueItem] { try inner.unrecoveredCancelledGameplayItems() }
    func markGameplayItemsRecovered(ids: [String]) throws { try inner.markGameplayItemsRecovered(ids: ids) }
    func nonTerminalGameplaySessionIds() throws -> [String] {
        if sessionIdsReadThrows { throw SyncQueueRepositoryError.noModelContext }
        return try inner.nonTerminalGameplaySessionIds()
    }
}

@MainActor
struct SyncCoordinatorUnpublishedTripTests {

    private func isolatedQueue() throws -> (SyncQueueRepository, ModelContext) {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [config]
        )
        let ctx = ModelContext(container)
        let repo = SyncQueueRepository()
        repo.setModelContext(ctx)
        return (repo, ctx)
    }

    private final class Uploads { var count = 0 }

    /// The appender throws the phone's own refusal when nobody is signed in, as
    /// `AppCheckReadiness.ensureCallablePrerequisites` does.
    private func coordinator(
        repo: SyncQueueRepositoryProtocol,
        sessionId: UUID,
        box: SignedInUidBox,
        uploads: Uploads
    ) -> SyncCoordinator {
        let coordinator = SyncCoordinator(
            repository: repo,
            cloudAccess: SignedInCloudAccess(signedInUid: { box.uid })
        )
        coordinator.setCanonicalSessionPublisher { _ in }
        coordinator.setLocalGameplayEventProvider { eventId in
            TripActivityEvent(id: eventId, sessionId: sessionId, kind: .regionFound)
        }
        coordinator.setGameplayEventAppender { _ in
            uploads.count += 1
            if box.uid == nil {
                throw NSError(domain: "AppCheckReadiness", code: 401)
            }
            return .accepted(lateReplay: false)
        }
        return coordinator
    }

    private func queueRow(_ ctx: ModelContext, eventId: String) throws -> SyncQueueItemEntity? {
        try ctx.fetch(FetchDescriptor<SyncQueueItemEntity>()).first { $0.payloadEventId == eventId }
    }

    // MARK: - A2: no sign-in holds the drain; the user appearing flushes it

    @Test func withNoSignInTheDrainSendsNothingAndSpendsNothing() async throws {
        let (repo, ctx) = try isolatedQueue()
        let box = SignedInUidBox()
        let uploads = Uploads()
        let sessionId = UUID()
        let coordinator = coordinator(repo: repo, sessionId: sessionId, box: box, uploads: uploads)

        try coordinator.enqueueForSync(sessionId: sessionId, eventId: "evt-no-sign-in")
        await coordinator.processPendingSyncItems()

        #expect(uploads.count == 0, "nothing is sent")
        let row = try queueRow(ctx, eventId: "evt-no-sign-in")
        #expect(row?.state == SyncQueueItemState.pending.rawValue)
        #expect(row?.attemptCount == 0, "no attempt is spent")
        #expect(row?.nextRetryAt == nil)
        #expect(try repo.hasPendingOrRetryDueGameplayItems())
        #expect(coordinator.gameplayRetryWakeupDueForTesting == nil, "no wake-up is armed")

        // Firebase reports the user (restored late, or created): one flush follows.
        box.uid = "l99-signed-in-uid"
        await coordinator.flushGameplayHeldForNoSignIn()

        #expect(uploads.count == 1)
        #expect(try queueRow(ctx, eventId: "evt-no-sign-in")?.state == SyncQueueItemState.completed.rawValue)

        // The flag was spent by the flush: a second report sends nothing more.
        try coordinator.enqueueForSync(sessionId: sessionId, eventId: "evt-later")
        await coordinator.flushGameplayHeldForNoSignIn()
        #expect(uploads.count == 1)
    }

    @Test func theSignInFlushDoesNothingWhenNoDrainWasHeldForNoSignIn() async throws {
        let (repo, ctx) = try isolatedQueue()
        let box = SignedInUidBox()
        let uploads = Uploads()
        let sessionId = UUID()
        let coordinator = coordinator(repo: repo, sessionId: sessionId, box: box, uploads: uploads)
        // The FR-28 child hold, not the sign-in, holds this drain: consent has its own resume.
        var childHeld = true
        coordinator.setGameplayCloudSyncHoldProvider { childHeld }

        try coordinator.enqueueForSync(sessionId: sessionId, eventId: "evt-child")
        await coordinator.processPendingSyncItems()
        box.uid = "l99-signed-in-uid"
        childHeld = false
        await coordinator.flushGameplayHeldForNoSignIn()

        #expect(uploads.count == 0)
        #expect(try queueRow(ctx, eventId: "evt-child")?.state == SyncQueueItemState.pending.rawValue)
    }

    @Test func aHeldDrainWithAnEmptyQueueLeavesNothingToFlush() async throws {
        let (repo, _) = try isolatedQueue()
        let box = SignedInUidBox()
        let uploads = Uploads()
        let sessionId = UUID()
        let coordinator = coordinator(repo: repo, sessionId: sessionId, box: box, uploads: uploads)

        await coordinator.processPendingSyncItems()
        try coordinator.enqueueForSync(sessionId: sessionId, eventId: "evt-after")
        box.uid = "l99-signed-in-uid"
        await coordinator.flushGameplayHeldForNoSignIn()

        #expect(uploads.count == 0, "no rows were held, so the sign-in report flushes nothing")
    }

    /// A held drain that cannot read the queue (no ModelContext yet at launch) treats it as
    /// "rows may exist": the sign-in flush follows, and is cheap when there is nothing.
    @Test func aHeldDrainThatCannotReadTheQueueStillFlushesAtSignIn() async throws {
        let (inner, _) = try isolatedQueue()
        let spy = SpyQueue(inner)
        spy.sessionIdsReadThrows = true
        let box = SignedInUidBox()
        let uploads = Uploads()
        let sessionId = UUID()
        let coordinator = coordinator(repo: spy, sessionId: sessionId, box: box, uploads: uploads)

        try coordinator.enqueueForSync(sessionId: sessionId, eventId: "evt-unreadable")
        await coordinator.processPendingSyncItems()
        #expect(uploads.count == 0)
        #expect(coordinator.gameplayHeldForNoSignInWithRowsForTesting, "unknown counts as rows may exist")

        box.uid = "l99-signed-in-uid"
        await coordinator.flushGameplayHeldForNoSignIn()
        #expect(uploads.count == 1)
    }

    /// The flag asks for every row not finished, not only the due ones: a held queue whose only
    /// row is failed with a retry still to come sets it, and the sign-in flush drains (here it
    /// reads the queue and arms the wake-up for that row).
    @Test func aHeldDrainWhoseOnlyRowIsParkedStillFlushesAtSignIn() async throws {
        let (repo, _) = try isolatedQueue()
        let sessionId = UUID()
        let due = Date().addingTimeInterval(120)
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-parked-only", nextRetryAt: due)
        let box = SignedInUidBox()
        let uploads = Uploads()
        let coordinator = coordinator(repo: repo, sessionId: sessionId, box: box, uploads: uploads)

        await coordinator.processPendingSyncItems()
        #expect(coordinator.gameplayHeldForNoSignInWithRowsForTesting)
        #expect(coordinator.gameplayRetryWakeupDueForTesting == nil)

        box.uid = "l99-signed-in-uid"
        await coordinator.flushGameplayHeldForNoSignIn()
        #expect(uploads.count == 0, "the row is not due yet")
        #expect(isSameInstant(coordinator.gameplayRetryWakeupDueForTesting, due), "the flush drained")
        #expect(!coordinator.gameplayHeldForNoSignInWithRowsForTesting)
    }

    // MARK: - A4: the retry wake-up is rebuilt from the stored queue once per coordinator

    /// A row as an earlier process left it: failed, one attempt spent, retry in the future.
    private func storeParkedRow(
        _ repo: SyncQueueRepository,
        sessionId: UUID,
        eventId: String,
        kind: SyncQueueItemKind = .gameplayEvent,
        state: SyncQueueItemState = .failed,
        nextRetryAt: Date?
    ) throws -> String {
        let id = UUID().uuidString
        try repo.enqueue(SyncQueueItem(
            id: id,
            kind: kind,
            state: state,
            attemptCount: 1,
            createdAt: .now,
            updatedAt: .now,
            nextRetryAt: nextRetryAt,
            payloadSessionId: sessionId.uuidString,
            payloadEventId: eventId,
            payloadData: nil
        ))
        return id
    }

    private func isSameInstant(_ a: Date?, _ b: Date) -> Bool {
        guard let a else { return false }
        return abs(a.timeIntervalSince(b)) < 0.001
    }

    @Test func aFreshCoordinatorArmsTheWakeUpForARowParkedByAnEarlierProcess() async throws {
        let (repo, _) = try isolatedQueue()
        let sessionId = UUID()
        let due = Date().addingTimeInterval(120)
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-earlier-process", nextRetryAt: due)
        let uploads = Uploads()
        let coordinator = coordinator(repo: repo, sessionId: sessionId, box: SignedInUidBox("l99-uid"), uploads: uploads)

        await coordinator.processPendingSyncItems()

        #expect(uploads.count == 0, "the row is not due yet")
        #expect(isSameInstant(coordinator.gameplayRetryWakeupDueForTesting, due),
                "the wake-up is armed for the stored retry time")
    }

    @Test func aHeldFirstDrainDoesNotSpendTheRebuildAndALaterDrainStillArms() async throws {
        let (repo, _) = try isolatedQueue()
        let sessionId = UUID()
        let due = Date().addingTimeInterval(120)
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-held-first", nextRetryAt: due)
        let box = SignedInUidBox()
        let uploads = Uploads()
        let coordinator = coordinator(repo: repo, sessionId: sessionId, box: box, uploads: uploads)

        await coordinator.processPendingSyncItems()
        #expect(coordinator.gameplayRetryWakeupDueForTesting == nil, "a held drain never reads the queue")

        box.uid = "l99-uid"
        await coordinator.processPendingSyncItems()
        #expect(uploads.count == 0)
        #expect(isSameInstant(coordinator.gameplayRetryWakeupDueForTesting, due))
    }

    @Test func theStoredQueueIsReadOncePerCoordinator() async throws {
        let (repo, _) = try isolatedQueue()
        let sessionId = UUID()
        let firstDue = Date().addingTimeInterval(120)
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-first", nextRetryAt: firstDue)
        let uploads = Uploads()
        let coordinator = coordinator(repo: repo, sessionId: sessionId, box: SignedInUidBox("l99-uid"), uploads: uploads)

        await coordinator.processPendingSyncItems()
        #expect(isSameInstant(coordinator.gameplayRetryWakeupDueForTesting, firstDue))

        // A row written behind this coordinator's back with an earlier retry is not read again.
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-second", nextRetryAt: Date().addingTimeInterval(60))
        await coordinator.processPendingSyncItems()
        #expect(isSameInstant(coordinator.gameplayRetryWakeupDueForTesting, firstDue))
    }

    @Test func futureRetryTimesIgnoreDueRowsAndRowsThatAreNotGameplay() throws {
        let (repo, _) = try isolatedQueue()
        let sessionId = UUID()
        let now = Date()
        let future = now.addingTimeInterval(300)
        let wanted = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-future", nextRetryAt: future)
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-due", nextRetryAt: now.addingTimeInterval(-60))
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-no-time", nextRetryAt: nil)
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-pending", state: .pending, nextRetryAt: nil)
        _ = try storeParkedRow(repo, sessionId: sessionId, eventId: "evt-profile", kind: .userProfile, nextRetryAt: future)

        let dueById = try repo.futureGameplayRetryDueByItemId(after: now)

        #expect(Set(dueById.keys) == [wanted])
        #expect(isSameInstant(dueById[wanted], future))
    }

    /// The coordinator reads the store with "now": a stored row already due is not merged (the
    /// drain sends due rows; merging one would arm a wake-up in the past). The drain is made blind
    /// to the queue here so the due row is still in the store when the rebuild reads it.
    @Test func theRebuildReadsTheStoreWithNowSoADueRowIsNotMerged() async throws {
        let (inner, _) = try isolatedQueue()
        let spy = SpyQueue(inner)
        spy.drainSeesNoPendingRows = true
        let sessionId = UUID()
        _ = try storeParkedRow(inner, sessionId: sessionId, eventId: "evt-already-due", nextRetryAt: Date().addingTimeInterval(-30))
        let uploads = Uploads()
        let coordinator = coordinator(repo: spy, sessionId: sessionId, box: SignedInUidBox("l99-uid"), uploads: uploads)

        let before = Date()
        await coordinator.processPendingSyncItems()
        let after = Date()

        let read = try #require(spy.futureRetryReadAfter.first)
        #expect(spy.futureRetryReadAfter.count == 1)
        #expect(read >= before && read <= after, "the store is read with the time of the drain's end")
        #expect(coordinator.gameplayRetryWakeupDueForTesting == nil, "no wake-up for a row already due")
    }

    /// A row this process parked keeps its in-memory retry time when the store reports another.
    @Test func theRebuildKeepsTheInMemoryTimeWhenBothExist() async throws {
        let (inner, ctx) = try isolatedQueue()
        let spy = SpyQueue(inner)
        let sessionId = UUID()
        let box = SignedInUidBox("l99-uid")
        let coordinator = SyncCoordinator(
            repository: spy,
            cloudAccess: SignedInCloudAccess(signedInUid: { box.uid })
        )
        coordinator.setCanonicalSessionPublisher { _ in }
        coordinator.setLocalGameplayEventProvider { eventId in
            TripActivityEvent(id: eventId, sessionId: sessionId, kind: .regionFound)
        }
        // A transient failure: parked on the backoff, and on the wake-up in memory.
        coordinator.setGameplayEventAppender { _ in throw NSError(domain: "L99TransientTest", code: 7) }
        coordinator.setGameplayBackoffBaseSecondsForTesting(300)

        try coordinator.enqueueForSync(sessionId: sessionId, eventId: "evt-in-memory")
        let rowId = try #require(try ctx.fetch(FetchDescriptor<SyncQueueItemEntity>()).first?.id)
        // The store answers an EARLIER time for the same row.
        spy.futureRetryAnswer = [rowId: Date().addingTimeInterval(30)]

        await coordinator.processPendingSyncItems()

        let parked = try #require(try ctx.fetch(FetchDescriptor<SyncQueueItemEntity>()).first?.nextRetryAt)
        #expect(parked.timeIntervalSinceNow > 200, "parked on the 300 s backoff")
        #expect(isSameInstant(coordinator.gameplayRetryWakeupDueForTesting, parked),
                "the in-memory time wins over the stored answer")
    }
}
