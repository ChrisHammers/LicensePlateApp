//
//  NoSignInLocalAnswer.swift
//  LicensePlateApp
//
//  SRS L105 (2026-12-17): a listener that the rule refuses is not attached. Instead the phone
//  answers the same callback itself, the way the server's refusal arrives today: first the
//  phone's own cached copy (if it holds one; today's SDK hands that over before the refusal for
//  an id that was signed in on this phone), then a refusal. Nothing leaves the phone.
//

import Foundation
import FirebaseAuth
import FirebaseFirestore

extension SignedInCloudAccess {
    /// Live provider. Used only by the shared (production) instances.
    static let live = SignedInCloudAccess(signedInUid: { Auth.auth().currentUser?.uid })
}

enum NoSignInLocalAnswer {
    /// Inert registration; `remove()` cancels an answer not yet delivered.
    final class Registration: NSObject, ListenerRegistration {
        private let lock = NSLock()
        private var removed = false

        var isRemoved: Bool {
            lock.lock()
            defer { lock.unlock() }
            return removed
        }

        func remove() {
            lock.lock()
            removed = true
            lock.unlock()
        }
    }

    /// Testable core (no Firestore snapshot type): allowed -> the live listener; otherwise the
    /// cached copy (if `cached` hands one over) and then the refusal, to the SAME callback.
    static func attach<Snapshot>(
        access: SignedInCloudAccess,
        _ check: SignedInCloudAccess.Check,
        key: String?,
        place: String,
        cached: ((@escaping (Snapshot?) -> Void) -> Void)?,
        live: (@escaping (Snapshot?, Error?) -> Void) -> ListenerRegistration,
        onEvent: @escaping (Snapshot?, Error?) -> Void
    ) -> ListenerRegistration {
        if access.allows(check, key: key, place: place) { return live(onEvent) }
        let registration = Registration()
        let refuse = {
            guard !registration.isRemoved else { return }
            onEvent(nil, NoSignInRequestSkipped())
        }
        if let cached {
            cached { snapshot in
                if let snapshot, !registration.isRemoved { onEvent(snapshot, nil) }
                refuse()
            }
        } else {
            // Never inside the attach call, as with the SDK.
            DispatchQueue.main.async(execute: refuse)
        }
        return registration
    }
}

extension DocumentReference {
    func addSnapshotListener(
        ifAllowedBy access: SignedInCloudAccess,
        _ check: SignedInCloudAccess.Check,
        key: String? = nil,
        place: String,
        includeMetadataChanges: Bool = false,
        listener: @escaping (DocumentSnapshot?, Error?) -> Void
    ) -> ListenerRegistration {
        NoSignInLocalAnswer.attach(
            access: access, check, key: key, place: place,
            cached: { deliver in
                // The phone's cache only. `isFromCache == true` is load-bearing: a snapshot that
                // looked server-confirmed would refill a listener's rebind budget.
                self.getDocument(source: .cache) { snapshot, _ in
                    deliver(snapshot?.exists == true && snapshot?.metadata.isFromCache == true ? snapshot : nil)
                }
            },
            live: { self.addSnapshotListener(includeMetadataChanges: includeMetadataChanges, listener: $0) },
            onEvent: listener
        )
    }
}

extension Query {
    /// Also covers CollectionReference. `replaysCachedCopy: false` where the order "cached, then
    /// refused" decides the end state (xp_grants).
    func addSnapshotListener(
        ifAllowedBy access: SignedInCloudAccess,
        _ check: SignedInCloudAccess.Check,
        key: String? = nil,
        place: String,
        replaysCachedCopy: Bool = true,
        includeMetadataChanges: Bool = false,
        listener: @escaping (QuerySnapshot?, Error?) -> Void
    ) -> ListenerRegistration {
        let cached: ((@escaping (QuerySnapshot?) -> Void) -> Void)? = replaysCachedCopy ? { deliver in
            self.getDocuments(source: .cache) { snapshot, _ in
                deliver(snapshot?.isEmpty == false && snapshot?.metadata.isFromCache == true ? snapshot : nil)
            }
        } : nil
        return NoSignInLocalAnswer.attach(
            access: access, check, key: key, place: place,
            cached: cached,
            live: { self.addSnapshotListener(includeMetadataChanges: includeMetadataChanges, listener: $0) },
            onEvent: listener
        )
    }
}
