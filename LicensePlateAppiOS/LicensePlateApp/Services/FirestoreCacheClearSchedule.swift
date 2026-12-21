//
//  FirestoreCacheClearSchedule.swift
//  LicensePlateApp
//
//  Security finding I-6 (owner 2026-12-21: "build it to remove after deletion and log out").
//  After a hard sign-out or an account deletion, `LocalUserDataPurgeService` wipes SwiftData,
//  but the Firestore disk cache still held the previous account's documents (its private
//  contact e-mail, family members' profiles, trip events) on the device and in backups.
//
//  Why at the NEXT start and not at once: Firestore clears its cache only while its client is
//  not running, which needs `terminate()` first; about ten long-lived repositories keep a
//  stored `Firestore.firestore()` instance, and a sign-out continues straight into a new
//  session that uses them, so clearing at once would mean reworking all of them. Instead the
//  purge marks the cache, and the next launch clears it right after Firebase is configured,
//  before anything uses Firestore.
//
//  What a clear drops: Firestore's own waiting writes (direct writes: profile, settings, a few
//  family actions) not yet sent when the app is closed. Gameplay uploads never pass through
//  this cache: they wait in the app's own queue (`SyncQueueRepository`), which the purge
//  deletes first, on purpose. A clear that fails stays marked and is tried at the next start.
//

import Foundation
import FirebaseFirestore

enum FirestoreCacheClearSchedule {
    static let pendingKey = "firestoreCache.clearAtNextLaunch"

    /// Marks the Firestore disk cache for clearing at the next app start.
    nonisolated static func markForNextLaunch(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: pendingKey)
    }

    nonisolated static func isPending(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: pendingKey)
    }

    /// Call once at launch, right after `FirebaseApp.configure` and before anything uses
    /// Firestore. `clear` is the real `clearPersistence` outside tests.
    static func clearIfPending(
        defaults: UserDefaults = .standard,
        clear: (@escaping (Error?) -> Void) -> Void = { done in
            Firestore.firestore().clearPersistence(completion: done)
        }
    ) {
        guard isPending(defaults: defaults) else { return }
        clear { error in
            if let error {
                // Stays marked: tried again at the next start.
                print("I-6 Firestore cache clear failed at launch, code \((error as NSError).code); kept for the next start")
            } else {
                defaults.removeObject(forKey: pendingKey)
                print("I-6 Firestore cache cleared at launch")
            }
        }
    }
}
