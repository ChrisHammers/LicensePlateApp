//
//  NotificationPrefsStore.swift
//  LicensePlateApp
//
//  In-memory cache of Firestore notificationPrefs for eligibility + settings UI.
//

import Foundation
import Combine

/// Reads the latest known account notification prefs (never @AppStorage source of truth).
@MainActor
protocol NotificationPrefsReading: AnyObject {
    var prefs: UserRepository.NotificationPrefs { get }
}

@MainActor
final class NotificationPrefsStore: ObservableObject, NotificationPrefsReading {
    static let shared = NotificationPrefsStore()

    @Published private(set) var prefs: UserRepository.NotificationPrefs = .default
    @Published private(set) var isLoading = false
    @Published private(set) var lastErrorMessage: String?

    private let userRepository: UserRepository
    private var loadedUserId: String?
    /// SRS L108 part 5: bumped by every load and by the sign-out reset; a load whose number is no
    /// longer current writes nothing (a newer load, or another account, took over while it waited).
    private var loadGeneration = 0

    init(userRepository: UserRepository = .shared) {
        self.userRepository = userRepository
    }

    func apply(_ prefs: UserRepository.NotificationPrefs) {
        self.prefs = prefs
    }

    /// Hard sign-out: drop cached account prefs.
    func resetToDefaults() {
        loadGeneration += 1
        prefs = .default
        loadedUserId = nil
        lastErrorMessage = nil
        isLoading = false
    }

    /// Load from Firestore into the cache. Safe to call on app foreground / settings appear.
    func load(userId: String) async {
        guard !userId.isEmpty else { return }
        // A load for an id that is not signed in sends nothing and must not take over (part 5 fix).
        guard userRepository.wouldSendOwnRequest(userId: userId, place: "notification_prefs_load") else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        lastErrorMessage = nil
        defer { if generation == loadGeneration { isLoading = false } }
        do {
            let loaded = try await userRepository.fetchNotificationPrefs(userId: userId)
            guard generation == loadGeneration else { return }
            prefs = loaded
            loadedUserId = userId
        } catch {
            guard generation == loadGeneration else { return }
            lastErrorMessage = error.localizedDescription
            // Keep last known / defaults when offline.
        }
    }

    /// Persist full prefs map and update cache.
    func save(userId: String, prefs: UserRepository.NotificationPrefs) async {
        guard !userId.isEmpty else { return }
        self.prefs = prefs
        loadedUserId = userId
        do {
            try await userRepository.updateNotificationPrefs(userId: userId, prefs: prefs)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }
}
