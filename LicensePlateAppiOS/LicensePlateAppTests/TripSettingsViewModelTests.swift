//
//  TripSettingsViewModelTests.swift
//  LicensePlateAppTests
//
//  Step 6.9.3.1 — TripSettingsViewModel routes trip delete to TripSessionLifecycleService only.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct TripSettingsViewModelTests {

    @Test func deleteTripUsesCancelSessionAndDoesNotResetGame() throws {
        let sessionId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "T",
            status: .active,
            createdAt: Date(),
            createdBy: "u1",
            startedAt: Date(),
            participants: []
        )
        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let tripLifecycle = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "u1", userName: "U", firebaseUID: "u1")

        let viewModel = TripSettingsViewModel(
            session: session,
            tripSessionRepository: sessionRepo,
            lifecycleService: tripLifecycle,
            authService: auth
        )

        try viewModel.deleteTrip()

        #expect(tripLifecycle.cancelSessionCallCount == 1)
        #expect(tripLifecycle.cancelSessionIds == [sessionId])
    }

    @Test func endTripUsesTripLifecycleService() throws {
        let sessionId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "T",
            status: .active,
            createdAt: Date(),
            createdBy: "u1",
            startedAt: Date(),
            participants: []
        )
        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let tripLifecycle = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "u1", userName: "U", firebaseUID: "u1")

        let viewModel = TripSettingsViewModel(
            session: session,
            tripSessionRepository: sessionRepo,
            lifecycleService: tripLifecycle,
            authService: auth
        )

        try viewModel.endTrip()

        #expect(tripLifecycle.endTripCallCount == 1)
        #expect(tripLifecycle.endTripSessionIds == [sessionId])
    }

    /// SRS L108: when the per-trip read fails (here refused: no sign-in) and the account
    /// defaults have not loaded yet, the trip falls back to the phone's copy of the defaults,
    /// not to the built-in all-ON values.
    @Test func aFailedPrefsReadBeforeTheAccountLoadFallsBackToThePhoneCopy() async {
        let sessionId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "T",
            status: .active,
            createdAt: Date(),
            createdBy: "u1",
            startedAt: Date(),
            participants: []
        )
        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "u1", userName: "U", firebaseUID: "u1")

        let suite = "test.L108.fallback.\(UUID().uuidString)"
        let phone = UserDefaults(suiteName: suite)!
        phone.removePersistentDomain(forName: suite)
        NewTripDefaultsBootstrap.registerFactoryDefaults(using: phone)
        phone.set(false, forKey: NewTripDefaultsKeys.trackMyLocationDuringTrip)
        phone.set(false, forKey: NewTripDefaultsKeys.saveLocationWhenMarkingPlates)
        // Never loaded: no `load(userId:)` call.
        let appPrefs = AppPrefsStore(
            userRepository: .shared,
            localDefaultsStore: UserDefaultsNewTripDefaultsStore(defaults: phone)
        )
        let prefsStore = TripParticipantPrefsStore(
            defaults: phone,
            cloudAccess: SignedInCloudAccess(signedInUid: { nil })
        )

        let viewModel = TripSettingsViewModel(
            session: session,
            tripSessionRepository: sessionRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            authService: auth,
            prefsStore: prefsStore,
            appPrefsStore: appPrefs
        )
        await viewModel.loadParticipantPrefs()

        #expect(viewModel.participantPrefs.trackMyLocationDuringTrip == false)
        #expect(viewModel.participantPrefs.saveLocationWhenMarkingPlates == false)
        #expect(viewModel.participantPrefs.showMyLocationOnLargeMap == true)
        #expect(prefsStore.prefs(sessionId: sessionId, userId: "u1").trackMyLocationDuringTrip == false)
    }

    /// SRS L108 part 4: a Trip settings edit is stored WITH its "not uploaded yet" mark before
    /// the upload Task runs, so an app killed right after an offline edit keeps the edit at the
    /// next load instead of taking the server's older record.
    @Test func anEditIsMarkedPendingBeforeItsUploadTaskRuns() {
        let sessionId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "T",
            status: .active,
            createdAt: Date(),
            createdBy: "u1",
            startedAt: Date(),
            participants: []
        )
        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "u1", userName: "U", firebaseUID: "u1")
        let suite = "test.L108.pendingEdit.\(UUID().uuidString)"
        let phone = UserDefaults(suiteName: suite)!
        phone.removePersistentDomain(forName: suite)
        let prefsStore = TripParticipantPrefsStore(
            defaults: phone,
            cloudAccess: SignedInCloudAccess(signedInUid: { nil })
        )
        let viewModel = TripSettingsViewModel(
            session: session,
            tripSessionRepository: sessionRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            authService: auth,
            prefsStore: prefsStore
        )

        viewModel.participantPrefs.trackMyLocationDuringTrip = false
        viewModel.persistParticipantPrefs()

        // No await: the upload Task has not run yet.
        #expect(prefsStore.isPendingUpload(sessionId: sessionId, userId: "u1"))
        #expect(prefsStore.storedPrefs(sessionId: sessionId, userId: "u1")?.trackMyLocationDuringTrip == false)
    }
}
