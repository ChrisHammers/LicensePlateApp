//
//  TripParticipantPrefsTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

struct TripParticipantPrefsTests {

    @Test func fromFirestoreMap_usesDefaultsForMissingKeys() {
        let prefs = TripParticipantPrefs.fromFirestoreMap(["skipVoiceConfirmation": true])
        #expect(prefs.skipVoiceConfirmation == true)
        #expect(prefs.saveLocationWhenMarkingPlates == true)
        #expect(prefs.showMyLocationOnLargeMap == true)
        #expect(prefs.trackMyLocationDuringTrip == true)
        #expect(prefs.source == .seededFromAccountDefaults)
    }

    @Test func fromFirestoreMap_parsesUserEditSource() {
        let prefs = TripParticipantPrefs.fromFirestoreMap([
            "skipVoiceConfirmation": false,
            "saveLocationWhenMarkingPlates": false,
            "showMyLocationOnLargeMap": false,
            "trackMyLocationDuringTrip": false,
            "source": "user_edit"
        ])
        #expect(prefs.source == .userEdit)
        #expect(prefs.saveLocationWhenMarkingPlates == false)
    }

    @Test func participationDefaults_asParticipantPrefs() {
        let defaults = ParticipationDefaults(
            skipVoiceConfirmation: true,
            saveLocationWhenMarkingPlates: false,
            showMyLocationOnLargeMap: true,
            trackMyLocationDuringTrip: false
        )
        let prefs = defaults.asParticipantPrefs()
        #expect(prefs.skipVoiceConfirmation == true)
        #expect(prefs.saveLocationWhenMarkingPlates == false)
        #expect(prefs.source == .seededFromAccountDefaults)
    }

    /// SRS L108: the phone snapshot's four participation values map one to one.
    @MainActor
    @Test func newTripDefaults_participationDefaultsMapsAllFour() {
        let snapshot = NewTripDefaults(
            includeUS: true, includeCanada: true, includeMexico: true, startTripRightAway: true,
            skipVoiceConfirmation: true, holdToTalk: true,
            saveLocationWhenMarkingPlates: false, showMyLocationOnLargeMap: true,
            trackMyLocationDuringTrip: false,
            showMyActiveTripOnLargeMap: true, showMyActiveTripOnSmallMap: true
        )
        #expect(snapshot.participationDefaults == ParticipationDefaults(
            skipVoiceConfirmation: true,
            saveLocationWhenMarkingPlates: false,
            showMyLocationOnLargeMap: true,
            trackMyLocationDuringTrip: false
        ))
        #expect(snapshot.gameDefaults == UserRepository.GameDefaults(
            includeUS: true, includeCanada: true, includeMexico: true, startTripRightAway: true
        ))
    }
}

@MainActor
struct TripParticipantPrefsStoreTests {

    @MainActor
    private final class AnswerBox {
        var value: TripParticipantPrefs
        init(_ value: TripParticipantPrefs) { self.value = value }
    }

    private static let trackOff = TripParticipantPrefs(
        skipVoiceConfirmation: false,
        saveLocationWhenMarkingPlates: false,
        showMyLocationOnLargeMap: true,
        trackMyLocationDuringTrip: false,
        source: .seededFromAccountDefaults
    )

    /// SRS L108: a trip with nothing cached gets the no-cache answer; it is read each time (not
    /// cached), and an apply wins over it.
    @Test func noCacheAnswerIsNotCachedAndAnApplyWins() {
        let name = "test.ParticipantPrefsStore.noCache.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let answer = AnswerBox(Self.trackOff)
        let store = TripParticipantPrefsStore(defaults: defaults, noCacheAnswer: { answer.value })
        let sessionId = UUID()
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == Self.trackOff)
        answer.value = .default
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == .default)
        #expect(defaults.dictionary(forKey: "tripParticipantPrefs.\(sessionId.uuidString).u1") == nil)

        var applied = Self.trackOff
        applied.source = .userEdit
        store.apply(sessionId: sessionId, userId: "u1", prefs: applied)
        answer.value = Self.trackOff
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == applied)
    }

    @Test func applyAndRead_roundTripsThroughUserDefaults() {
        let name = "test.ParticipantPrefsStore.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let store = TripParticipantPrefsStore(defaults: defaults)
        let sessionId = UUID()
        let prefs = TripParticipantPrefs(
            skipVoiceConfirmation: true,
            saveLocationWhenMarkingPlates: false,
            showMyLocationOnLargeMap: true,
            trackMyLocationDuringTrip: false,
            source: .userEdit
        )
        store.apply(sessionId: sessionId, userId: "u1", prefs: prefs)
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == prefs)
        #expect(store.prefs(sessionId: sessionId, userId: "u2") == .default)
    }

    @Test func tripSettingsToggleDoesNotChangeAccountDefaultKeys() {
        let suite = "test.isolation.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        NewTripDefaultsBootstrap.registerFactoryDefaults(using: defaults)
        defaults.set(false, forKey: NewTripDefaultsKeys.skipVoiceConfirmation)
        defaults.set(true, forKey: NewTripDefaultsKeys.saveLocationWhenMarkingPlates)

        let store = TripParticipantPrefsStore(defaults: defaults)
        let sessionId = UUID()
        store.apply(
            sessionId: sessionId,
            userId: "u1",
            prefs: TripParticipantPrefs(
                skipVoiceConfirmation: true,
                saveLocationWhenMarkingPlates: false,
                showMyLocationOnLargeMap: false,
                trackMyLocationDuringTrip: false,
                source: .userEdit
            )
        )

        #expect(defaults.bool(forKey: NewTripDefaultsKeys.skipVoiceConfirmation) == false)
        #expect(defaults.bool(forKey: NewTripDefaultsKeys.saveLocationWhenMarkingPlates) == true)
    }

    /// SRS L108 part 2: a trip with nothing cached answers with the phone's copy of the account
    /// defaults (Track and Save OFF here), never the built-in all-ON value; and `shared`'s
    /// no-cache answer reads that copy from the defaults screen's store.
    @Test func phoneCopyOfAccountDefaultsFollowsTheDefaultsScreen() throws {
        let name = "test.ParticipantPrefsStore.phoneCopy.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        NewTripDefaultsBootstrap.registerFactoryDefaults(using: defaults)
        defaults.set(false, forKey: NewTripDefaultsKeys.trackMyLocationDuringTrip)
        defaults.set(false, forKey: NewTripDefaultsKeys.saveLocationWhenMarkingPlates)

        let copy = TripParticipantPrefsStore.phoneCopyOfAccountDefaults(
            from: UserDefaultsNewTripDefaultsStore(defaults: defaults)
        )
        #expect(copy == Self.trackOff)
        #expect(copy != TripParticipantPrefs.default)

        let sources = try EgressTripwireTests.appSources()
        let source = try #require(sources["Services/TripParticipantPrefsStore.swift"])
        let zeroArgumentBody = "static func phoneCopyOfAccountDefaults() -> TripParticipantPrefs {\n"
            + "        phoneCopyOfAccountDefaults(from: UserDefaultsNewTripDefaultsStore())\n"
            + "    }"
        #expect(source.contains(zeroArgumentBody))
    }
}

// MARK: - SRS L108 part 4: a per-trip choice the server does not have yet is kept and uploaded

@MainActor
struct TripParticipantPrefsLoadOutcomeTests {
    typealias Store = TripParticipantPrefsStore

    private static let server = TripParticipantPrefs(
        skipVoiceConfirmation: false,
        saveLocationWhenMarkingPlates: true,
        showMyLocationOnLargeMap: true,
        trackMyLocationDuringTrip: true,
        source: .seededFromAccountDefaults
    )
    private static let phone = TripParticipantPrefs(
        skipVoiceConfirmation: false,
        saveLocationWhenMarkingPlates: false,
        showMyLocationOnLargeMap: true,
        trackMyLocationDuringTrip: false,
        source: .userEdit
    )
    private static let fallback = TripParticipantPrefs(
        skipVoiceConfirmation: true,
        saveLocationWhenMarkingPlates: true,
        showMyLocationOnLargeMap: false,
        trackMyLocationDuringTrip: true,
        source: .seededFromAccountDefaults
    )

    private func outcome(
        _ read: Store.ServerRead,
        _ stored: TripParticipantPrefs?,
        pending: Bool,
        backfill: Bool = true
    ) -> Store.LoadOutcome {
        Store.loadOutcome(
            read: read,
            stored: stored,
            storedIsPendingUpload: pending,
            fallback: Self.fallback,
            backfillIfMissing: backfill
        )
    }

    @Test func aServerRecordWinsOverAValueThatIsNotPending() {
        #expect(outcome(.record(Self.server), Self.phone, pending: false) == .applyServer(Self.server))
        #expect(outcome(.record(Self.server), nil, pending: false) == .applyServer(Self.server))
    }

    @Test func aPendingChoiceTheServerDoesNotHaveIsKeptAndUploaded() {
        #expect(outcome(.record(Self.server), Self.phone, pending: true) == .upload(Self.phone))
    }

    @Test func aPendingChoiceTheServerAlreadyHasTakesTheRecord() {
        var sameChoices = Self.server
        sameChoices.source = .userEdit
        #expect(outcome(.record(Self.server), sameChoices, pending: true) == .applyServer(Self.server))
    }

    @Test func noRecordUploadsTheStoredValueAndTheFallbackOnlyWhenNothingIsStored() {
        #expect(outcome(.noRecord, nil, pending: false) == .upload(Self.fallback))
        #expect(outcome(.noRecord, Self.phone, pending: false) == .upload(Self.phone))
        #expect(outcome(.noRecord, Self.phone, pending: true) == .upload(Self.phone))
        #expect(outcome(.noRecord, Self.phone, pending: false, backfill: false) == .keepStored)
        #expect(outcome(.noRecord, nil, pending: false, backfill: false) == .applyLocally(Self.fallback))
    }

    @Test func aFailedOrSkippedReadKeepsTheStoredValueAndUsesTheFallbackOnlyWhenNothingIsStored() {
        #expect(outcome(.failed, Self.phone, pending: false) == .keepStored)
        #expect(outcome(.failed, Self.phone, pending: true) == .keepStored)
        #expect(outcome(.failed, nil, pending: false) == .applyLocally(Self.fallback))
    }
}

@MainActor
struct TripParticipantPrefsPendingUploadTests {

    private func freshDefaults() -> UserDefaults {
        let name = "test.L108.pending.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func noSignInStore(_ defaults: UserDefaults) -> TripParticipantPrefsStore {
        TripParticipantPrefsStore(defaults: defaults, cloudAccess: SignedInCloudAccess(signedInUid: { nil }))
    }

    private static let choice = TripParticipantPrefs(
        skipVoiceConfirmation: true,
        saveLocationWhenMarkingPlates: false,
        showMyLocationOnLargeMap: true,
        trackMyLocationDuringTrip: false,
        source: .userEdit
    )
    private static let newer = TripParticipantPrefs(
        skipVoiceConfirmation: true,
        saveLocationWhenMarkingPlates: true,
        showMyLocationOnLargeMap: true,
        trackMyLocationDuringTrip: false,
        source: .userEdit
    )

    @Test func saveLocalAndRemoteMarksTheValuePending() async {
        let store = noSignInStore(freshDefaults())
        let sessionId = UUID()
        await store.saveLocalAndRemote(sessionId: sessionId, userId: "u1", prefs: Self.choice)
        #expect(store.isPendingUpload(sessionId: sessionId, userId: "u1"))
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == Self.choice)
    }

    @Test func aPlainApplyClearsTheMark() {
        let store = noSignInStore(freshDefaults())
        let sessionId = UUID()
        store.apply(sessionId: sessionId, userId: "u1", prefs: Self.choice, pendingUpload: true)
        #expect(store.isPendingUpload(sessionId: sessionId, userId: "u1"))
        store.apply(sessionId: sessionId, userId: "u1", prefs: Self.newer)
        #expect(!store.isPendingUpload(sessionId: sessionId, userId: "u1"))
    }

    @Test func markUploadedClearsTheMarkForTheSameChoices() {
        let store = noSignInStore(freshDefaults())
        let sessionId = UUID()
        store.apply(sessionId: sessionId, userId: "u1", prefs: Self.choice, pendingUpload: true)
        var uploaded = Self.choice
        uploaded.source = .seededFromAccountDefaults
        store.markUploaded(sessionId: sessionId, userId: "u1", uploaded: uploaded)
        #expect(!store.isPendingUpload(sessionId: sessionId, userId: "u1"))
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == Self.choice)
    }

    @Test func markUploadedKeepsTheMarkForANewerChoice() {
        let store = noSignInStore(freshDefaults())
        let sessionId = UUID()
        store.apply(sessionId: sessionId, userId: "u1", prefs: Self.newer, pendingUpload: true)
        store.markUploaded(sessionId: sessionId, userId: "u1", uploaded: Self.choice)
        #expect(store.isPendingUpload(sessionId: sessionId, userId: "u1"))
    }

    @Test func storedPrefsIsNilWhenNothingIsStoredAndPrefsStillAnswersFromTheNoCacheAnswer() {
        let store = TripParticipantPrefsStore(defaults: freshDefaults(), noCacheAnswer: { Self.newer })
        let sessionId = UUID()
        #expect(store.storedPrefs(sessionId: sessionId, userId: "u1") == nil)
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == Self.newer)
        #expect(!store.isPendingUpload(sessionId: sessionId, userId: "u1"))
    }

    /// An app restart: a new instance reads the value and its mark from UserDefaults, and a
    /// skipped read (no sign-in, L105; offline behaves the same) keeps both.
    @Test func aPendingChoiceSurvivesARestartAndASkippedRead() async {
        let defaults = freshDefaults()
        let sessionId = UUID()
        TripParticipantPrefsStore(defaults: defaults)
            .apply(sessionId: sessionId, userId: "u1", prefs: Self.choice, pendingUpload: true)
        let restarted = noSignInStore(defaults)
        await restarted.load(sessionId: sessionId, userId: "u1", fallback: .default)
        #expect(restarted.prefs(sessionId: sessionId, userId: "u1") == Self.choice)
        #expect(restarted.isPendingUpload(sessionId: sessionId, userId: "u1"))
    }

    /// FR-28: with the unconsented-child hold the value and its mark stay on the phone. (The
    /// source pin `participantPrefsAreGated` shows the hold comes before the callable.)
    @Test func theChildHoldKeepsTheValueAndItsMark() async {
        let store = TripParticipantPrefsStore(defaults: freshDefaults())
        store.cloudSyncHoldProvider = { true }
        let sessionId = UUID()
        await store.saveLocalAndRemote(sessionId: sessionId, userId: "u1", prefs: Self.choice)
        #expect(store.isPendingUpload(sessionId: sessionId, userId: "u1"))
        #expect(store.prefs(sessionId: sessionId, userId: "u1") == Self.choice)
    }

    @Test func removeEntriesRemovesOnlyThatPlayersEntries() {
        let defaults = freshDefaults()
        let store = noSignInStore(defaults)
        let s1 = UUID()
        let s2 = UUID()
        store.apply(sessionId: s1, userId: "u1", prefs: Self.choice, pendingUpload: true)
        store.apply(sessionId: s2, userId: "u1", prefs: Self.newer)
        store.apply(sessionId: s1, userId: "u2", prefs: Self.choice, pendingUpload: true)
        store.apply(sessionId: s1, userId: "xu1", prefs: Self.newer)

        store.removeEntries(userId: "u1")

        #expect(store.storedPrefs(sessionId: s1, userId: "u1") == nil)
        #expect(store.storedPrefs(sessionId: s2, userId: "u1") == nil)
        #expect(!store.isPendingUpload(sessionId: s1, userId: "u1"))
        #expect(store.storedPrefs(sessionId: s1, userId: "u2") == Self.choice)
        #expect(store.isPendingUpload(sessionId: s1, userId: "u2"))
        #expect(store.storedPrefs(sessionId: s1, userId: "xu1") == Self.newer)
        #expect(noSignInStore(defaults).storedPrefs(sessionId: s2, userId: "u1") == nil)
    }

    /// The sign-out purge removes the signing-out account's per-trip entries with its trips.
    @Test func theSignOutPurgeRemovesTheAccountsEntries() throws {
        let sources = try EgressTripwireTests.appSources()
        let purge = try #require(sources["Services/LocalUserDataPurgeService.swift"])
        let body = try #require(SessionEndPathPinTests.functionBody(named: "clearUserScopedUserDefaults", in: purge))
        #expect(body.contains("TripParticipantPrefsStore.shared.removeEntries(userId: oldUserId)"))
    }

    @Test func publishResponseFlagTable() {
        typealias S = TripCanonicalRemoteSyncService
        #expect(S.publishWroteOwnerParticipantPrefs(["success": true, "ownerParticipantPrefsWritten": true] as [String: Any]))
        #expect(!S.publishWroteOwnerParticipantPrefs(["success": true, "ownerParticipantPrefsWritten": false] as [String: Any]))
        // An older server: no flag, the mark stays.
        #expect(!S.publishWroteOwnerParticipantPrefs(["success": true, "syncVersion": 3] as [String: Any]))
        #expect(!S.publishWroteOwnerParticipantPrefs(nil))
        #expect(!S.publishWroteOwnerParticipantPrefs("unexpected"))
    }

    /// The two synchronous edit applies are marked before their upload Task runs.
    @Test func bothEditPathsApplyWithTheMark() throws {
        let sources = try EgressTripwireTests.appSources()
        let settings = try #require(sources["ViewModels/TripSettingsViewModel.swift"])
        let persist = try #require(SessionEndPathPinTests.functionBody(named: "persistParticipantPrefs", in: settings))
        #expect(persist.contains("prefsStore.apply(sessionId: sessionId, userId: uid, prefs: edited, pendingUpload: true)"))
        let game = try #require(sources["ViewModels/LicensePlateGameViewModel.swift"])
        let voice = try #require(SessionEndPathPinTests.functionBody(named: "updateSkipVoiceConfirmation", in: game))
        #expect(voice.contains("TripParticipantPrefsStore.shared.apply(sessionId: sessionId, userId: uid, prefs: prefs, pendingUpload: true)"))
    }
}
