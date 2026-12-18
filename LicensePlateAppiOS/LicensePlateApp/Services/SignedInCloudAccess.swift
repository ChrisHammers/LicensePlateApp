//
//  SignedInCloudAccess.swift
//  LicensePlateApp
//
//  SRS L105 (2026-12-17): a player with no Firebase sign-in sends no request to the server.
//  One rule for everyone with no sign-in. Pure: no Firebase import (the live provider is in
//  NoSignInLocalAnswer.swift).
//

import Foundation

/// The one rule for requests made under a player's id.
/// - `own`: somebody is signed in AND the signed-in uid is the key the request is made under.
/// - `any`: somebody is signed in.
struct SignedInCloudAccess: Sendable {
    enum Check: String, Sendable {
        case own
        case any
    }

    /// nil = allow everything (the default of every init a test can call).
    private let signedInUid: (@Sendable () -> String?)?

    init(signedInUid: @escaping @Sendable () -> String?) {
        self.signedInUid = signedInUid
    }

    private nonisolated init() {
        signedInUid = nil
    }

    nonisolated static let allowsEverything = SignedInCloudAccess()

    /// The whole rule (table-tested).
    nonisolated static func decision(_ check: Check, key: String?, signedInUid: String?) -> Bool {
        guard let uid = signedInUid, !uid.isEmpty else { return false }
        switch check {
        case .any: return true
        case .own: return key == uid
        }
    }

    /// A refusal leaves one DEBUG trace line.
    func allows(_ check: Check, key: String? = nil, place: String) -> Bool {
        guard let signedInUid else { return true }
        let allowed = Self.decision(check, key: key, signedInUid: signedInUid())
        if !allowed { Self.traceSkip(place: place, check: check) }
        return allowed
    }

    /// The only L105 trace. Never a uid, a user name or a trip id.
    static func traceSkip(place: String, check: Check) {
        DeviceTransferDiagnostics.log("L105 skip place=\(place) check=\(check.rawValue)")
    }
}

/// The refusal the phone gives itself instead of sending a request. It reaches only DEBUG prints
/// and fields no screen reads (FriendshipRepository / InviteRepository `errorMessage`,
/// NotificationPrefsStore / AppPrefsStore `lastErrorMessage`, the reconcile outcome).
struct NoSignInRequestSkipped: LocalizedError {
    var errorDescription: String? { "Not sent: nobody is signed in on this phone (L105)." }
}
