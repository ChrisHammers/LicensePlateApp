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
}
