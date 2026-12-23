//
//  FamilyCaptainRolePolicy.swift
//  LicensePlateApp
//
//  SRS L126 (owner 2026-12-23): the second Captain, and "Adults only" for creating a family.
//
//  "Captain is an adult, but the second one should be marked by the creator." The creator
//  gives the Captain role to ONE adult member and takes it back. These are the app's mirrors
//  of the server's rules (`functions/src/familyRoleChangePolicy.ts`, `assertCallerIsNotTeen`):
//  they decide what is offered, so a control is not shown that the server would refuse. The
//  server is the rule; whether a member plays without an account is known to the server only
//  and comes back as its own sentence.
//

import Foundation

/// What the creator can do with the Captain role on one member's row.
enum FamilyCaptainRoleAction: Equatable, Sendable {
    /// Give the role to this member.
    case make
    /// Take the role back from this member.
    case takeBack

    /// The stored role the server is asked for.
    var newRole: FamilyMember.FamilyRole {
        switch self {
        case .make: return .captain
        case .takeBack: return .scout
        }
    }
}

/// The member the confirmation is about. `Identifiable` for `item:`-style presentation.
struct FamilyCaptainRoleTarget: Identifiable, Equatable, Sendable {
    let memberUserId: String
    let displayName: String
    let action: FamilyCaptainRoleAction

    var id: String { "\(memberUserId)|\(action == .make ? "make" : "take_back")" }
}

/// The one call the settings screen makes for the Captain role, so a test can stand in for
/// the server. `FamilyRepository` is the real one.
protocol FamilyCaptainRoleChanging {
    func setCaptainRole(familyId: String, memberId: String, action: FamilyCaptainRoleAction) async throws
}

extension FamilyRepository: FamilyCaptainRoleChanging {}

enum FamilyCaptainRolePolicy {
    /// Captains a family holds besides its creator (`MAX_CAPTAINS_BESIDE_CREATOR`).
    static let maxCaptainsBesideCreator = 1

    /// The control for one row, or nil for none. Only the creator sees one. "Make Captain"
    /// is offered for a member who is neither the creator nor the viewer, is stored as scout
    /// or wayfinder, carries no child and no teen mark, while the family has no Captain yet.
    /// "Remove Captain role" is offered on the Captain's row.
    static func action(
        actorIsCreator: Bool,
        currentUserId: String?,
        memberUserId: String,
        familyCreatorId: String?,
        memberRole: FamilyMember.FamilyRole,
        memberIsChild: Bool,
        memberIsTeen: Bool,
        captainCount: Int
    ) -> FamilyCaptainRoleAction? {
        guard actorIsCreator else { return nil }
        guard let currentUserId, !currentUserId.isEmpty else { return nil }
        guard memberUserId != currentUserId, memberUserId != familyCreatorId else { return nil }
        switch memberRole {
        case .captain:
            return .takeBack
        case .scout, .sergeant:
            guard !memberIsChild, !memberIsTeen else { return nil }
            guard captainCount < maxCaptainsBesideCreator else { return nil }
            return .make
        case .creator, .retiredGeneral:
            return nil
        }
    }
}

/// SRS L126 (owner 2026-12-23, "Adults only"): a teen can join a family, not create one. A
/// child never could (FR-27). The server refuses both; this decides what the app offers.
enum FamilyCreationPolicy {
    static func offersCreateFamily(isChildSession: Bool, isTeenSession: Bool) -> Bool {
        !isChildSession && !isTeenSession
    }

    /// Reads this phone: the child session and the teen rules for the signed-in account
    /// (`TeenSessionPolicy.currentRules`: the server's month once taken, else the answer's).
    @MainActor static func offersCreateFamilyNow(userId: String?) -> Bool {
        offersCreateFamily(
            isChildSession: AgeGateStore.shared.category == .under13,
            isTeenSession: TeenSessionPolicy.currentRules(userId: userId) != nil
        )
    }
}
