//
//  PaidFindMarks.swift
//  LicensePlateApp
//
//  SRS L140, stage 1 (owner 2026-12-30). The server keeps the progress record
//  (`user_progression/{uid}`) under Firestore's size limit by taking OLD per-find marks off it
//  (`functions/src/progressRecordThinning.ts`). A mark that left is still inside its payment
//  document (`xp_grants/*`, field `idempotencyKey`), and the phone already downloads those.
//
//  So for a thinned record the phone completes its list of marks from the payment documents. The
//  result is the same list the record alone held before, and every reader of
//  `UserProgressionSnapshot.appliedProgressionScopeKeys` gets it from one place
//  (`UserProgressionRepository`). Pure: no Firestore, no clock.
//
//  Only per-find marks are completed, because only those ever leave the record. The event marks
//  (`appliedProgressionEventIds`), which stop a find's own row from counting, are never thinned.
//

import Foundation

/// The payment documents of one player, as far as this phone holds them.
struct PaymentDocuments: Equatable, Sendable {

    enum State: Equatable, Sendable {
        /// Asked for; nothing has arrived and nothing has failed.
        case loading
        /// Arrived from this phone's own copy only.
        case fromCache
        /// The server has confirmed them.
        case confirmed
        /// Not asked for this player, or the listen failed and has delivered nothing since.
        case unavailable
    }

    var state: State
    var grants: [UserXpGrant]

    static let unavailable = PaymentDocuments(state: .unavailable, grants: [])
}

/// Hands the payment documents to `UserProgressionRepository` (`XpGrantRemoteRepository` in the app).
@MainActor
protocol PaymentDocumentsSource: AnyObject {
    func paymentDocuments(for userId: String) -> PaymentDocuments
    /// Called after every change of the answer above. One listener: the progress record repository.
    var onPaymentDocumentsChanged: (@MainActor () -> Void)? { get set }
}

enum PaidFindMarks {

    /// `xp_scope|v1|<uid>|<trip>|<game>|<region>|base_region_discovery` or `…|competitive_first_finder`:
    /// the two marks that exist once per find, and the only ones the server takes off the record.
    /// Twin of `isFindMark` in `functions/src/progressRecordThinning.ts`.
    static func isPerFindMark(_ key: String) -> Bool {
        guard key.hasPrefix("xp_scope|v1|"),
              key.hasSuffix("|base_region_discovery") || key.hasSuffix("|competitive_first_finder")
        else { return false }
        // Seven fields are six separators. Counted without building the fields: this runs for
        // every mark of a record at each delivery.
        var separators = 0
        for byte in key.utf8 where byte == UInt8(ascii: "|") { separators += 1 }
        return separators == 6
    }

    /// The per-find marks of the payments that are NOT NEWER than the record.
    ///
    /// The server writes a payment document, its mark and the new total in one transaction, so
    /// `grantedAt` of the payment equals `lastUpdatedAt` of the record it produced. The two reach
    /// the phone through two listeners: a payment can arrive before the record that contains its
    /// XP. Counting its mark already would retire the phone's own row for that find while the
    /// total does not hold the XP yet, and the shown number would drop for a moment (OD-17). A
    /// payment without a time, and any payment while the record has no time, is left out.
    static func marks(in grants: [UserXpGrant], notNewerThan recordUpdatedAt: Date?) -> Set<String> {
        guard let recordUpdatedAt else { return [] }
        var out = Set<String>()
        for grant in grants {
            guard let grantedAt = grant.grantedAt, grantedAt <= recordUpdatedAt,
                  isPerFindMark(grant.idempotencyKey) else { continue }
            out.insert(grant.idempotencyKey)
        }
        return out
    }

    /// Whether a record just received has to wait for the payment documents before it is shown.
    ///
    /// Only a THINNED record ever waits. One from the phone's own copy waits until the payment
    /// documents have arrived at all; one the server confirmed waits until the server has confirmed
    /// them too, so that "the server has answered" is never said of a list that may be incomplete.
    /// When they cannot arrive (`unavailable`) nothing waits: the record is shown with what is known.
    /// How long a wait may last is the repository's part (`UserProgressionRepository`).
    static func mustWait(
        recordIsThinned: Bool,
        recordIsFromServer: Bool,
        payments: PaymentDocuments.State
    ) -> Bool {
        guard recordIsThinned else { return false }
        switch payments {
        case .loading: return true
        case .fromCache: return recordIsFromServer
        case .confirmed, .unavailable: return false
        }
    }
}
