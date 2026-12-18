//
//  AppPrefsStoreTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct AppPrefsStoreTests {

    private func makeFreshDefaults() -> UserDefaults {
        let name = "test.AppPrefsStore.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else {
            fatalError("Could not create UserDefaults suite")
        }
        defaults.removePersistentDomain(forName: name)
        NewTripDefaultsBootstrap.registerFactoryDefaults(using: defaults)
        return defaults
    }

    @Test func resetToDefaultsClearsInMemoryCache() {
        let defaults = makeFreshDefaults()
        let localStore = UserDefaultsNewTripDefaultsStore(defaults: defaults)
        let store = AppPrefsStore(
            userRepository: .shared,
            localDefaultsStore: localStore
        )
        store.applyGameDefaults(
            UserRepository.GameDefaults(
                includeUS: false,
                includeCanada: false,
                includeMexico: true,
                startTripRightAway: false
            )
        )
        #expect(store.gameDefaults.includeUS == false)
        store.resetToDefaults()
        #expect(store.gameDefaults == .default)
        #expect(store.participationDefaults == .default)
    }

    /// SRS L108: before Home's account load finishes the in-memory values are the phone's copy,
    /// never the built-in all-ON values (the trip screens use them as the per-trip fallback).
    @Test func initStartsFromThePhoneCopy() {
        let defaults = makeFreshDefaults()
        defaults.set(false, forKey: NewTripDefaultsKeys.trackMyLocationDuringTrip)
        defaults.set(false, forKey: NewTripDefaultsKeys.saveLocationWhenMarkingPlates)
        defaults.set(false, forKey: NewTripDefaultsKeys.includeMexico)
        let localStore = UserDefaultsNewTripDefaultsStore(defaults: defaults)
        let store = AppPrefsStore(userRepository: .shared, localDefaultsStore: localStore)
        #expect(store.participationDefaults == localStore.load().participationDefaults)
        #expect(store.participationDefaults.trackMyLocationDuringTrip == false)
        #expect(store.participationDefaults.saveLocationWhenMarkingPlates == false)
        #expect(store.participationDefaults.showMyLocationOnLargeMap == true)
        #expect(store.gameDefaults == localStore.load().gameDefaults)
        #expect(store.gameDefaults.includeMexico == false)
    }

    /// SRS L108: sign-out keeps the phone copy for the guest, so the reset returns to it.
    @Test func resetToDefaultsGoesBackToThePhoneCopy() {
        let defaults = makeFreshDefaults()
        let localStore = UserDefaultsNewTripDefaultsStore(defaults: defaults)
        let store = AppPrefsStore(userRepository: .shared, localDefaultsStore: localStore)
        store.applyParticipationDefaults(.default)
        defaults.set(false, forKey: NewTripDefaultsKeys.trackMyLocationDuringTrip)
        store.resetToDefaults()
        #expect(store.participationDefaults.trackMyLocationDuringTrip == false)
        #expect(store.participationDefaults == localStore.load().participationDefaults)
    }

    @Test func applyDoesNotRequireCloud() {
        let defaults = makeFreshDefaults()
        let localStore = UserDefaultsNewTripDefaultsStore(defaults: defaults)
        let store = AppPrefsStore(
            userRepository: .shared,
            localDefaultsStore: localStore
        )
        let cloud = UserRepository.GameDefaults(
            includeUS: false,
            includeCanada: true,
            includeMexico: false,
            startTripRightAway: false
        )
        store.applyGameDefaults(cloud)
        #expect(store.gameDefaults == cloud)
    }

    @Test func viewModelSaveWithoutUserIdStaysLocalOnly() async {
        let defaults = makeFreshDefaults()
        let localStore = UserDefaultsNewTripDefaultsStore(defaults: defaults)
        let appPrefs = AppPrefsStore(
            userRepository: .shared,
            localDefaultsStore: localStore
        )
        let vm = NewTripDefaultsViewModel(store: localStore, appPrefsStore: appPrefs)
        vm.configure(userId: nil)
        vm.includeUS = false
        vm.includeCanada = true
        vm.includeMexico = false
        vm.startTripRightAway = false
        await vm.save()

        let loaded = localStore.load()
        #expect(loaded.includeUS == false)
        #expect(loaded.includeCanada == true)
        #expect(loaded.includeMexico == false)
        #expect(loaded.startTripRightAway == false)
        // Guest path does not push into the in-memory cloud cache.
        #expect(appPrefs.gameDefaults == .default)
    }

    @Test func viewModelSavePersistsLocalCloudFields() async {
        let defaults = makeFreshDefaults()
        let localStore = UserDefaultsNewTripDefaultsStore(defaults: defaults)
        let appPrefs = AppPrefsStore(
            userRepository: .shared,
            localDefaultsStore: localStore
        )
        let vm = NewTripDefaultsViewModel(store: localStore, appPrefsStore: appPrefs)
        // Empty userId keeps guest/local path (no Firestore).
        vm.configure(userId: "")
        vm.includeUS = false
        vm.startTripRightAway = false
        await vm.save()

        let loaded = localStore.load()
        #expect(loaded.includeUS == false)
        #expect(loaded.startTripRightAway == false)
    }
}
