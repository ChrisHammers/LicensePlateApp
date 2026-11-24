//
//  FamilyPendingVisibilityPolicy.swift
//  LicensePlateApp
//
//  E1c (owner decision 2026-11-18, confirmed 2026-11-21): a person who is not yet in a
//  family — invited to it (`invites`, type family) or asking to join it
//  (`families/{id}/pending`) — is visible only to that family's creator and captains.
//  The rules deny everyone else the read (`firestore.rules`); this is the one client
//  answer to "may I read them?", so no other member ever issues the read.
//

import Foundation

enum FamilyPendingVisibilityPolicy {
    /// `true` for the creator or a captain, `false` for any other role, and `nil` when the
    /// caller's own row is not known locally. `nil` is not "no": an empty or cache-served
    /// roster must neither expose nor revoke anything (see `FamilyRosterPublishPolicy`).
    static func callerIsManager(userId: String?, members: [FamilyMember]) -> Bool? {
        guard let userId, let me = members.first(where: { $0.userId == userId }) else {
            return nil
        }
        return me.isCaptainOrCreator
    }
}
