//
//  FamilyMemberRolePresentation.swift
//  LicensePlateApp
//
//  Non-persisted family role display: creators and captains both show as Captain;
//  the family founder is distinguished with a Creator badge via creatorId.
//
//  SRS L126 (owner 2026-12-23): for everyone else the NAME follows the account's age
//  group, not the stored role: a child account is a Scout; a teen account and an adult
//  who is not a captain are Wayfinders. The stored role and every right stay as they
//  are (rights go by stored role, never by this name).
//

import Foundation

struct FamilyMemberRolePresentation: Equatable {
    let roleText: String
    let showsCreatorBadge: Bool

    var accessibilityText: String {
        if showsCreatorBadge {
            return "\(roleText), \("family.a11y.creator_badge".localized)"
        }
        return roleText
    }

    static func make(
        role: FamilyMember.FamilyRole,
        memberUserId: String,
        familyCreatorId: String?,
        /// The server's `members/{uid}.isChild` projection, passed in by the view model.
        isChild: Bool
    ) -> FamilyMemberRolePresentation {
        let roleText: String
        switch role {
        case .creator, .captain:
            roleText = "Captain".localized
        case .sergeant, .scout:
            roleText = isChild ? "Scout".localized : "Wayfinder".localized
        case .retiredGeneral:
            roleText = role.displayName
        }

        let showsCreatorBadge: Bool
        if let familyCreatorId {
            showsCreatorBadge = memberUserId == familyCreatorId
        } else {
            showsCreatorBadge = role == .creator
        }

        return FamilyMemberRolePresentation(
            roleText: roleText,
            showsCreatorBadge: showsCreatorBadge
        )
    }
}
