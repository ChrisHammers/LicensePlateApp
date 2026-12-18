//
//  GameplaySyncOnSignInPolicy.swift
//  LicensePlateApp
//
//  SRS L99 (2026-12-18): a guest's trip made before the account existed waited for the next
//  foreground or find, because nothing flushed the queue when the player's Firebase uid
//  appeared. Pure: the caller (RootView) gathers the inputs and starts the flush.
//

import Foundation

enum GameplaySyncOnSignInPolicy {
    /// Flush the sync queue when the player's identity changes to this one: somebody is signed
    /// in with a Firebase uid, the device reads online, and the uid is not a retired (detached)
    /// one. The drain itself still applies the FR-28 hold and the purge suspension.
    static func flushesQueueWhenIdentityChanges(
        firebaseUid: String?,
        isOnline: Bool,
        isIdentityDetached: Bool
    ) -> Bool {
        guard let firebaseUid, !firebaseUid.isEmpty else { return false }
        return isOnline && !isIdentityDetached
    }

    /// Firebase reported a user (`FirebaseAuthService.handleAuthStateChange`): ask the coordinator
    /// to drain rows held because nobody was signed in. Only when a user was reported, that uid
    /// was NOT being provisioned locally when the handler started (a provisioning flow owns its
    /// uid until it has rebound local play to it), Firebase's current user is still that uid,
    /// and the uid is not a retired (detached) one. The caller collects the inputs.
    static func flushesHeldNoSignInRowsWhenFirebaseReportsUser(
        reportedUid: String?,
        wasBeingProvisionedAtStart: Bool,
        currentAuthUid: String?,
        isIdentityDetached: Bool
    ) -> Bool {
        guard let reportedUid else { return false }
        return !wasBeingProvisionedAtStart
            && currentAuthUid == reportedUid
            && !isIdentityDetached
    }
}
