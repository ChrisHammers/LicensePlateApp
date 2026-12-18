//
//  TripListenerRefusalTests.swift
//  LicensePlateAppTests
//
//  SRS L99 (2026-12-18): a refused trip listener sent the hydration signal every time, every
//  subscriber re-asserted the listeners, and the server refused them again: about 11 requests
//  a second for an own trip the server did not have. Now only an APPLIED eviction sends the
//  signal; an error hop acts only for the registration still in the slot; a successful publish
//  registers fresh listeners unless the slot's registration already delivered a server snapshot
//  on both listens (then it is kept, so a burst of publishes does not re-open the listeners).
//
//  Hosted: registering needs the app's Firebase configuration. No await between registering and
//  the assertions, so no server answer can reach the main actor during a test; every listener is
//  removed at the end, and a later hop from it is a stale hop.
//

import Combine
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct TripListenerRefusalTests {

    private final class Counts {
        var signals = 0
        var evictions = 0
    }

    private static let uid = "l99-listener-refusal-test-uid"

    private func unreachableFunctions() -> Functions {
        Issue.record("listener refusal handling must not reach the callable layer")
        return Functions.functions()
    }

    private func makeService(evictionApplies: Bool, counts: Counts) -> TripCanonicalRemoteSyncService {
        let sync = TripCanonicalRemoteSyncService(
            tripSessionRepository: MockTripSessionRepository(),
            gameInstanceRepository: MockGameInstanceRepository(),
            tripActivityEventRepository: MockTripActivityEventRepository(),
            functions: unreachableFunctions()
        )
        sync.currentUserIdProvider = { Self.uid }
        sync.evictionHandler = { _, _, _ in
            counts.evictions += 1
            return evictionApplies
        }
        return sync
    }

    private var permissionDenied: NSError {
        NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.Code.permissionDenied.rawValue)
    }

    private var unavailable: NSError {
        NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.Code.unavailable.rawValue)
    }

    @Test func aRefusalThatIsNotAnEvictionSendsNoHydrationSignal() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let counts = Counts()
        let sync = makeService(evictionApplies: false, counts: counts)
        defer { sync.removeAllIncrementalListeners() }
        let subscription = sync.hydrationSignal.sink { _ in counts.signals += 1 }
        defer { subscription.cancel() }
        let sessionId = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
        let token = try #require(sync.incrementalListenerRegistrationToken(sessionId: sessionId))

        // Games listener refused, then the events listener of the same registration.
        sync.handleListenerError(permissionDenied, sessionId: sessionId, listenerUserId: Self.uid, registrationToken: token)
        sync.handleListenerError(permissionDenied, sessionId: sessionId, listenerUserId: Self.uid, registrationToken: token)

        #expect(counts.evictions == 1, "the eviction rule is asked once; the second hop is stale")
        #expect(counts.signals == 0, "no hydration signal, so no subscriber re-asserts the listeners")
        #expect(!sync.isIncrementallyListening(sessionId: sessionId), "retired and not registered again")
    }

    @Test func anAppliedEvictionStillSendsOneHydrationSignal() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let counts = Counts()
        let sync = makeService(evictionApplies: true, counts: counts)
        defer { sync.removeAllIncrementalListeners() }
        let subscription = sync.hydrationSignal.sink { _ in counts.signals += 1 }
        defer { subscription.cancel() }
        let sessionId = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
        let token = try #require(sync.incrementalListenerRegistrationToken(sessionId: sessionId))

        sync.handleListenerError(permissionDenied, sessionId: sessionId, listenerUserId: Self.uid, registrationToken: token)
        sync.handleListenerError(permissionDenied, sessionId: sessionId, listenerUserId: Self.uid, registrationToken: token)

        #expect(counts.evictions == 1)
        #expect(counts.signals == 1, "the Travel Log refresh depends on this signal")
        #expect(!sync.isIncrementallyListening(sessionId: sessionId))
    }

    @Test func aStaleHopForAReplacedRegistrationLeavesTheNewOneAndSendsNothing() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let counts = Counts()
        let sync = makeService(evictionApplies: true, counts: counts)
        defer { sync.removeAllIncrementalListeners() }
        let subscription = sync.hydrationSignal.sink { _ in counts.signals += 1 }
        defer { subscription.cancel() }
        let sessionId = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
        let oldToken = try #require(sync.incrementalListenerRegistrationToken(sessionId: sessionId))
        sync.registerFreshIncrementalListeners(sessionId: sessionId)
        let newToken = try #require(sync.incrementalListenerRegistrationToken(sessionId: sessionId))
        #expect(newToken != oldToken)

        // The old registration's refusal and its other error arrive after the replacement.
        sync.handleListenerError(permissionDenied, sessionId: sessionId, listenerUserId: Self.uid, registrationToken: oldToken)
        sync.handleListenerError(unavailable, sessionId: sessionId, listenerUserId: Self.uid, registrationToken: oldToken)

        #expect(sync.isIncrementallyListening(sessionId: sessionId), "the new registration stays in place")
        #expect(sync.incrementalListenerRegistrationToken(sessionId: sessionId) == newToken)
        #expect(counts.evictions == 0)
        #expect(counts.signals == 0)
    }

    /// The fresh-registration step itself: an existing registration is replaced, an empty slot filled.
    @Test func theFreshRegistrationStepAlwaysReplaces() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let counts = Counts()
        let sync = makeService(evictionApplies: false, counts: counts)
        defer { sync.removeAllIncrementalListeners() }
        let registered = UUID()
        let unregistered = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: registered)
        let before = try #require(sync.incrementalListenerRegistrationToken(sessionId: registered))
        sync.registerFreshIncrementalListeners(sessionId: registered)
        let after = try #require(sync.incrementalListenerRegistrationToken(sessionId: registered))
        #expect(after != before, "an existing registration is replaced, not kept as 'already registered'")
        #expect(sync.isIncrementallyListening(sessionId: registered))

        sync.registerFreshIncrementalListeners(sessionId: unregistered)
        #expect(sync.isIncrementallyListening(sessionId: unregistered))
    }

    // MARK: - After a publish: keep a registration the server accepted, replace any other

    private func noteBoth(_ sync: TripCanonicalRemoteSyncService, _ sessionId: UUID, token: UInt64, isFromCache: Bool) {
        sync.noteIncrementalListenerSnapshot(sessionId: sessionId, feed: .games, registrationToken: token, isFromCache: isFromCache)
        sync.noteIncrementalListenerSnapshot(sessionId: sessionId, feed: .events, registrationToken: token, isFromCache: isFromCache)
    }

    /// A trip with many finds is published once per failing row: a registration that already
    /// delivered a server snapshot on both listens stays, so the listeners are not re-opened.
    @Test func aRegistrationTheServerAnsweredIsKeptAfterAPublish() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let sync = makeService(evictionApplies: false, counts: Counts())
        defer { sync.removeAllIncrementalListeners() }
        let sessionId = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
        let token = try #require(sync.incrementalListenerRegistrationToken(sessionId: sessionId))
        noteBoth(sync, sessionId, token: token, isFromCache: false)
        #expect(sync.incrementalListenerServerSnapshotFeeds(sessionId: sessionId) == [.games, .events])

        for _ in 0..<3 {
            sync.registerIncrementalListenersAfterPublish(sessionId: sessionId)
        }

        #expect(sync.incrementalListenerRegistrationToken(sessionId: sessionId) == token, "kept, not re-opened")
        #expect(sync.isIncrementallyListening(sessionId: sessionId))
    }

    /// The registration in the slot may be the one refused while the publish was in flight: with
    /// no server snapshot on both listens it is replaced. A cached snapshot proves nothing.
    @Test func aRegistrationTheServerHasNotAnsweredIsReplacedAfterAPublish() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let sync = makeService(evictionApplies: false, counts: Counts())
        defer { sync.removeAllIncrementalListeners() }

        // No snapshot at all.
        let silent = UUID()
        sync.startIncrementalListeningIfNeeded(sessionId: silent)
        let silentToken = try #require(sync.incrementalListenerRegistrationToken(sessionId: silent))
        sync.registerIncrementalListenersAfterPublish(sessionId: silent)
        #expect(sync.incrementalListenerRegistrationToken(sessionId: silent) != silentToken)
        #expect(sync.isIncrementallyListening(sessionId: silent))

        // Cached snapshots on both listens.
        let cachedOnly = UUID()
        sync.startIncrementalListeningIfNeeded(sessionId: cachedOnly)
        let cachedToken = try #require(sync.incrementalListenerRegistrationToken(sessionId: cachedOnly))
        noteBoth(sync, cachedOnly, token: cachedToken, isFromCache: true)
        #expect(sync.incrementalListenerServerSnapshotFeeds(sessionId: cachedOnly).isEmpty)
        sync.registerIncrementalListenersAfterPublish(sessionId: cachedOnly)
        #expect(sync.incrementalListenerRegistrationToken(sessionId: cachedOnly) != cachedToken)

        // A server snapshot on one listen only.
        let half = UUID()
        sync.startIncrementalListeningIfNeeded(sessionId: half)
        let halfToken = try #require(sync.incrementalListenerRegistrationToken(sessionId: half))
        sync.noteIncrementalListenerSnapshot(sessionId: half, feed: .games, registrationToken: halfToken, isFromCache: false)
        sync.registerIncrementalListenersAfterPublish(sessionId: half)
        let newHalfToken = try #require(sync.incrementalListenerRegistrationToken(sessionId: half))
        #expect(newHalfToken != halfToken)
        #expect(sync.incrementalListenerServerSnapshotFeeds(sessionId: half).isEmpty, "the new registration starts unanswered")

        // An empty slot is filled.
        let empty = UUID()
        sync.registerIncrementalListenersAfterPublish(sessionId: empty)
        #expect(sync.isIncrementallyListening(sessionId: empty))
    }

    /// A snapshot hop from a registration that was already replaced records nothing.
    @Test func aSnapshotFromAReplacedRegistrationRecordsNothing() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let sync = makeService(evictionApplies: false, counts: Counts())
        defer { sync.removeAllIncrementalListeners() }
        let sessionId = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
        let oldToken = try #require(sync.incrementalListenerRegistrationToken(sessionId: sessionId))
        sync.registerFreshIncrementalListeners(sessionId: sessionId)
        noteBoth(sync, sessionId, token: oldToken, isFromCache: false)

        #expect(sync.incrementalListenerServerSnapshotFeeds(sessionId: sessionId).isEmpty)
        #expect(sync.incrementalListenerServerSnapshotRecordCount == 0)
    }

    /// Removing one session, or all of them, clears the tokens and the server-snapshot records.
    @Test func removingListenersClearsTheTokensAndTheServerSnapshotRecords() throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let sync = makeService(evictionApplies: false, counts: Counts())
        defer { sync.removeAllIncrementalListeners() }
        let first = UUID()
        let second = UUID()
        let third = UUID()
        for sessionId in [first, second, third] {
            sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
            let token = try #require(sync.incrementalListenerRegistrationToken(sessionId: sessionId))
            noteBoth(sync, sessionId, token: token, isFromCache: false)
        }
        #expect(sync.incrementalListenerServerSnapshotRecordCount == 3)

        sync.removeIncrementalListeners(sessionId: first)
        #expect(sync.incrementalListenerRegistrationToken(sessionId: first) == nil)
        #expect(sync.incrementalListenerServerSnapshotRecordCount == 2)

        sync.removeAllIncrementalListeners()
        #expect(sync.incrementalListenerRegistrationToken(sessionId: second) == nil)
        #expect(sync.incrementalListenerRegistrationToken(sessionId: third) == nil)
        #expect(sync.incrementalListenerServerSnapshotRecordCount == 0)
    }

    /// `publishFullSessionBody` needs a server, so the step it ends with is pinned in the source:
    /// its last statement is the after-publish registration, which replaces through the fresh path.
    @Test func aPublishEndsWithTheAfterPublishRegistration() throws {
        let sources = try EgressTripwireTests.appSources()
        let sync = try #require(sources["Services/TripCanonicalRemoteSyncService.swift"])
        let body = try #require(SessionEndPathPinTests.functionBody(named: "publishFullSessionBody", in: sync))
        let ownCode = try #require(body.range(of: "\n    }\n")).lowerBound
        let lastStatement = body[..<ownCode]
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty && !$0.hasPrefix("//") }
        #expect(lastStatement == "registerIncrementalListenersAfterPublish(sessionId: sessionId)")

        let after = try #require(SessionEndPathPinTests.functionBody(named: "registerIncrementalListenersAfterPublish", in: sync))
        #expect(after.contains("registerFreshIncrementalListeners(sessionId: sessionId)"))
    }

    /// The two listener closures report their own feed and the snapshot's REAL "from the cache"
    /// answer, read before the hop to the main actor. A closure that passed `false` would let a
    /// cached snapshot mark a registration the server is about to refuse as answered, and the
    /// publish would then keep a dead listener. The listeners need a server, so this is pinned in
    /// the source.
    @Test func theListenerClosuresReportTheirOwnFeedAndTheRealCacheAnswer() throws {
        let sources = try EgressTripwireTests.appSources()
        let sync = try #require(sources["Services/TripCanonicalRemoteSyncService.swift"])
        // The implementation, not the protocol requirement of the same name further up the file.
        let start = try #require(sync.range(of: "func startIncrementalListeningIfNeeded(sessionId: UUID) {"))
        let rest = sync[start.upperBound...]
        let end = ["\n    func ", "\n    private func ", "\n    nonisolated ", "\n    @discardableResult"]
            .compactMap { rest.range(of: $0)?.lowerBound }.min() ?? rest.endIndex
        let body = String(rest[..<end])
        let flat = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        for feed in [".games", ".events"] {
            let call = "self.noteIncrementalListenerSnapshot( sessionId: sessionId, feed: \(feed), registrationToken: registrationToken, isFromCache: isFromCache )"
            #expect(flat.components(separatedBy: call).count - 1 == 1, "one report for \(feed)")
        }
        #expect(flat.components(separatedBy: "self.noteIncrementalListenerSnapshot(").count - 1 == 2, "two reports, one per listen")
        #expect(flat.components(separatedBy: "let isFromCache = snapshot.metadata.isFromCache Task { @MainActor in self.noteIncrementalListenerSnapshot(").count - 1 == 2, "the cache answer is read from the snapshot, before the hop")
        #expect(!flat.contains("isFromCache: false"))
        #expect(!flat.contains("isFromCache: true"))
    }
}
