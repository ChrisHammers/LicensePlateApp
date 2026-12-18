//
//  TripParticipantPrefsStore.swift
//  LicensePlateApp
//
//  Local cache + Firestore fetch/upsert for per-trip participant prefs.
//

import Foundation
import Combine
import FirebaseFirestore
import FirebaseFunctions

@MainActor
protocol TripParticipantPrefsReading: AnyObject {
    func prefs(sessionId: UUID, userId: String) -> TripParticipantPrefs
}

@MainActor
final class TripParticipantPrefsStore: ObservableObject, TripParticipantPrefsReading {
    static let shared = TripParticipantPrefsStore(cloudAccess: .live, noCacheAnswer: TripParticipantPrefsStore.phoneCopyOfAccountDefaults)

    /// SRS L108: the phone's copy of the account's participation defaults (what the New Trip/Game
    /// Defaults screen shows; every account load writes through to it).
    static func phoneCopyOfAccountDefaults() -> TripParticipantPrefs {
        UserDefaultsNewTripDefaultsStore().load().participationDefaults.asParticipantPrefs()
    }

    /// Bumped when any cached prefs change so views can refresh.
    @Published private(set) var revision: Int = 0

    private var cache: [String: TripParticipantPrefs] = [:]
    private let defaults: UserDefaults
    private let db: Firestore
    private let functions: Functions
    /// SRS L105: no read and no call with no sign-in. Live only in `shared`.
    private let cloudAccess: SignedInCloudAccess
    /// SRS L108: the answer for a trip with nothing cached yet. Tests keep `.default`; `shared`
    /// uses the phone's copy of the account defaults. Never cached, so a later apply/load wins.
    private let noCacheAnswer: @MainActor () -> TripParticipantPrefs

    init(
        defaults: UserDefaults = .standard,
        db: Firestore = Firestore.firestore(),
        functions: Functions = Functions.functions(),
        cloudAccess: SignedInCloudAccess = .allowsEverything,
        noCacheAnswer: @escaping @MainActor () -> TripParticipantPrefs = { .default }
    ) {
        self.defaults = defaults
        self.db = db
        self.functions = functions
        self.cloudAccess = cloudAccess
        self.noCacheAnswer = noCacheAnswer
    }

    private func cacheKey(sessionId: UUID, userId: String) -> String {
        "tripParticipantPrefs.\(sessionId.uuidString).\(userId)"
    }

    /// SRS L108 part 3: the value stored on this phone for (trip, player), memory first, then
    /// UserDefaults. Nil when nothing is stored (never the no-cache answer).
    func storedPrefs(sessionId: UUID, userId: String) -> TripParticipantPrefs? {
        let key = cacheKey(sessionId: sessionId, userId: userId)
        if let cached = cache[key] {
            return cached
        }
        if let data = defaults.dictionary(forKey: key) {
            let parsed = TripParticipantPrefs.fromFirestoreMap(data)
            cache[key] = parsed
            return parsed
        }
        return nil
    }

    func prefs(sessionId: UUID, userId: String) -> TripParticipantPrefs {
        storedPrefs(sessionId: sessionId, userId: userId) ?? noCacheAnswer()
    }

    func apply(sessionId: UUID, userId: String, prefs: TripParticipantPrefs) {
        let key = cacheKey(sessionId: sessionId, userId: userId)
        cache[key] = prefs
        var stored: [String: Any] = prefs.callablePrefsMap
        stored["source"] = prefs.source.rawValue
        defaults.set(stored, forKey: key)
        revision += 1
    }

    func resetForSignOut() {
        cache.removeAll()
        revision += 1
    }

    /// Load from Firestore; if missing, use fallback and optionally backfill via upsert.
    func load(
        sessionId: UUID,
        userId: String,
        fallback: TripParticipantPrefs = .default,
        backfillIfMissing: Bool = true
    ) async {
        guard !userId.isEmpty else { return }
        let ref = db.collection("trip_sessions").document(sessionId.uuidString)
            .collection("participant_prefs").document(userId)
        do {
            // SRS L105: thrown inside the `do`, so today's catch for a refused read runs unchanged.
            guard cloudAccess.allows(.own, key: userId, place: "participant_prefs_read") else { throw NoSignInRequestSkipped() }
            let snap = try await ref.getDocument()
            if snap.exists, let data = snap.data() {
                apply(sessionId: sessionId, userId: userId, prefs: TripParticipantPrefs.fromFirestoreMap(data))
                return
            }
            apply(sessionId: sessionId, userId: userId, prefs: fallback)
            if backfillIfMissing {
                await saveLocalAndRemote(sessionId: sessionId, userId: userId, prefs: fallback)
            }
        } catch {
            if cache[cacheKey(sessionId: sessionId, userId: userId)] == nil {
                apply(sessionId: sessionId, userId: userId, prefs: fallback)
            }
        }
    }

    func saveLocalAndRemote(sessionId: UUID, userId: String, prefs: TripParticipantPrefs) async {
        let edited = TripParticipantPrefs(
            skipVoiceConfirmation: prefs.skipVoiceConfirmation,
            saveLocationWhenMarkingPlates: prefs.saveLocationWhenMarkingPlates,
            showMyLocationOnLargeMap: prefs.showMyLocationOnLargeMap,
            trackMyLocationDuringTrip: prefs.trackMyLocationDuringTrip,
            source: .userEdit
        )
        apply(sessionId: sessionId, userId: userId, prefs: edited)
        // SRS L105: the local apply stays; the call (refused today with no sign-in) is not made.
        guard cloudAccess.allows(.any, place: "participant_prefs_call") else { return }
        do {
            let fn = functions.httpsCallable("upsertTripParticipantPrefs")
            _ = try await fn.call(([
                "tripSessionId": sessionId.uuidString,
                "prefs": edited.callablePrefsMap
            ] as [String: Any]).addingClientMetadata())
        } catch {
            // Keep optimistic local cache; next online load may reconcile.
        }
    }
}
