//
//  UnsyncedPlayGuard.swift
//  LicensePlateApp
//
//  §3.1.1 item 26 (OD-17 audit; owner ruling 2026-10-06, verbatim: "I am fine just letting
//  them know (hey you have unsynced changes, these will be lost : Log Out or Wait for Data
//  Sync)"). WARN AND ALLOW — never block.
//
//  Every deliberate action that signs a registered adult out of their account on this device
//  loses the play that has not uploaded yet:
//   - Profile Sign Out purges the upload queue and the XP ledger outright
//     (`hardSignOutAndResetToGuest` → `LocalUserDataPurgeService.purgeAllLocalUserData`).
//   - Moving a child onto this device (the guardian's one tap, or an adult's transfer code)
//     signs in as the child and leaves the adult's queued rows behind: they can never upload
//     under the child's auth (the server answers "Not a member of this trip session") and
//     every Profile read is keyed to the child.
//  Each asks this guard first. Unsynced play → the caller shows the shared warning
//  (`unsyncedPlayWarning`) with "Wait for sync" / "Sign out anyway"; clean queue → the
//  action proceeds with no dialog.
//
//  NOT guarded: account deletion (the server account is deleted first, so nothing could sync
//  to it), detach (system-detected, and it keeps gameplay rows), and the onboarding soft
//  sign-outs (they purge nothing).
//

import Foundation

/// Pure decision: no side effects, and no reads apart from the one injected into
/// `decision(reading:)`. Unit-tested in `UnsyncedPlayGuardTests`.
enum UnsyncedPlayGuard {

    enum Decision: Equatable {
        /// Nothing local is waiting to upload — run the action, no dialog.
        case proceed
        /// Warn first. `sessionCount` is the number of distinct trip sessions with play still
        /// waiting to upload; 0 means the queue could not be read (see `decision(reading:)`).
        case confirm(sessionCount: Int)
    }

    /// The player's answer to the warning, as the analytics slug each guarded surface logs.
    enum Choice: String {
        case waitForSync = "wait_for_sync"
        case signOutAnyway = "sign_out_anyway"
    }

    /// `nonTerminalSessionIds` is `SyncQueueRepositoryProtocol.nonTerminalGameplaySessionIds()`:
    /// gameplay rows still pending, in flight, or failed — held rows are stored as failed, so a
    /// row parked on a backoff counts. Deliberately NOT `hasPendingOrRetryDueGameplayItems()`,
    /// which skips in-flight rows and every failed row whose retry time is still ahead: exactly
    /// the stuck rows most likely to be lost.
    static func decision(nonTerminalSessionIds: [String]) -> Decision {
        let sessions = Set(nonTerminalSessionIds)
        return sessions.isEmpty ? .proceed : .confirm(sessionCount: sessions.count)
    }

    /// A queue that cannot be read warns rather than proceeds: the warning never blocks, so a
    /// false alarm costs one tap, while a silent purge of unsynced play breaks OD-17.
    static func decision(reading nonTerminalSessionIds: () throws -> [String]) -> Decision {
        do {
            return decision(nonTerminalSessionIds: try nonTerminalSessionIds())
        } catch {
            return .confirm(sessionCount: 0)
        }
    }
}

/// The two side effects every guarded action needs, injectable for tests.
struct UnsyncedPlayQueueAccess {
    /// Feeds `UnsyncedPlayGuard.decision(reading:)`.
    var nonTerminalGameplaySessionIds: @MainActor () throws -> [String]
    /// "Wait for sync": retry everything now. `SyncCoordinator.retryGameplaySyncNow` clears
    /// `nextRetryAt` on failed gameplay rows (not their retry budget) and flushes. A plain
    /// `processPendingSyncItems()` would skip every row still waiting out a backoff, so the
    /// stuck queue the player was just warned about would not even be tried.
    var syncNow: @MainActor () async -> Void

    static var live: UnsyncedPlayQueueAccess {
        UnsyncedPlayQueueAccess(
            nonTerminalGameplaySessionIds: { try SyncQueueRepository.shared.nonTerminalGameplaySessionIds() },
            syncNow: { await SyncCoordinator.shared.retryGameplaySyncNow() }
        )
    }
}
