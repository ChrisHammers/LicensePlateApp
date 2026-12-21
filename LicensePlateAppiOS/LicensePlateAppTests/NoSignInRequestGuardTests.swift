//
//  NoSignInRequestGuardTests.swift
//  LicensePlateAppTests
//
//  SRS L105 (2026-12-17): a player with no Firebase sign-in sends no request to the server.
//  Pins the one rule (SignedInCloudAccess), the local answer that replaces a refused listener
//  (NoSignInLocalAnswer), the three progression listeners' bounded retry under the rule, the
//  reconcile call, the per-trip prefs store, and the guard at every place (source pins).
//  No backend.
//

import Combine
import Foundation
import Testing
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
@testable import LicensePlateApp

private final class FakeRegistration: NSObject, ListenerRegistration {
    private(set) var removeCount = 0
    func remove() { removeCount += 1 }
}

/// A sleep returns only when the test says so; the requested delays are the backoff under test.
@MainActor
private final class ManualClock {
    private(set) var requestedDelays: [TimeInterval] = []
    private var waiters: [CheckedContinuation<Void, Never>] = []

    var pending: Int { waiters.count }

    func sleep(_ seconds: TimeInterval) async {
        requestedDelays.append(seconds)
        await withCheckedContinuation { waiters.append($0) }
    }

    func fire() {
        waiters.removeFirst().resume()
    }
}

@MainActor
private final class AttachRecorder<Snapshot> {
    private(set) var userIds: [String] = []

    func attach(_ userId: String, _ onEvent: @escaping (Snapshot?, Error?) -> Void) -> ListenerRegistration {
        userIds.append(userId)
        return FakeRegistration()
    }
}

/// The provider closure is @Sendable: the signed-in uid changes through a box.
private final class UidBox: @unchecked Sendable {
    var uid: String?
    init(_ uid: String? = nil) { self.uid = uid }
}

/// Waits (bounded) for main-queue answers and the repositories' `Task { @MainActor }` hops.
@MainActor
private func settle(until done: () -> Bool) async {
    for _ in 0..<200 {
        if done() { return }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
}

// MARK: - The rule

@MainActor
struct SignedInCloudAccessTests {

    @Test func decisionTable() {
        let uids: [String?] = [nil, "", "u1"]
        let keys: [String?] = [nil, "u1", "u2"]
        for check in [SignedInCloudAccess.Check.own, .any] {
            for uid in uids {
                for key in keys {
                    let expected: Bool
                    switch check {
                    case .any: expected = uid == "u1"
                    case .own: expected = uid == "u1" && key == "u1"
                    }
                    #expect(
                        SignedInCloudAccess.decision(check, key: key, signedInUid: uid) == expected,
                        "\(check) key=\(key ?? "nil") uid=\(uid ?? "nil")"
                    )
                }
            }
        }
    }

    @Test func allowsEverythingAllowsEveryCheck() {
        let access = SignedInCloudAccess.allowsEverything
        for key in [nil, "u1", "u2"] as [String?] {
            #expect(access.allows(.own, key: key, place: "t"))
            #expect(access.allows(.any, key: key, place: "t"))
        }
    }

    @Test func aProviderIsAskedOnEveryCheck() {
        let box = UidBox()
        let access = SignedInCloudAccess(signedInUid: { box.uid })
        #expect(!access.allows(.any, place: "t"))
        #expect(!access.allows(.own, key: "u1", place: "t"))
        box.uid = "u1"
        #expect(access.allows(.any, place: "t"))
        #expect(access.allows(.own, key: "u1", place: "t"))
        #expect(!access.allows(.own, key: "u2", place: "t"))
    }
}

// MARK: - The local answer

@MainActor
struct NoSignInLocalAnswerTests {

    private final class Events {
        var items: [(String?, Bool)] = []   // (snapshot, isRefusal)
    }

    @Test func allowedAttachesTheLiveListenerOnce() async {
        var liveCalls = 0
        let events = Events()
        _ = NoSignInLocalAnswer.attach(
            access: .allowsEverything, .own, key: "u1", place: "t",
            cached: nil,
            live: { (_: @escaping (String?, Error?) -> Void) -> ListenerRegistration in
                liveCalls += 1
                return FakeRegistration()
            },
            onEvent: { snap, error in events.items.append((snap, error != nil)) }
        )
        await settle(until: { false })
        #expect(liveCalls == 1)
        #expect(events.items.isEmpty)
    }

    @Test func refusedWithNoCacheGivesOneRefusalOutsideTheAttachCall() async {
        var liveCalls = 0
        let events = Events()
        _ = NoSignInLocalAnswer.attach(
            access: SignedInCloudAccess(signedInUid: { nil }), .own, key: "u1", place: "t",
            cached: nil,
            live: { (_: @escaping (String?, Error?) -> Void) -> ListenerRegistration in
                liveCalls += 1
                return FakeRegistration()
            },
            onEvent: { snap, error in
                events.items.append((snap, error is NoSignInRequestSkipped))
            }
        )
        #expect(events.items.isEmpty, "never inside the attach call")
        await settle(until: { !events.items.isEmpty })
        await settle(until: { false })
        #expect(liveCalls == 0)
        #expect(events.items.count == 1)
        #expect(events.items.first?.0 == nil)
        #expect(events.items.first?.1 == true)
    }

    @Test func refusedWithACachedCopyGivesTheCopyThenTheRefusal() {
        let events = Events()
        _ = NoSignInLocalAnswer.attach(
            access: SignedInCloudAccess(signedInUid: { nil }), .own, key: "u1", place: "t",
            cached: { deliver in deliver("c") },
            live: { (_: @escaping (String?, Error?) -> Void) -> ListenerRegistration in
                Issue.record("live must not attach")
                return FakeRegistration()
            },
            onEvent: { snap, error in events.items.append((snap, error != nil)) }
        )
        #expect(events.items.count == 2)
        #expect(events.items.first?.0 == "c")
        #expect(events.items.first?.1 == false)
        #expect(events.items.last?.0 == nil)
        #expect(events.items.last?.1 == true)
    }

    @Test func aMissingCachedCopyGivesOnlyTheRefusal() {
        let events = Events()
        _ = NoSignInLocalAnswer.attach(
            access: SignedInCloudAccess(signedInUid: { nil }), .any, key: nil, place: "t",
            cached: { deliver in deliver(nil) },
            live: { (_: @escaping (String?, Error?) -> Void) -> ListenerRegistration in FakeRegistration() },
            onEvent: { snap, error in events.items.append((snap, error != nil)) }
        )
        #expect(events.items.count == 1)
        #expect(events.items.first?.1 == true)
    }

    @Test func removeBeforeTheAnswerCancelsIt() async {
        let events = Events()
        var pendingDeliver: ((String?) -> Void)?
        let registration = NoSignInLocalAnswer.attach(
            access: SignedInCloudAccess(signedInUid: { nil }), .own, key: "u1", place: "t",
            cached: { deliver in pendingDeliver = deliver },
            live: { (_: @escaping (String?, Error?) -> Void) -> ListenerRegistration in FakeRegistration() },
            onEvent: { snap, error in events.items.append((snap, error != nil)) }
        )
        registration.remove()
        pendingDeliver?("c")
        #expect(events.items.isEmpty)

        // The same without a cached closure (the main-queue refusal).
        let late = NoSignInLocalAnswer.attach(
            access: SignedInCloudAccess(signedInUid: { nil }), .own, key: "u1", place: "t",
            cached: nil,
            live: { (_: @escaping (String?, Error?) -> Void) -> ListenerRegistration in FakeRegistration() },
            onEvent: { snap, error in events.items.append((snap, error != nil)) }
        )
        late.remove()
        await settle(until: { false })
        #expect(events.items.isEmpty)
    }
}

// MARK: - The three progression listeners under the rule

@MainActor
struct NoSignInListenerGateTests {

    enum Repo: String, CaseIterable {
        case xpGrants, userProgression, userAchievements
    }

    @MainActor
    private final class Harness {
        let clock: ManualClock
        let box: UidBox
        let start: (String) -> Void
        let boundUserId: () -> String?
        let observedUserId: () -> String?
        let hasReceivedInitialSnapshot: () -> Bool
        let attachedUserIds: () -> [String]

        init(_ kind: Repo) {
            let clock = ManualClock()
            let box = UidBox()
            self.clock = clock
            self.box = box
            let scheduler = ListenerRebindScheduler(sleep: { await clock.sleep($0) })
            let access = SignedInCloudAccess(signedInUid: { [box] in box.uid })
            switch kind {
            case .xpGrants:
                let recorder = AttachRecorder<QuerySnapshot>()
                let repo = XpGrantRemoteRepository(
                    attach: { id, onEvent in
                        NoSignInLocalAnswer.attach(
                            access: access, .own, key: id, place: "t", cached: nil,
                            live: { recorder.attach(id, $0) }, onEvent: onEvent
                        )
                    },
                    rebindScheduler: scheduler
                )
                start = { repo.startListening(userId: $0) }
                boundUserId = { repo.boundUserId }
                observedUserId = { repo.boundUserId }
                hasReceivedInitialSnapshot = { repo.hasReceivedInitialSnapshot }
                attachedUserIds = { recorder.userIds }
            case .userProgression:
                let recorder = AttachRecorder<DocumentSnapshot>()
                let repo = UserProgressionRepository(
                    attach: { id, onEvent in
                        NoSignInLocalAnswer.attach(
                            access: access, .own, key: id, place: "t", cached: nil,
                            live: { recorder.attach(id, $0) }, onEvent: onEvent
                        )
                    },
                    rebindScheduler: scheduler
                )
                start = { repo.startListening(userId: $0) }
                boundUserId = { repo.boundUserId }
                observedUserId = { repo.currentObservedUserId }
                hasReceivedInitialSnapshot = { repo.hasReceivedInitialSnapshot }
                attachedUserIds = { recorder.userIds }
            case .userAchievements:
                let recorder = AttachRecorder<QuerySnapshot>()
                let repo = UserAchievementRemoteRepository(
                    attach: { id, onEvent in
                        NoSignInLocalAnswer.attach(
                            access: access, .own, key: id, place: "t", cached: nil,
                            live: { recorder.attach(id, $0) }, onEvent: onEvent
                        )
                    },
                    rebindScheduler: scheduler
                )
                start = { repo.startListening(userId: $0) }
                boundUserId = { repo.boundUserId }
                observedUserId = { repo.boundUserId }
                hasReceivedInitialSnapshot = { repo.hasReceivedInitialSnapshot }
                attachedUserIds = { recorder.userIds }
            }
        }

        /// Wakes every pending sleep so no continuation outlives the test.
        func drain() async {
            while clock.pending > 0 {
                clock.fire()
                await settle(until: { self.clock.pending > 0 })
            }
        }
    }

    @Test(arguments: Repo.allCases)
    func noSignInSendsNothingAndKeepsTheBinding(_ kind: Repo) async {
        let h = Harness(kind)
        h.start("local-1")
        await settle(until: { h.clock.requestedDelays.count == 1 })
        #expect(h.attachedUserIds().isEmpty)
        #expect(h.boundUserId() == "local-1")
        #expect(h.observedUserId() == "local-1")
        #expect(!h.hasReceivedInitialSnapshot())
        await h.drain()
    }

    @Test(arguments: Repo.allCases)
    func theBoundedRetryStillRunsAndAsksTheRuleAgain(_ kind: Repo) async {
        let h = Harness(kind)
        h.start("local-1")
        for count in 1...5 {
            await settle(until: { h.clock.requestedDelays.count == count })
            #expect(h.clock.requestedDelays.count == count)
            h.clock.fire()
        }
        await settle(until: { false })
        #expect(h.clock.requestedDelays == ListenerRebindScheduler.defaultDelays)
        #expect(h.clock.pending == 0, "no sixth sleep")
        #expect(h.attachedUserIds().isEmpty)
        #expect(!h.hasReceivedInitialSnapshot())
    }

    @Test(arguments: Repo.allCases)
    func aSignInUnderTheSameIdAttachesOnTheNextRetry(_ kind: Repo) async {
        let h = Harness(kind)
        h.start("local-1")
        await settle(until: { h.clock.requestedDelays.count == 1 })
        h.box.uid = "local-1"
        h.clock.fire()
        await settle(until: { !h.attachedUserIds().isEmpty })
        #expect(h.attachedUserIds() == ["local-1"])
        await h.drain()
    }

    @Test(arguments: Repo.allCases)
    func aSignInUnderANewIdAttachesAtTheNextStart(_ kind: Repo) async {
        let h = Harness(kind)
        h.start("local-1")
        await settle(until: { h.clock.requestedDelays.count == 1 })
        h.box.uid = "uid-1"
        h.start("uid-1")
        #expect(h.attachedUserIds() == ["uid-1"])
        await h.drain()
        #expect(h.attachedUserIds() == ["uid-1"])
    }

    @Test(arguments: Repo.allCases)
    func signedInAsAnotherUidIsRefusedByOwn(_ kind: Repo) async {
        let h = Harness(kind)
        h.box.uid = "uid-other"
        h.start("local-1")
        await settle(until: { h.clock.requestedDelays.count == 1 })
        #expect(h.attachedUserIds().isEmpty)
        await h.drain()
    }
}

// MARK: - The reconcile call

@MainActor
struct XpGrantReconcileNoSignInTests {

    private final class Counter { var calls = 0 }

    @Test func noSignInMakesNoCallAndALaterSignInReconcilesOnce() async {
        let box = UidBox()
        let counter = Counter()
        let access = SignedInCloudAccess(signedInUid: { box.uid })
        let service = XpGrantReconcileService(
            remoteCall: XpGrantReconcileService.noSignInGated(access) {
                counter.calls += 1
                return ["totalXp": 10]
            },
            isRestrictedUnconsentedChild: { false }
        )

        for _ in 0..<2 {
            let outcome = await service.reconcileIfNeeded(userId: "u1", isOnline: true)
            guard case .failed = outcome else {
                Issue.record("expected .failed (attempt released), got \(outcome)")
                return
            }
        }
        #expect(counter.calls == 0)

        box.uid = "u1"
        let signedIn = await service.reconcileIfNeeded(userId: "u1", isOnline: true)
        guard case .reconciled(let totalXp, _, _, _, _, _) = signedIn else {
            Issue.record("expected .reconciled, got \(signedIn)")
            return
        }
        #expect(totalXp == 10)
        #expect(counter.calls == 1)

        let again = await service.reconcileIfNeeded(userId: "u1", isOnline: true)
        #expect(again == .skippedAlreadyAttempted)
        #expect(counter.calls == 1)
    }
}

// MARK: - Per-trip participant prefs

@MainActor
struct TripParticipantPrefsNoSignInTests {

    private func freshDefaults() -> UserDefaults {
        let name = "test.L105.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let fallback = TripParticipantPrefs(
        skipVoiceConfirmation: true,
        saveLocationWhenMarkingPlates: false,
        showMyLocationOnLargeMap: false,
        trackMyLocationDuringTrip: true,
        source: .seededFromAccountDefaults
    )

    private let edited = TripParticipantPrefs(
        skipVoiceConfirmation: false,
        saveLocationWhenMarkingPlates: true,
        showMyLocationOnLargeMap: false,
        trackMyLocationDuringTrip: false,
        source: .seededFromAccountDefaults
    )

    private func noSignInStore(_ defaults: UserDefaults) -> TripParticipantPrefsStore {
        TripParticipantPrefsStore(defaults: defaults, cloudAccess: SignedInCloudAccess(signedInUid: { nil }))
    }

    @Test func loadWithAnEmptyMemoryAppliesTheFallback() async {
        let store = noSignInStore(freshDefaults())
        let sessionId = UUID()
        await store.load(sessionId: sessionId, userId: "local-1", fallback: fallback)
        #expect(store.prefs(sessionId: sessionId, userId: "local-1") == fallback)
    }

    @Test func loadKeepsAnEntryAlreadyInMemory() async {
        let store = noSignInStore(freshDefaults())
        let sessionId = UUID()
        store.apply(sessionId: sessionId, userId: "local-1", prefs: edited)
        await store.load(sessionId: sessionId, userId: "local-1", fallback: fallback)
        #expect(store.prefs(sessionId: sessionId, userId: "local-1") == edited)
    }

    /// SRS L108 part 4 (replaces the pin of the old catch branch, which kept only an IN-MEMORY
    /// value): a value stored on the phone by another instance (an app restart) is kept when the
    /// read is skipped; the fallback is used only when nothing is stored.
    @Test func loadKeepsAValueStoredOnThePhoneWhenTheReadIsSkipped() async {
        let defaults = freshDefaults()
        let sessionId = UUID()
        TripParticipantPrefsStore(defaults: defaults).apply(sessionId: sessionId, userId: "local-1", prefs: edited)
        let store = noSignInStore(defaults)
        await store.load(sessionId: sessionId, userId: "local-1", fallback: fallback)
        #expect(store.prefs(sessionId: sessionId, userId: "local-1") == edited)
        #expect(TripParticipantPrefsStore(defaults: defaults).prefs(sessionId: sessionId, userId: "local-1") == edited)
    }

    @Test func saveKeepsTheLocalApply() async {
        let store = noSignInStore(freshDefaults())
        let sessionId = UUID()
        let before = store.revision
        await store.saveLocalAndRemote(sessionId: sessionId, userId: "local-1", prefs: edited)
        var expected = edited
        expected.source = .userEdit
        #expect(store.prefs(sessionId: sessionId, userId: "local-1") == expected)
        #expect(store.revision == before + 1)
    }

    @Test func theDefaultInitAllowsEverything() {
        let store = TripParticipantPrefsStore(defaults: freshDefaults())
        #expect(store.prefs(sessionId: UUID(), userId: "u1") == .default)
    }
}

// MARK: - Source pins (one guard per place)

@MainActor
struct NoSignInRequestGuardPinTests {

    /// The source with every line whose trimmed text starts with `//` removed.
    private static func code(_ path: String) throws -> String {
        let sources = try EgressTripwireTests.appSources()
        let source = try #require(sources[path], "missing \(path)")
        return source.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    private static func count(_ needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    private static func body(_ name: String, in source: String) throws -> String {
        try #require(SessionEndPathPinTests.functionBody(named: name, in: source), "missing func \(name)")
    }

    /// `first` occurs, `second` occurs, and `first` comes before `second`.
    private static func expectOrder(_ items: [String], in text: String, _ label: String) {
        var cursor = text.startIndex
        for item in items {
            guard let range = text.range(of: item, range: cursor..<text.endIndex) else {
                Issue.record("\(label): `\(item)` missing or out of order")
                return
            }
            cursor = range.upperBound
        }
    }

    @Test func theThreeProgressionListenersAreGated() throws {
        let cases: [(String, String)] = [
            ("Repositories/UserProgressionRepository.swift",
             #"ifAllowedBy: .live, .own, key: userId, place: "user_progression", includeMetadataChanges: true"#),
            ("Repositories/XpGrantRemoteRepository.swift",
             #"ifAllowedBy: .live, .own, key: userId, place: "xp_grants", replaysCachedCopy: false, includeMetadataChanges: true"#),
            ("Repositories/UserAchievementRemoteRepository.swift",
             #"ifAllowedBy: .live, .own, key: userId, place: "user_achievements", includeMetadataChanges: true"#),
        ]
        for (path, gated) in cases {
            let source = try Self.code(path)
            #expect(Self.count(gated, in: source) == 1, "\(path)")
            #expect(!source.contains(".addSnapshotListener(includeMetadataChanges: true, listener: onEvent)"), "\(path)")
        }
    }

    @Test func socialListenersAreGated() throws {
        let friends = try Self.code("Repositories/FriendshipRepository.swift")
        #expect(Self.count(".addSnapshotListener(", in: friends) == 2)
        #expect(Self.count(#".addSnapshotListener(ifAllowedBy: .live, .own, key: userId, place: "friends")"#, in: friends) == 2)

        let invites = try Self.code("Repositories/InviteRepository.swift")
        let personal = try Self.body("startListening", in: invites)
        #expect(Self.count(#".addSnapshotListener(ifAllowedBy: .live, .own, key: userId, place: "invites")"#, in: personal) == 2)
        let family = try Self.body("startListeningForFamily", in: invites)
        #expect(family.contains(".addSnapshotListener {"), "the family listener is not touched")

        let tripInvites = try Self.code("Repositories/TripInviteRepository.swift")
        #expect(Self.count(#".addSnapshotListener(ifAllowedBy: cloudAccess, .own, key: userId, place: "trip_invites")"#, in: tripInvites) == 2)
        #expect(tripInvites.contains(#".addSnapshotListener(ifAllowedBy: cloudAccess, .any, place: "trip_members")"#))
        #expect(tripInvites.contains("static let shared = TripInviteRepository(cloudAccess: .live)"))
        #expect(tripInvites.contains("cloudAccess: SignedInCloudAccess = .allowsEverything"))
        #expect(Self.count(".addSnapshotListener(", in: tripInvites) == 3)
    }

    @Test func statsAndProfilePinsAreGated() throws {
        let stats = try Self.code("Repositories/PublicLifetimeStatsRepository.swift")
        let ensure = try Self.body("ensureListening", in: stats)
        #expect(ensure.contains(#"ifAllowedBy: .live, mergedReason == .profile ? .own : .any, key: userId, place: "public_lifetime_stats""#))
        #expect(Self.count(".addSnapshotListener(", in: stats) == 1)

        let pins = try Self.code("Services/UserProfileListenCoordinator.swift")
        #expect(pins.contains(#".addSnapshotListener(ifAllowedBy: .live, .any, place: "users_pin")"#))
        #expect(Self.count(".addSnapshotListener(", in: pins) == 1)
    }

    @Test func userRepositoryReadsAreGatedBeforeTheRead() throws {
        let source = try Self.code("Repositories/UserRepository.swift")
        #expect(source.contains("static let shared = UserRepository(cloudAccess: .live)"))
        let reads: [(String, String)] = [
            ("fetchNotificationPrefs",
             #"guard cloudAccess.allows(.own, key: userId, place: "notification_prefs") else { throw NoSignInRequestSkipped() }"#),
            ("fetchGameDefaults",
             #"guard cloudAccess.allows(.own, key: userId, place: "game_defaults") else { throw NoSignInRequestSkipped() }"#),
            ("fetchParticipationDefaults",
             #"guard cloudAccess.allows(.own, key: userId, place: "participation_defaults") else { throw NoSignInRequestSkipped() }"#),
            ("refreshUsersFromFirestoreIfPresent",
             #"guard cloudAccess.allows(.any, place: "users_refresh") else { return }"#),
            ("fetchIsChildAccount",
             #"guard cloudAccess.allows(.any, place: "users_child_flag") else { return nil }"#),
            ("fetchHomeRegionId",
             #"guard cloudAccess.allows(.any, place: "users_home_region") else { return nil }"#),
            ("getUser",
             #"guard cloudAccess.allows(.any, place: "users_get") else { throw NoSignInRequestSkipped() }"#),
        ]
        for (name, guardText) in reads {
            let body = try Self.body(name, in: source)
            Self.expectOrder([guardText, ".getDocument()"], in: body, name)
        }
        let getUser = try Self.body("getUser", in: source)
        #expect(getUser.contains(#"place: "users_get") else { throw NoSignInRequestSkipped() }"#),
                "getUser throws like today's refused read (UserSyncExecutor retries on a throw)")
    }

    @Test func participantPrefsAreGated() throws {
        let source = try Self.code("Services/TripParticipantPrefsStore.swift")
        // SRS L108: `shared` also answers a trip with nothing cached from the phone copy.
        #expect(source.contains("static let shared = TripParticipantPrefsStore(cloudAccess: .live, noCacheAnswer: TripParticipantPrefsStore.phoneCopyOfAccountDefaults)"))
        let load = try Self.body("load", in: source)
        Self.expectOrder(
            ["do {",
             #"guard cloudAccess.allows(.own, key: userId, place: "participant_prefs_read") else { throw NoSignInRequestSkipped() }"#,
             "ref.getDocument()"],
            in: load, "load")
        let save = try Self.body("saveLocalAndRemote", in: source)
        Self.expectOrder(
            ["apply(", #"guard cloudAccess.allows(.any, place: "participant_prefs_call") else { return }"#,
             "guard !cloudSyncHoldProvider() else { return }", "httpsCallable("],
            in: save, "saveLocalAndRemote")
    }

    @Test func reconcileAndNameCheckAreGated() throws {
        let reconcile = try Self.code("Services/XpGrantReconcileService.swift")
        #expect(reconcile.contains("remoteCall ?? Self.noSignInGated(.live)"))

        let auth = try Self.code("Services/FirebaseAuthService.swift")
        let check = try Self.body("isUsernameTaken", in: auth)
        Self.expectOrder(
            ["isUsernameTakenLocally(", "guard isOnline",
             "guard SignedInCloudAccess.decision(.any, key: nil, signedInUid: auth.currentUser?.uid) else {",
             "return false", "do {", #"httpsCallable("isUserNameTaken")"#],
            in: check, "isUsernameTaken"
        )
    }

    @Test func theTraceAndTheLocalAnswerKeepTheirShape() throws {
        let policy = try Self.code("Services/SignedInCloudAccess.swift")
        #expect(!policy.contains("import Firebase"))
        let trace = try Self.body("traceSkip", in: policy)
        #expect(trace.contains(#""L105 skip place=\(place) check=\(check.rawValue)""#))

        let answer = try Self.code("Repositories/NoSignInLocalAnswer.swift")
        #expect(Self.count("metadata.isFromCache == true", in: answer) == 2)
        #expect(Self.count("source: .cache", in: answer) == 2)
        // Both Firestore overloads hand the caller's rule, check and key to the core unchanged.
        #expect(Self.count("access: access, check, key: key, place: place,", in: answer) == 2)
        #expect(answer.contains("static let live = SignedInCloudAccess(signedInUid: { Auth.auth().currentUser?.uid })"))
    }

    /// L105, the old family trip: one guard before both trip listeners, read from the uid the
    /// listeners are keyed to. Not the cache-replaying overload (it could feed a re-register loop
    /// through the hydration signal).
    @Test func tripListenersAreGatedBeforeRegistration() throws {
        let source = try Self.code("Services/TripCanonicalRemoteSyncService.swift")
        // The protocol declares the same name first; read the class's own function.
        let classStart = try #require(source.range(of: "final class TripCanonicalRemoteSyncService"))
        let start = try Self.body("startIncrementalListeningIfNeeded", in: String(source[classStart.lowerBound...]))
        Self.expectOrder(
            [#"TripEndSyncDiagnostics.log("listen: already registered"#, "return",
             "let listenerUserId = currentUserIdProvider()",
             "guard SignedInCloudAccess.decision(.any, key: nil, signedInUid: listenerUserId) else {",
             #"SignedInCloudAccess.traceSkip(place: "trip_listeners", check: .any)"#, "return",
             "Firestore.firestore()",
             ".addSnapshotListener { [weak self]"],
            in: start, "startIncrementalListeningIfNeeded")
        #expect(Self.count(".addSnapshotListener { [weak self]", in: start) == 2)
        #expect(Self.count("currentUserIdProvider()", in: start) == 1, "the uid is read once")
        #expect(!start.contains("ifAllowedBy"), "not the cache-replaying overload")
    }

    @Test func fairnessMarkIsGated() throws {
        let source = try Self.code("Services/FairnessAckWatermarkRemoteService.swift")
        #expect(source.contains("static let shared = FairnessAckWatermarkRemoteService(cloudAccess: .live)"))
        #expect(source.contains("cloudAccess: SignedInCloudAccess = .allowsEverything"))
        let read = try Self.body("fetchWatermark", in: source)
        Self.expectOrder(
            [#"guard cloudAccess.allows(.any, place: "fairness_mark_read") else { throw NoSignInRequestSkipped() }"#,
             "ref.getDocument()"],
            in: read, "fetchWatermark")
        let call = try Self.body("pushWatermark", in: source)
        Self.expectOrder(
            [#"guard cloudAccess.allows(.any, place: "fairness_mark_call") else { throw NoSignInRequestSkipped() }"#,
             "httpsCallable("],
            in: call, "pushWatermark")
    }
}

// MARK: - The real Firestore overloads (hosted: the app's Firebase configuration)

/// Calls the two `addSnapshotListener(ifAllowedBy:…)` overloads themselves, so a change that
/// stops handing the caller's rule, check or key to the core fails here. Every case is refused,
/// so the overload reads only the phone's cache (a path no test writes); nothing is sent.
@MainActor
struct NoSignInFirestoreOverloadTests {

    private final class Events {
        var count = 0
        var snapshots = 0
        var refusals = 0
    }

    private func path() -> String { "l105_overload_test_\(UUID().uuidString)" }

    @Test func documentOverloadRefusedByOwnGivesOneRefusal() async throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let events = Events()
        let registration = Firestore.firestore().collection(path()).document("u1")
            .addSnapshotListener(ifAllowedBy: SignedInCloudAccess(signedInUid: { nil }), .own,
                                 key: "u1", place: "test_doc") { snapshot, error in
                events.count += 1
                if snapshot != nil { events.snapshots += 1 }
                if error is NoSignInRequestSkipped { events.refusals += 1 }
            }
        defer { registration.remove() }
        #expect(registration is NoSignInLocalAnswer.Registration, "not attached live")
        await settle(until: { events.count > 0 })
        await settle(until: { false })
        #expect(events.count == 1)
        #expect(events.refusals == 1)
        #expect(events.snapshots == 0)
    }

    @Test func queryOverloadWithDefaultsRefusedByOwnGivesOneRefusal() async throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let events = Events()
        let registration = Firestore.firestore().collection(path()).whereField("userId", isEqualTo: "u1")
            .addSnapshotListener(ifAllowedBy: SignedInCloudAccess(signedInUid: { nil }), .own,
                                 key: "u1", place: "test_query") { snapshot, error in
                events.count += 1
                if snapshot != nil { events.snapshots += 1 }
                if error is NoSignInRequestSkipped { events.refusals += 1 }
            }
        defer { registration.remove() }
        #expect(registration is NoSignInLocalAnswer.Registration, "not attached live")
        await settle(until: { events.count > 0 })
        await settle(until: { false })
        #expect(events.count == 1)
        #expect(events.refusals == 1)
        #expect(events.snapshots == 0)
    }

    @Test func queryOverloadWithoutCachedCopyRefusesAnotherUidOutsideTheAttachCall() async throws {
        try #require(FirebaseApp.app() != nil, "Firebase is not configured in the test host")
        let events = Events()
        let registration = Firestore.firestore().collection(path())
            .addSnapshotListener(ifAllowedBy: SignedInCloudAccess(signedInUid: { "someone-else" }), .own,
                                 key: "u1", place: "test_query", replaysCachedCopy: false) { snapshot, error in
                events.count += 1
                if snapshot != nil { events.snapshots += 1 }
                if error is NoSignInRequestSkipped { events.refusals += 1 }
            }
        defer { registration.remove() }
        #expect(events.count == 0, "nothing arrives inside the attach call")
        #expect(registration is NoSignInLocalAnswer.Registration, "not attached live")
        await settle(until: { events.count > 0 })
        await settle(until: { false })
        #expect(events.count == 1)
        #expect(events.refusals == 1)
        #expect(events.snapshots == 0)
    }
}

// MARK: - UserRepository reads with no sign-in (decided before any request)

@MainActor
struct UserRepositoryNoSignInTests {

    private func repository(uid: String?) -> UserRepository {
        UserRepository(cloudAccess: SignedInCloudAccess(signedInUid: { uid }))
    }

    @Test(arguments: [nil, "someone-else"] as [String?])
    func theThreeOwnReadsThrowTheLocalRefusal(uid: String?) async {
        let repo = repository(uid: uid)
        await #expect(throws: NoSignInRequestSkipped.self) { _ = try await repo.fetchNotificationPrefs(userId: "u1") }
        await #expect(throws: NoSignInRequestSkipped.self) { _ = try await repo.fetchGameDefaults(userId: "u1") }
        await #expect(throws: NoSignInRequestSkipped.self) { _ = try await repo.fetchParticipationDefaults(userId: "u1") }
    }

    @Test func theChildFlagReadAnswersNil() async {
        #expect(await repository(uid: nil).fetchIsChildAccount(userId: "u1") == nil)
    }

    /// SRS L110: a member's home place, read for a text about that member, answers "not known".
    @Test func theHomePlaceReadAnswersNil() async {
        #expect(await repository(uid: nil).fetchHomeRegionId(userId: "u1") == nil)
    }

    @Test func getUserWithNoCacheThrowsTheLocalRefusal() async {
        let repo = repository(uid: nil)
        await #expect(throws: NoSignInRequestSkipped.self) { _ = try await repo.getUser(userId: "u1") }
    }

    @Test func theRefreshMergesNothingAndPostsNothing() async {
        final class Counter: @unchecked Sendable { var posted = 0 }
        let counter = Counter()
        let token = NotificationCenter.default.addObserver(
            forName: .userProfilesMerged, object: nil, queue: nil
        ) { _ in counter.posted += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        await repository(uid: nil).refreshUsersFromFirestoreIfPresent(userIds: ["l105-u1", "l105-u2"])
        await settle(until: { false })
        #expect(counter.posted == 0)
    }
}

// MARK: - Trip listeners of a kept multiplayer trip (no Firebase)

/// L105, the old family trip: a player whose sign-in ended still holds a multiplayer trip. With
/// no sign-in nothing is registered, so nothing is refused, retired, evicted or re-registered.
@MainActor
struct TripListenerNoSignInTests {

    private final class Signals { var count = 0 }

    private func unreachableFunctions() -> Functions {
        Issue.record("the trip listener gate must not reach the callable layer")
        return Functions.functions()
    }

    private func makeService(uid: @escaping () -> String?) -> TripCanonicalRemoteSyncService {
        let sync = TripCanonicalRemoteSyncService(
            tripSessionRepository: MockTripSessionRepository(),
            gameInstanceRepository: MockGameInstanceRepository(),
            tripActivityEventRepository: MockTripActivityEventRepository(),
            functions: unreachableFunctions()
        )
        sync.currentUserIdProvider = uid
        sync.evictionHandler = { _, _, _ in
            Issue.record("no eviction may run with no sign-in")
            return false
        }
        return sync
    }

    @Test func noSignInRegistersNoTripListener() async {
        let sync = makeService { nil }
        defer { sync.removeAllIncrementalListeners() }
        let signals = Signals()
        let token = sync.hydrationSignal.sink { _ in signals.count += 1 }
        defer { token.cancel() }
        let sessionId = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
        // Before any await: no server answer can reach the main actor yet, so a registration
        // would still be in the registry here (after the settle, today's refusal retires it).
        #expect(!sync.isIncrementallyListening(sessionId: sessionId), "nothing was registered")
        await settle(until: { false })

        #expect(!sync.isIncrementallyListening(sessionId: sessionId))
        #expect(signals.count == 0, "no hydration signal")
    }

    @Test func repeatedOpensWithNoSignInStayQuiet() async {
        let sync = makeService { nil }
        defer { sync.removeAllIncrementalListeners() }
        let signals = Signals()
        let token = sync.hydrationSignal.sink { _ in signals.count += 1 }
        defer { token.cancel() }
        let sessionId = UUID()

        for _ in 0..<3 {
            sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
            #expect(!sync.isIncrementallyListening(sessionId: sessionId), "nothing was registered")
            await settle(until: { false })
        }

        #expect(!sync.isIncrementallyListening(sessionId: sessionId))
        #expect(signals.count == 0)
    }

    /// Registering needs Firebase, so this pins the Firebase-free half: the skip leaves no state
    /// behind (the registry is the only thing that makes a later start a no-op, and it is empty),
    /// the re-assert's eligibility returns the trip for the new uid, and the guard lets it pass.
    @Test func aSignInAfterwardIsNotBlockedByTheEarlierSkip() {
        let box = UidBox()
        let sync = makeService { box.uid }
        defer { sync.removeAllIncrementalListeners() }
        let sessionId = UUID()

        sync.startIncrementalListeningIfNeeded(sessionId: sessionId)
        #expect(!sync.isIncrementallyListening(sessionId: sessionId))

        box.uid = "kid-1"
        let kept = TripSession(
            id: sessionId,
            name: "Family trip",
            status: .active,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdBy: "parent-1",
            startedAt: Date(timeIntervalSince1970: 1_700_000_100),
            participants: [
                TripParticipant(userId: "parent-1", role: .owner),
                TripParticipant(userId: "kid-1", role: .member),
            ]
        )
        let eligible = LiveTripListenerEligibility.sessionIdsNeedingListeners(
            sessions: [kept],
            userId: "kid-1",
            authenticatedUserId: sync.currentUserIdProvider(),
            isCloudSyncHeld: false
        )
        #expect(eligible == [sessionId])
        #expect(SignedInCloudAccess.decision(.any, key: nil, signedInUid: sync.currentUserIdProvider()))
        #expect(!sync.isIncrementallyListening(sessionId: sessionId), "nothing remembers the skip")
    }
}

// MARK: - The fairness mark (hosted: the app's Firebase configuration)

@MainActor
struct FairnessMarkNoSignInTests {

    private func noSignInService() -> FairnessAckWatermarkRemoteService {
        FairnessAckWatermarkRemoteService(cloudAccess: SignedInCloudAccess(signedInUid: { nil }))
    }

    @Test func theReadThrowsTheLocalRefusal() async {
        guard FirebaseApp.app() != nil else {
            Issue.record("Firebase is not configured in the test host; the service cannot be built")
            return
        }
        let service = noSignInService()
        await #expect(throws: NoSignInRequestSkipped.self) {
            _ = try await service.fetchWatermark(tripSessionId: UUID(), gameInstanceId: UUID(), userId: "kid-1")
        }
    }

    @Test func theCallThrowsTheLocalRefusal() async {
        guard FirebaseApp.app() != nil else {
            Issue.record("Firebase is not configured in the test host; the service cannot be built")
            return
        }
        let service = noSignInService()
        await #expect(throws: NoSignInRequestSkipped.self) {
            try await service.pushWatermark(tripSessionId: UUID(), gameInstanceId: UUID(), lastAckAt: Date())
        }
    }

    /// The pure decision only: a signed-in player passes both places (no request is made here).
    @Test func aSignedInPlayerIsNotStopped() {
        let access = SignedInCloudAccess(signedInUid: { "kid-1" })
        #expect(access.allows(.any, place: "fairness_mark_read"))
        #expect(access.allows(.any, place: "fairness_mark_call"))
    }
}
