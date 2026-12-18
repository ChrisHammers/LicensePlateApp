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
        phoneCopyOfAccountDefaults(from: UserDefaultsNewTripDefaultsStore())
    }

    /// The same, read from the given store (testable with a suite-backed copy).
    static func phoneCopyOfAccountDefaults(from store: NewTripDefaultsStoring) -> TripParticipantPrefs {
        store.load().participationDefaults.asParticipantPrefs()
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
    /// SRS L108 part 4: while true (unconsented child, FR-28) the upsert is not called; the value
    /// and its "not uploaded yet" mark stay on the phone and upload once consent lifts the hold
    /// (the same hold the canonical publish uses). Injectable for tests.
    var cloudSyncHoldProvider: () -> Bool = { ChildRestrictedModeService.shared.isGameplayCloudSyncPaused }

    /// SRS L108 part 4: stored inside the per-trip UserDefaults entry, beside the four values,
    /// while a choice made on this phone has not reached the server yet.
    static let pendingUploadKey = "pendingUpload"

    /// SRS L108 part 4: what the per-trip read found.
    enum ServerRead: Equatable {
        case record(TripParticipantPrefs)
        case noRecord
        /// Refused, offline, or skipped with no sign-in (L105).
        case failed
    }

    /// SRS L108 part 4: what `load` does with it.
    enum LoadOutcome: Equatable {
        /// Take the server's record (this also clears a "not uploaded yet" mark).
        case applyServer(TripParticipantPrefs)
        /// Keep this value on the phone and upload it.
        case upload(TripParticipantPrefs)
        /// Nothing stored and nothing to take: the account fallback, on this phone only.
        case applyLocally(TripParticipantPrefs)
        /// Change nothing.
        case keepStored
    }

    /// SRS L108 part 4, the whole rule: a value stored on this phone is kept when the server has
    /// no record (and is what gets uploaded) and when the read fails or is skipped; the fallback
    /// is used only when nothing is stored. A server record wins, except over a choice this phone
    /// has not uploaded yet.
    nonisolated static func loadOutcome(
        read: ServerRead,
        stored: TripParticipantPrefs?,
        storedIsPendingUpload: Bool,
        fallback: TripParticipantPrefs,
        backfillIfMissing: Bool
    ) -> LoadOutcome {
        switch read {
        case .record(let server):
            if let stored, storedIsPendingUpload, !stored.hasSameChoices(as: server) {
                return .upload(stored)
            }
            return .applyServer(server)
        case .noRecord:
            if backfillIfMissing { return .upload(stored ?? fallback) }
            return stored == nil ? .applyLocally(fallback) : .keepStored
        case .failed:
            return stored == nil ? .applyLocally(fallback) : .keepStored
        }
    }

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

    /// SRS L108 part 4: `pendingUpload` marks a choice made on this phone that the server does
    /// not have yet (a later load uploads it instead of taking the server's record). A plain apply
    /// (a value taken from the server, or a fallback) clears the mark.
    func apply(sessionId: UUID, userId: String, prefs: TripParticipantPrefs, pendingUpload: Bool = false) {
        let key = cacheKey(sessionId: sessionId, userId: userId)
        cache[key] = prefs
        var stored: [String: Any] = prefs.callablePrefsMap
        stored["source"] = prefs.source.rawValue
        if pendingUpload {
            stored[Self.pendingUploadKey] = true
        }
        defaults.set(stored, forKey: key)
        revision += 1
    }

    /// SRS L108 part 4: true while the stored value is a choice this phone has not uploaded yet.
    func isPendingUpload(sessionId: UUID, userId: String) -> Bool {
        let entry = defaults.dictionary(forKey: cacheKey(sessionId: sessionId, userId: userId))
        return (entry?[Self.pendingUploadKey] as? Bool) == true
    }

    /// SRS L108 part 4: the server now holds `uploaded`. Clears the mark only while the stored
    /// value is still that one (a newer choice made meanwhile keeps its mark).
    func markUploaded(sessionId: UUID, userId: String, uploaded: TripParticipantPrefs) {
        let key = cacheKey(sessionId: sessionId, userId: userId)
        guard var entry = defaults.dictionary(forKey: key),
              entry[Self.pendingUploadKey] != nil,
              TripParticipantPrefs.fromFirestoreMap(entry).hasSameChoices(as: uploaded) else { return }
        entry.removeValue(forKey: Self.pendingUploadKey)
        defaults.set(entry, forKey: key)
    }

    /// SRS L108 part 4, sign-out purge: the purge wipes the account's trips from this phone, so
    /// their per-trip entries (and any "not uploaded yet" mark) go too. Otherwise the same account
    /// signing in again would upload a stale mark over a newer choice made on another phone.
    func removeEntries(userId: String) {
        guard !userId.isEmpty else { return }
        let prefix = "tripParticipantPrefs."
        let suffix = ".\(userId)"
        let uuidLength = 36
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix(prefix) && key.hasSuffix(suffix) && key.count == prefix.count + uuidLength + suffix.count {
            defaults.removeObject(forKey: key)
            cache.removeValue(forKey: key)
        }
        revision += 1
    }

    /// SRS L108 part 6: the phone's player id changed for the SAME player (the guest's uid is
    /// minted, a guest signs up, a child's share code provisions or moves the account), so each
    /// per-trip entry of `oldId` moves to `newId`, marked "not uploaded yet": the server has
    /// nothing under `newId` but its seed, and the next load uploads the moved choice instead.
    /// An entry `newId` already has for the same trip is kept (the old one is dropped). Called
    /// only where `FirebaseAuthService.rebindLocalPlayIdentity` moves the play itself.
    func rebind(from oldId: String, to newId: String) {
        guard !oldId.isEmpty, !newId.isEmpty, oldId != newId else { return }
        let prefix = "tripParticipantPrefs."
        let oldSuffix = ".\(oldId)"
        let uuidLength = 36
        let oldKeys = Set(defaults.dictionaryRepresentation().keys).union(cache.keys).filter {
            $0.hasPrefix(prefix) && $0.hasSuffix(oldSuffix) && $0.count == prefix.count + uuidLength + oldSuffix.count
        }
        guard !oldKeys.isEmpty else { return }
        for oldKey in oldKeys {
            let sessionPart = oldKey.dropFirst(prefix.count).prefix(uuidLength)
            let newKey = "\(prefix)\(sessionPart).\(newId)"
            if cache[newKey] == nil, defaults.dictionary(forKey: newKey) == nil,
               let moved = cache[oldKey] ?? defaults.dictionary(forKey: oldKey).map(TripParticipantPrefs.fromFirestoreMap) {
                var stored: [String: Any] = moved.callablePrefsMap
                stored["source"] = moved.source.rawValue
                stored[Self.pendingUploadKey] = true
                defaults.set(stored, forKey: newKey)
                cache[newKey] = moved
            }
            defaults.removeObject(forKey: oldKey)
            cache.removeValue(forKey: oldKey)
        }
        revision += 1
    }

    func resetForSignOut() {
        cache.removeAll()
        revision += 1
    }

    /// Load from Firestore. SRS L108 part 4: the rule is `loadOutcome`. A value stored on this
    /// phone (memory or UserDefaults) is kept when the server has no record (and is what gets
    /// uploaded) and when the read fails or is skipped; the fallback is used only when nothing is
    /// stored. A server record wins, except over a choice this phone has not uploaded yet.
    func load(
        sessionId: UUID,
        userId: String,
        fallback: TripParticipantPrefs = .default,
        backfillIfMissing: Bool = true
    ) async {
        guard !userId.isEmpty else { return }
        let ref = db.collection("trip_sessions").document(sessionId.uuidString)
            .collection("participant_prefs").document(userId)
        var read: ServerRead = .failed
        do {
            // SRS L105: thrown inside the `do`, so a skipped read is handled like a refused one.
            guard cloudAccess.allows(.own, key: userId, place: "participant_prefs_read") else { throw NoSignInRequestSkipped() }
            let snap = try await ref.getDocument()
            if snap.exists, let data = snap.data() {
                read = .record(TripParticipantPrefs.fromFirestoreMap(data))
            } else {
                read = .noRecord
            }
        } catch {
            read = .failed
        }
        // Read after the await: a choice made while the read was in flight counts while its
        // "not uploaded yet" mark is set.
        let outcome = Self.loadOutcome(
            read: read,
            stored: storedPrefs(sessionId: sessionId, userId: userId),
            storedIsPendingUpload: isPendingUpload(sessionId: sessionId, userId: userId),
            fallback: fallback,
            backfillIfMissing: backfillIfMissing
        )
        switch outcome {
        case .applyServer(let prefs), .applyLocally(let prefs):
            apply(sessionId: sessionId, userId: userId, prefs: prefs)
        case .upload(let prefs):
            await saveLocalAndRemote(sessionId: sessionId, userId: userId, prefs: prefs)
        case .keepStored:
            break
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
        // SRS L108 part 4: marked "not uploaded yet" until the call succeeds.
        apply(sessionId: sessionId, userId: userId, prefs: edited, pendingUpload: true)
        // SRS L105: the local apply stays; the call (refused today with no sign-in) is not made.
        guard cloudAccess.allows(.any, place: "participant_prefs_call") else { return }
        // FR-28 (SRS L108 part 4): no call for an unconsented child; the value and its mark wait.
        guard !cloudSyncHoldProvider() else { return }
        do {
            let fn = functions.httpsCallable("upsertTripParticipantPrefs")
            _ = try await fn.call(([
                "tripSessionId": sessionId.uuidString,
                "prefs": edited.callablePrefsMap
            ] as [String: Any]).addingClientMetadata())
            markUploaded(sessionId: sessionId, userId: userId, uploaded: edited)
        } catch {
            // Keep the local value and its mark; the next load uploads it.
        }
    }
}
