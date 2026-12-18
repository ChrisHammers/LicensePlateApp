//
//  AccountPrefsLoadAtSignInTests.swift
//  LicensePlateAppTests
//
//  SRS L108 part 5: the account's New Trip/Game Defaults and notification switches are fetched
//  at sign-in (`ContentView.handleCurrentUserIdChange`), not only when Home appears. Two loads can
//  now run at once (Home's and the sign-in one), and a load can outlive its identity (sign-out,
//  or another sign-in, while it waits). The LAST started load wins; a load overtaken by a later
//  load or by the sign-out reset writes nothing.
//

import Foundation
import Testing
@testable import LicensePlateApp

/// Answers the account reads from a table and can hold one account's reads open.
@MainActor
private final class HeldUserRepository: UserRepository {
    var gameResults: [String: GameDefaultsFetchResult] = [:]
    var participationResults: [String: ParticipationDefaultsFetchResult] = [:]
    var notificationResults: [String: NotificationPrefs] = [:]
    var heldUserIds: Set<String> = []
    private(set) var updateCalls: [String] = []
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    func waitingCount(_ userId: String) -> Int { waiters[userId]?.count ?? 0 }

    func release(_ userId: String) {
        heldUserIds.remove(userId)
        let parked = waiters.removeValue(forKey: userId) ?? []
        parked.forEach { $0.resume() }
    }

    /// The real reads refuse before any request when the id is not the signed-in one.
    private func refuseLikeTheRealRead(_ userId: String, place: String) throws {
        guard wouldSendOwnRequest(userId: userId, place: place) else { throw NoSignInRequestSkipped() }
    }

    private func waitIfHeld(_ userId: String) async {
        guard heldUserIds.contains(userId) else { return }
        await withCheckedContinuation { continuation in
            waiters[userId, default: []].append(continuation)
        }
    }

    override func fetchGameDefaults(userId: String) async throws -> GameDefaultsFetchResult {
        try refuseLikeTheRealRead(userId, place: "game_defaults")
        await waitIfHeld(userId)
        return gameResults[userId] ?? GameDefaultsFetchResult(defaults: .default, cloudMapPresent: true)
    }

    override func fetchParticipationDefaults(userId: String) async throws -> ParticipationDefaultsFetchResult {
        try refuseLikeTheRealRead(userId, place: "participation_defaults")
        await waitIfHeld(userId)
        return participationResults[userId] ?? ParticipationDefaultsFetchResult(defaults: .default, cloudMapPresent: true)
    }

    override func fetchNotificationPrefs(userId: String) async throws -> NotificationPrefs {
        try refuseLikeTheRealRead(userId, place: "notification_prefs")
        await waitIfHeld(userId)
        return notificationResults[userId] ?? .default
    }

    override func updateGameDefaults(userId: String, defaults: GameDefaults) async throws {
        updateCalls.append("game:\(userId)")
    }

    override func updateParticipationDefaults(userId: String, defaults: ParticipationDefaults) async throws {
        updateCalls.append("participation:\(userId)")
    }
}

@MainActor
struct AccountPrefsLoadAtSignInTests {

    private func phoneCopy() -> (UserDefaults, UserDefaultsNewTripDefaultsStore) {
        let name = "test.L108.signIn.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        NewTripDefaultsBootstrap.registerFactoryDefaults(using: defaults)
        return (defaults, UserDefaultsNewTripDefaultsStore(defaults: defaults))
    }

    private static let trackOff = ParticipationDefaults(
        skipVoiceConfirmation: true,
        saveLocationWhenMarkingPlates: false,
        showMyLocationOnLargeMap: true,
        trackMyLocationDuringTrip: false
    )
    private static let mexicoOff = UserRepository.GameDefaults(
        includeUS: true, includeCanada: true, includeMexico: false, startTripRightAway: false
    )

    /// Lets the started load run until it parks on the held read.
    private func waitUntilParked(_ repo: HeldUserRepository, _ userId: String) async {
        for _ in 0..<200 where repo.waitingCount(userId) == 0 {
            await Task.yield()
        }
        #expect(repo.waitingCount(userId) == 1, "the load reached the held read")
    }

    @Test func aLoadThatEndsAfterSignOutWritesNothing() async {
        let (_, local) = phoneCopy()
        let before = local.load()
        let repo = HeldUserRepository()
        repo.heldUserIds = ["A"]
        repo.gameResults["A"] = .init(defaults: Self.mexicoOff, cloudMapPresent: true)
        repo.participationResults["A"] = .init(defaults: Self.trackOff, cloudMapPresent: true)
        let store = AppPrefsStore(userRepository: repo, localDefaultsStore: local)

        let load = Task { await store.load(userId: "A") }
        await waitUntilParked(repo, "A")
        store.resetToDefaults()  // sign-out purge
        repo.release("A")
        await load.value

        #expect(local.load() == before)
        #expect(store.participationDefaults == before.participationDefaults)
        #expect(store.gameDefaults == before.gameDefaults)
        #expect(store.isLoading == false)
        #expect(repo.updateCalls.isEmpty)
    }

    /// A stale load must not upload this phone's copy into the old account either (migrate branch).
    @Test func aStaleLoadDoesNotMigrateThePhoneCopyIntoTheOldAccount() async {
        let (_, local) = phoneCopy()
        let repo = HeldUserRepository()
        repo.heldUserIds = ["A"]
        repo.gameResults["A"] = .init(defaults: .default, cloudMapPresent: false)
        repo.participationResults["A"] = .init(defaults: .default, cloudMapPresent: false)
        let store = AppPrefsStore(userRepository: repo, localDefaultsStore: local)

        let load = Task { await store.load(userId: "A") }
        await waitUntilParked(repo, "A")
        store.resetToDefaults()
        repo.release("A")
        await load.value

        #expect(repo.updateCalls.isEmpty)
    }

    @Test func theLaterLoadWins() async {
        let (_, local) = phoneCopy()
        let repo = HeldUserRepository()
        repo.heldUserIds = ["A"]
        repo.gameResults["A"] = .init(defaults: .default, cloudMapPresent: true)
        repo.participationResults["A"] = .init(defaults: .default, cloudMapPresent: true)
        repo.gameResults["B"] = .init(defaults: Self.mexicoOff, cloudMapPresent: true)
        repo.participationResults["B"] = .init(defaults: Self.trackOff, cloudMapPresent: true)
        let store = AppPrefsStore(userRepository: repo, localDefaultsStore: local)

        let loadA = Task { await store.load(userId: "A") }
        await waitUntilParked(repo, "A")
        await store.load(userId: "B")
        repo.release("A")
        await loadA.value

        #expect(local.load().participationDefaults == Self.trackOff)
        #expect(local.load().gameDefaults == Self.mexicoOff)
        #expect(store.participationDefaults == Self.trackOff)
        #expect(store.gameDefaults == Self.mexicoOff)
        #expect(repo.updateCalls.isEmpty)
    }

    @Test func noSignInLoadWritesNothing() async {
        let (_, local) = phoneCopy()
        local.save({ var s = local.load(); s.trackMyLocationDuringTrip = false; return s }())
        let before = local.load()
        let store = AppPrefsStore(
            userRepository: UserRepository(cloudAccess: SignedInCloudAccess(signedInUid: { nil })),
            localDefaultsStore: local
        )
        await store.load(userId: "local-1")
        #expect(local.load() == before)
        #expect(store.participationDefaults == before.participationDefaults)
        // Part 5 fix: the load returns before it starts, so nothing is set (no screen reads it).
        #expect(store.lastErrorMessage == nil)
        #expect(store.isLoading == false)
    }

    /// Part 5 fix: B is signed in and B's load waits on its read; a late load for A (a Task of
    /// A's sign-in that reached the load after B signed in) sends nothing and does not take over.
    @Test func aLoadForAnIdThatIsNotSignedInDoesNotTakeOver() async {
        let (_, local) = phoneCopy()
        let before = local.load()
        let repo = HeldUserRepository(cloudAccess: SignedInCloudAccess(signedInUid: { "B" }))
        repo.heldUserIds = ["B"]
        let forA = UserRepository.GameDefaults(includeUS: false, includeCanada: false, includeMexico: true, startTripRightAway: true)
        repo.gameResults["A"] = .init(defaults: forA, cloudMapPresent: true)
        repo.participationResults["A"] = .init(defaults: .default, cloudMapPresent: true)
        repo.gameResults["B"] = .init(defaults: Self.mexicoOff, cloudMapPresent: true)
        repo.participationResults["B"] = .init(defaults: Self.trackOff, cloudMapPresent: true)
        let store = AppPrefsStore(userRepository: repo, localDefaultsStore: local)
        #expect(before.gameDefaults != Self.mexicoOff && before.participationDefaults != Self.trackOff)

        let loadB = Task { await store.load(userId: "B") }
        await waitUntilParked(repo, "B")
        await store.load(userId: "A")
        #expect(store.isLoading == true, "B's load is still the running one")
        repo.release("B")
        await loadB.value

        #expect(store.gameDefaults == Self.mexicoOff)
        #expect(store.participationDefaults == Self.trackOff)
        #expect(local.load().gameDefaults == Self.mexicoOff)
        #expect(local.load().participationDefaults == Self.trackOff)
        #expect(store.isLoading == false)
        #expect(store.lastErrorMessage == nil)
        #expect(store.gameDefaults != forA && local.load().gameDefaults != forA)
        #expect(repo.updateCalls.isEmpty)
    }

    @Test func aNotificationPrefsLoadForAnIdThatIsNotSignedInDoesNotTakeOver() async {
        let repo = HeldUserRepository(cloudAccess: SignedInCloudAccess(signedInUid: { "B" }))
        repo.heldUserIds = ["B"]
        var forA = UserRepository.NotificationPrefs.default
        forA.friend = false
        repo.notificationResults["A"] = forA
        var forB = UserRepository.NotificationPrefs.default
        forB.promotionsAndNews = !forB.promotionsAndNews
        repo.notificationResults["B"] = forB
        let store = NotificationPrefsStore(userRepository: repo)

        let loadB = Task { await store.load(userId: "B") }
        await waitUntilParked(repo, "B")
        await store.load(userId: "A")
        #expect(store.isLoading == true, "B's load is still the running one")
        repo.release("B")
        await loadB.value

        #expect(store.prefs == forB)
        #expect(store.prefs != forA)
        #expect(store.isLoading == false)
        #expect(store.lastErrorMessage == nil)
    }

    @Test func aNotificationPrefsLoadThatEndsAfterSignOutIsDropped() async {
        let repo = HeldUserRepository()
        repo.heldUserIds = ["A"]
        var allOff = UserRepository.NotificationPrefs.default
        allOff.friend = false
        allOff.tripInvite = false
        repo.notificationResults["A"] = allOff
        let store = NotificationPrefsStore(userRepository: repo)

        let load = Task { await store.load(userId: "A") }
        await waitUntilParked(repo, "A")
        store.resetToDefaults()
        repo.release("A")
        await load.value

        #expect(store.prefs == .default)
        #expect(store.isLoading == false)
    }

    @Test func theLaterNotificationPrefsLoadWins() async {
        let repo = HeldUserRepository()
        repo.heldUserIds = ["A"]
        var forB = UserRepository.NotificationPrefs.default
        forB.promotionsAndNews = !forB.promotionsAndNews
        repo.notificationResults["B"] = forB
        let store = NotificationPrefsStore(userRepository: repo)

        let loadA = Task { await store.load(userId: "A") }
        await waitUntilParked(repo, "A")
        await store.load(userId: "B")
        repo.release("A")
        await loadA.value

        #expect(store.prefs == forB)
    }

    /// The identity change loads both, for a non-empty id only, in Home's order.
    @Test func signInLoadsTheAccountPrefs() throws {
        let sources = try EgressTripwireTests.appSources()
        let view = try #require(sources["App Shell/ContentView.swift"])
        let body = try #require(SessionEndPathPinTests.functionBody(named: "handleCurrentUserIdChange", in: view))
        let order = [
            "if let newUserId, !newUserId.isEmpty {",
            "await NotificationPrefsStore.shared.load(userId: newUserId)",
            "await AppPrefsStore.shared.load(userId: newUserId)",
            "} else {",
        ]
        var cursor = body.startIndex
        for item in order {
            let range = try #require(body.range(of: item, range: cursor..<body.endIndex), "missing or out of order: \(item)")
            cursor = range.upperBound
        }
    }
}
