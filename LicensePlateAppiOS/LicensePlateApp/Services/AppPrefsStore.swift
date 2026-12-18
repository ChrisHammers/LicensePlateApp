//
//  AppPrefsStore.swift
//  LicensePlateApp
//
//  In-memory cache of Firestore appPrefs (gameDefaults + participationDefaults).
//  UserDefaults remains the local cache read by setup / New Trip Defaults.
//

import Foundation
import Combine

@MainActor
protocol AppPrefsReading: AnyObject {
    var gameDefaults: UserRepository.GameDefaults { get }
    var participationDefaults: ParticipationDefaults { get }
}

@MainActor
final class AppPrefsStore: ObservableObject, AppPrefsReading {
    static let shared = AppPrefsStore()

    @Published private(set) var gameDefaults: UserRepository.GameDefaults = .default
    @Published private(set) var participationDefaults: ParticipationDefaults = .default
    @Published private(set) var isLoading = false
    @Published private(set) var lastErrorMessage: String?

    private let userRepository: UserRepository
    private let localDefaultsStore: UserDefaultsNewTripDefaultsStore
    private var loadedUserId: String?
    /// SRS L108 part 5: bumped by every load and by the sign-out reset. A load whose number is no
    /// longer current writes nothing (memory, phone copy, server): a newer load, or another
    /// account, took over while it waited.
    private var loadGeneration = 0

    init(
        userRepository: UserRepository = .shared,
        localDefaultsStore: UserDefaultsNewTripDefaultsStore = UserDefaultsNewTripDefaultsStore()
    ) {
        self.userRepository = userRepository
        self.localDefaultsStore = localDefaultsStore
        applyPhoneCopy()
    }

    func applyGameDefaults(_ defaults: UserRepository.GameDefaults) {
        gameDefaults = defaults
    }

    func applyParticipationDefaults(_ defaults: ParticipationDefaults) {
        participationDefaults = defaults
    }

    /// Hard sign-out: drop cached account prefs; the in-memory values go back to the phone copy
    /// (SRS L108). The purge has already put that copy's eight account values back to the app's
    /// standard values (`resetAccountDefaultsToFactory`), so the guest starts from those.
    func resetToDefaults() {
        loadGeneration += 1
        applyPhoneCopy()
        loadedUserId = nil
        lastErrorMessage = nil
        isLoading = false
    }

    /// Load from Firestore into the cache and write-through to UserDefaults.
    /// Missing cloud maps are migrated once from local UserDefaults.
    func load(userId: String) async {
        guard !userId.isEmpty else { return }
        // A load for an id that is not signed in sends nothing and must not take over (part 5 fix).
        guard userRepository.wouldSendOwnRequest(userId: userId, place: "app_prefs_load") else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        lastErrorMessage = nil
        defer { if generation == loadGeneration { isLoading = false } }
        do {
            let gameResult = try await userRepository.fetchGameDefaults(userId: userId)
            // Also stops a stale load from uploading the phone copy (perhaps already another
            // account's values) into this account in the migrate branch below.
            guard generation == loadGeneration else { return }
            if gameResult.cloudMapPresent {
                gameDefaults = gameResult.defaults
                writeThroughGameDefaults(gameResult.defaults)
            } else {
                let local = localDefaultsStore.load()
                let migrated = UserRepository.GameDefaults(
                    includeUS: local.includeUS,
                    includeCanada: local.includeCanada,
                    includeMexico: local.includeMexico,
                    startTripRightAway: local.startTripRightAway
                )
                gameDefaults = migrated
                try await userRepository.updateGameDefaults(userId: userId, defaults: migrated)
                guard generation == loadGeneration else { return }
                writeThroughGameDefaults(migrated)
            }

            let partResult = try await userRepository.fetchParticipationDefaults(userId: userId)
            guard generation == loadGeneration else { return }
            if partResult.cloudMapPresent {
                participationDefaults = partResult.defaults
                writeThroughParticipationDefaults(partResult.defaults)
            } else {
                let local = localDefaultsStore.load()
                let migrated = ParticipationDefaults(
                    skipVoiceConfirmation: local.skipVoiceConfirmation,
                    saveLocationWhenMarkingPlates: local.saveLocationWhenMarkingPlates,
                    showMyLocationOnLargeMap: local.showMyLocationOnLargeMap,
                    trackMyLocationDuringTrip: local.trackMyLocationDuringTrip
                )
                participationDefaults = migrated
                try await userRepository.updateParticipationDefaults(userId: userId, defaults: migrated)
                guard generation == loadGeneration else { return }
                writeThroughParticipationDefaults(migrated)
            }

            loadedUserId = userId
        } catch {
            guard generation == loadGeneration else { return }
            lastErrorMessage = error.localizedDescription
        }
    }

    func saveGameDefaults(userId: String, defaults: UserRepository.GameDefaults) async {
        guard !userId.isEmpty else { return }
        gameDefaults = defaults
        loadedUserId = userId
        writeThroughGameDefaults(defaults)
        do {
            try await userRepository.updateGameDefaults(userId: userId, defaults: defaults)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func saveParticipationDefaults(userId: String, defaults: ParticipationDefaults) async {
        guard !userId.isEmpty else { return }
        participationDefaults = defaults
        loadedUserId = userId
        writeThroughParticipationDefaults(defaults)
        do {
            try await userRepository.updateParticipationDefaults(userId: userId, defaults: defaults)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    /// Convenience: persist both maps from a full NewTripDefaults snapshot when signed in.
    func save(userId: String, defaults: UserRepository.GameDefaults) async {
        await saveGameDefaults(userId: userId, defaults: defaults)
    }

    /// SRS L108: until an account load finishes (and after sign-out) the in-memory values are
    /// the phone's copy of the New Trip/Game Defaults, never the built-in all-ON values. The trip
    /// screens pass `participationDefaults` as the fallback of `TripParticipantPrefsStore.load`,
    /// and `TripParticipantPrefsStore.shared` answers a trip with nothing cached from the same copy.
    private func applyPhoneCopy() {
        let local = localDefaultsStore.load()
        gameDefaults = local.gameDefaults
        participationDefaults = local.participationDefaults
    }

    private func writeThroughGameDefaults(_ defaults: UserRepository.GameDefaults) {
        var snapshot = localDefaultsStore.load()
        snapshot.includeUS = defaults.includeUS
        snapshot.includeCanada = defaults.includeCanada
        snapshot.includeMexico = defaults.includeMexico
        snapshot.startTripRightAway = defaults.startTripRightAway
        localDefaultsStore.save(snapshot)
    }

    private func writeThroughParticipationDefaults(_ defaults: ParticipationDefaults) {
        var snapshot = localDefaultsStore.load()
        snapshot.skipVoiceConfirmation = defaults.skipVoiceConfirmation
        snapshot.saveLocationWhenMarkingPlates = defaults.saveLocationWhenMarkingPlates
        snapshot.showMyLocationOnLargeMap = defaults.showMyLocationOnLargeMap
        snapshot.trackMyLocationDuringTrip = defaults.trackMyLocationDuringTrip
        localDefaultsStore.save(snapshot)
    }
}
