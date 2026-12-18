//
//  CreatorTripPrefsAtCreateTests.swift
//  LicensePlateAppTests
//
//  SRS L108 part 3: the New Trip screen's switches are applied to the trip at Create and passed
//  in the create call. Before part 3, `GameSetupViewModel.createTrip` used only the trip name and
//  "start trip right away" from the draft; the four per-trip switches and the two map-display
//  switches did nothing.
//

import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

@MainActor
struct CreatorTripPrefsAtCreateTests {

    /// Records the two-key map-display write and any full save.
    private final class RecordingNewTripDefaultsStore: NewTripDefaultsStoring {
        let snapshot: NewTripDefaults
        var savedSnapshots: [NewTripDefaults] = []
        var mapDisplayWrites: [(large: Bool, small: Bool)] = []
        init(snapshot: NewTripDefaults) { self.snapshot = snapshot }
        func load() -> NewTripDefaults { snapshot }
        func save(_ snapshot: NewTripDefaults) { savedSnapshots.append(snapshot) }
        func saveActiveTripMapDisplay(large: Bool, small: Bool) { mapDisplayWrites.append((large, small)) }
    }

    /// Records what the per-trip store holds for the creator at the moment the trip starts.
    @MainActor
    private final class StartSpyLifecycle: TripSessionLifecycleServiceProtocol {
        let store: TripParticipantPrefsStore
        var storedAtStart: [TripParticipantPrefs?] = []
        init(store: TripParticipantPrefsStore) { self.store = store }
        func startTrip(sessionId: UUID, actorId: String) throws {
            storedAtStart.append(store.storedPrefs(sessionId: sessionId, userId: actorId))
        }
        func endTrip(sessionId: UUID, endedBy: String?) throws {}
        func cancelSession(sessionId: UUID, cancelledBy: String?) throws {}
        func applyRemoteTripEnded(sessionId: UUID, endedBy: String?, endedAt: Date?) throws -> Bool { false }
        func reconcileRemoteTripEndedFromEventLog(userId: String?) throws -> [TripEndedRemotelyInfo] { [] }
    }

    private func freshDefaults() -> UserDefaults {
        let name = "test.L108.create.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
    }

    private func wireRepositories(_ ctx: ModelContext) {
        TripSessionRepository.shared.setModelContext(ctx)
        GameInstanceRepository.shared.setModelContext(ctx)
        TripActivityEventRepository.shared.setModelContext(ctx)
    }

    private func signedInAuth(_ ctx: ModelContext, userId: String = "user1") throws -> FirebaseAuthService {
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: userId, userName: "User", firebaseUID: userId)
        ctx.insert(auth.currentUser!)
        try ctx.save()
        return auth
    }

    private static let phoneCopy = NewTripDefaults(
        includeUS: true,
        includeCanada: true,
        includeMexico: true,
        startTripRightAway: false,
        skipVoiceConfirmation: false,
        holdToTalk: true,
        saveLocationWhenMarkingPlates: true,
        showMyLocationOnLargeMap: true,
        trackMyLocationDuringTrip: true,
        showMyActiveTripOnLargeMap: true,
        showMyActiveTripOnSmallMap: true
    )

    /// The New Trip screen after the player changed the switches away from the phone copy.
    private func draft(
        startTripRightAway: Bool = false,
        showMyActiveTripOnLargeMap: Bool = false,
        showMyActiveTripOnSmallMap: Bool = true
    ) -> TripSetupDraft {
        TripSetupDraft(
            tripName: "Trip",
            selectedPassengerIds: [],
            startTripRightAway: startTripRightAway,
            skipVoiceConfirmation: true,
            holdToTalk: true,
            saveLocationWhenMarkingPlates: false,
            showMyLocationOnLargeMap: false,
            trackMyLocationDuringTrip: false,
            showMyActiveTripOnLargeMap: showMyActiveTripOnLargeMap,
            showMyActiveTripOnSmallMap: showMyActiveTripOnSmallMap
        )
    }

    private static let draftPrefs = TripParticipantPrefs(
        skipVoiceConfirmation: true,
        saveLocationWhenMarkingPlates: false,
        showMyLocationOnLargeMap: false,
        trackMyLocationDuringTrip: false,
        source: .userEdit
    )

    private func viewModel(
        draft: TripSetupDraft,
        auth: FirebaseAuthService,
        prefsStore: TripParticipantPrefsStore,
        defaultsStore: NewTripDefaultsStoring,
        lifecycle: TripSessionLifecycleServiceProtocol? = nil,
        gate: TripEntitlementGate = .shared
    ) -> GameSetupViewModel {
        let vm = GameSetupViewModel(
            context: .newTrip(draft),
            tripSessionRepository: TripSessionRepository.shared,
            gameInstanceRepository: GameInstanceRepository.shared,
            lifecycleService: lifecycle ?? MockTripSessionLifecycleService(),
            tripEntitlementGate: gate,
            authService: auth,
            newTripDefaultsStore: defaultsStore,
            competitiveModeAccess: .allowed,
            participantPrefsStore: prefsStore
        )
        vm.selectedGameTypes = [.licensePlate]
        vm.includeUS = true
        return vm
    }

    private static func storedKeys(_ defaults: UserDefaults) -> [String] {
        defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("tripParticipantPrefs.") }
    }

    // MARK: - (a) the four per-trip switches

    @Test func createTripStoresTheNewTripSwitchesForTheCreator() throws {
        let ctx = ModelContext(try makeContainer())
        wireRepositories(ctx)
        let auth = try signedInAuth(ctx)
        let store = TripParticipantPrefsStore(defaults: freshDefaults())
        let vm = viewModel(
            draft: draft(),
            auth: auth,
            prefsStore: store,
            defaultsStore: RecordingNewTripDefaultsStore(snapshot: Self.phoneCopy)
        )

        let session = try vm.createTrip()

        #expect(store.storedPrefs(sessionId: session.id, userId: "user1") == Self.draftPrefs)
        // SRS L108 part 4 (D4): "not uploaded yet" until the server holds these values.
        #expect(store.isPendingUpload(sessionId: session.id, userId: "user1"))
        // The resolver's source of truth answers from it too (not from the phone copy).
        #expect(store.prefs(sessionId: session.id, userId: "user1") == Self.draftPrefs)
    }

    @Test func theSwitchesAreStoredBeforeTheTripStarts() throws {
        let ctx = ModelContext(try makeContainer())
        wireRepositories(ctx)
        let auth = try signedInAuth(ctx)
        let store = TripParticipantPrefsStore(defaults: freshDefaults())
        let spy = StartSpyLifecycle(store: store)
        let vm = viewModel(
            draft: draft(startTripRightAway: true),
            auth: auth,
            prefsStore: store,
            defaultsStore: RecordingNewTripDefaultsStore(snapshot: Self.phoneCopy),
            lifecycle: spy
        )

        _ = try vm.createTrip()

        #expect(spy.storedAtStart == [Self.draftPrefs])
    }

    @Test func aCreateWithNoGameStoresNothingAndWritesNoMapDisplay() throws {
        let ctx = ModelContext(try makeContainer())
        wireRepositories(ctx)
        let auth = try signedInAuth(ctx)
        let defaults = freshDefaults()
        let store = TripParticipantPrefsStore(defaults: defaults)
        let display = RecordingNewTripDefaultsStore(snapshot: Self.phoneCopy)
        let vm = viewModel(draft: draft(), auth: auth, prefsStore: store, defaultsStore: display)
        vm.selectedGameTypes = []

        #expect(throws: CombinedTripSetupError.self) { _ = try vm.createTrip() }
        #expect(Self.storedKeys(defaults).isEmpty)
        #expect(display.mapDisplayWrites.isEmpty)
        #expect(display.savedSnapshots.isEmpty)
    }

    @Test func aCreateRefusedByTheTripLimitStoresNothingAndWritesNoMapDisplay() throws {
        let ctx = ModelContext(try makeContainer())
        wireRepositories(ctx)
        let userId = "limit-user"
        let auth = try signedInAuth(ctx, userId: userId)
        try TripSessionRepository.shared.create(session: TripSession(
            id: UUID(),
            name: "Existing",
            status: .created,
            createdAt: Date(),
            createdBy: userId,
            participants: [TripParticipant(userId: userId, role: .owner, joinedAt: Date())]
        ))
        let entitlementService = EntitlementService(revenueCatBridge: MockRevenueCatBridge(tier: .guest))
        entitlementService.setCurrentUserId(userId)
        let gate = TripEntitlementGate(
            tripSessionRepository: TripSessionRepository.shared,
            entitlementService: entitlementService,
            analytics: AnalyticsLoggingSpy()
        )
        let defaults = freshDefaults()
        let store = TripParticipantPrefsStore(defaults: defaults)
        let display = RecordingNewTripDefaultsStore(snapshot: Self.phoneCopy)
        let vm = viewModel(draft: draft(), auth: auth, prefsStore: store, defaultsStore: display, gate: gate)

        #expect(throws: TripEntitlementGateError.self) { _ = try vm.createTrip() }
        #expect(Self.storedKeys(defaults).isEmpty)
        #expect(display.mapDisplayWrites.isEmpty)
    }

    // MARK: - (c) the two phone-wide map-display switches

    @Test func theActiveTripMapSwitchesAreWrittenPhoneWideAtCreate() throws {
        let ctx = ModelContext(try makeContainer())
        wireRepositories(ctx)
        let auth = try signedInAuth(ctx)
        let display = RecordingNewTripDefaultsStore(snapshot: Self.phoneCopy)
        let vm = viewModel(
            draft: draft(showMyActiveTripOnLargeMap: false, showMyActiveTripOnSmallMap: true),
            auth: auth,
            prefsStore: TripParticipantPrefsStore(defaults: freshDefaults()),
            defaultsStore: display
        )

        _ = try vm.createTrip()

        #expect(display.mapDisplayWrites.count == 1)
        #expect(display.mapDisplayWrites.first?.large == false)
        #expect(display.mapDisplayWrites.first?.small == true)
        // No full snapshot save: the New Trip/Game Defaults are not rewritten.
        #expect(display.savedSnapshots.isEmpty)
    }

    /// The real store writes only the two keys `TripSettingsView` and the maps read; the other nine
    /// values keep relying on the registered factory values (nothing new is persisted for them).
    @Test func theUserDefaultsStoreWritesOnlyTheTwoMapKeys() {
        let name = "test.L108.mapKeys.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        NewTripDefaultsBootstrap.registerFactoryDefaults(using: defaults)
        let store = UserDefaultsNewTripDefaultsStore(defaults: defaults)

        store.saveActiveTripMapDisplay(large: false, small: true)

        let persisted = defaults.persistentDomain(forName: name) ?? [:]
        #expect(Set(persisted.keys) == [
            NewTripDefaultsKeys.showMyActiveTripOnLargeMap,
            NewTripDefaultsKeys.showMyActiveTripOnSmallMap,
        ])
        #expect(store.load().showMyActiveTripOnLargeMap == false)
        #expect(store.load().showMyActiveTripOnSmallMap == true)
        #expect(store.load().includeUS == true)
        #expect(store.load().trackMyLocationDuringTrip == true)
    }

    // MARK: - Quick solo

    @Test func quickSoloStoresThePhoneCopyBeforeTheTripStarts() throws {
        let ctx = ModelContext(try makeContainer())
        wireRepositories(ctx)
        let auth = try signedInAuth(ctx, userId: "solo-user")
        var copy = Self.phoneCopy
        copy.trackMyLocationDuringTrip = false
        copy.saveLocationWhenMarkingPlates = false
        let store = TripParticipantPrefsStore(defaults: freshDefaults())
        let spy = StartSpyLifecycle(store: store)
        let service = QuickSoloTripService(
            tripSessionRepository: TripSessionRepository.shared,
            gameInstanceRepository: GameInstanceRepository.shared,
            lifecycleService: spy,
            newTripDefaultsStore: RecordingNewTripDefaultsStore(snapshot: copy),
            participantPrefsStore: store
        )

        let intent = try service.createAndStartQuickSoloTrip(authService: auth)

        let expected = copy.participationDefaults.asParticipantPrefs()
        #expect(store.storedPrefs(sessionId: intent.sessionId, userId: "solo-user") == expected)
        #expect(spy.storedAtStart == [expected])
    }

    // MARK: - (b) the create call

    @Test func ownerParticipantPrefsToSendTable() {
        let stored = Self.draftPrefs
        typealias S = TripCanonicalRemoteSyncService
        #expect(S.ownerParticipantPrefsToSend(createdBy: "u1", signedInUid: "u1", stored: stored) == stored)
        // A passenger (or a re-keyed identity) never sends it: the server seeds as before.
        #expect(S.ownerParticipantPrefsToSend(createdBy: "u1", signedInUid: "u2", stored: stored) == nil)
        #expect(S.ownerParticipantPrefsToSend(createdBy: nil, signedInUid: "u1", stored: stored) == nil)
        // No sign-in: no field.
        #expect(S.ownerParticipantPrefsToSend(createdBy: "u1", signedInUid: nil, stored: stored) == nil)
        #expect(S.ownerParticipantPrefsToSend(createdBy: "", signedInUid: "", stored: stored) == nil)
        // Nothing stored on this phone: no field.
        #expect(S.ownerParticipantPrefsToSend(createdBy: "u1", signedInUid: "u1", stored: nil) == nil)
    }

    /// The publish reads the store for (this trip, the signed-in player): a stored value is sent
    /// to its creator's publish; a passenger, no sign-in, another trip or nothing stored sends none.
    @Test func ownerParticipantPrefsToSendReadsTheStore() {
        let store = TripParticipantPrefsStore(defaults: freshDefaults(), noCacheAnswer: { Self.draftPrefs })
        let sessionId = UUID()
        typealias S = TripCanonicalRemoteSyncService
        // Nothing stored: no field (the no-cache answer is never sent).
        #expect(S.ownerParticipantPrefsToSend(store: store, sessionId: sessionId, createdBy: "u1", signedInUid: "u1") == nil)

        store.apply(sessionId: sessionId, userId: "u1", prefs: Self.draftPrefs)
        #expect(S.ownerParticipantPrefsToSend(store: store, sessionId: sessionId, createdBy: "u1", signedInUid: "u1") == Self.draftPrefs)
        #expect(S.ownerParticipantPrefsToSend(store: store, sessionId: sessionId, createdBy: "u1", signedInUid: "u2") == nil)
        #expect(S.ownerParticipantPrefsToSend(store: store, sessionId: sessionId, createdBy: "u1", signedInUid: nil) == nil)
        #expect(S.ownerParticipantPrefsToSend(store: store, sessionId: UUID(), createdBy: "u1", signedInUid: "u1") == nil)
    }

    /// The field is a SIBLING of `session` (never inside the gameplay payload), set before the
    /// client metadata is added, like `clientMetadata` itself.
    @Test func thePublishSendsThePrefsBesideTheSession() throws {
        let sources = try EgressTripwireTests.appSources()
        let sync = try #require(sources["Services/TripCanonicalRemoteSyncService.swift"])
        let body = try #require(SessionEndPathPinTests.functionBody(named: "publishFullSessionBody", in: sync))
        let order = [
            "guard !cloudSyncHoldProvider() else { return }",
            #""games": gamesArr,"#,
            "Self.ownerParticipantPrefsToSend(",
            "store: prefsStore,",
            "sessionId: sessionId,",
            "createdBy: session.createdBy,",
            "signedInUid: signedInUid",
            #"request["ownerParticipantPrefs"] = ownerPrefs.callablePrefsMap"#,
            "fn.call(request.addingClientMetadata())",
        ]
        var cursor = body.startIndex
        for item in order {
            let range = try #require(body.range(of: item, range: cursor..<body.endIndex), "missing or out of order: \(item)")
            cursor = range.upperBound
        }
        let wire = try #require(sources["Model/TripCanonicalWireDTOs.swift"])
        #expect(!wire.contains("ownerParticipantPrefs"))
        #expect(!wire.contains("participantPrefs"))
    }
}
