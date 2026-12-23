//
//  FamilyMemberRolePresentationTests.swift
//  LicensePlateAppTests
//
//  Family role display: creator and captain both show as Captain;
//  Creator badge follows family.creatorId.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct FamilyMemberRolePresentationTests {
    @Test func creatorRoleShowsCaptainWithCreatorBadgeWhenMatchingCreatorId() {
        let presentation = FamilyMemberRolePresentation.make(
            role: .creator,
            memberUserId: "founder",
            familyCreatorId: "founder",
            isChild: false
        )

        #expect(presentation.roleText == "Captain".localized)
        #expect(presentation.showsCreatorBadge == true)
        #expect(presentation.accessibilityText.contains("Captain".localized))
        #expect(presentation.accessibilityText.contains("family.a11y.creator_badge".localized))
    }

    @Test func captainRoleShowsCaptainWithoutCreatorBadge() {
        let presentation = FamilyMemberRolePresentation.make(
            role: .captain,
            memberUserId: "other-captain",
            familyCreatorId: "founder",
            isChild: false
        )

        #expect(presentation.roleText == "Captain".localized)
        #expect(presentation.showsCreatorBadge == false)
        #expect(presentation.accessibilityText == "Captain".localized)
    }

    @Test func creatorBadgeFollowsCreatorIdNotOnlyRole() {
        let mismatched = FamilyMemberRolePresentation.make(
            role: .creator,
            memberUserId: "stale-role-user",
            familyCreatorId: "actual-founder",
            isChild: false
        )
        #expect(mismatched.showsCreatorBadge == false)

        let matchedCaptainRole = FamilyMemberRolePresentation.make(
            role: .captain,
            memberUserId: "actual-founder",
            familyCreatorId: "actual-founder",
            isChild: false
        )
        #expect(matchedCaptainRole.showsCreatorBadge == true)
        #expect(matchedCaptainRole.roleText == "Captain".localized)
    }

    /// SRS L126 (owner 2026-12-23): an account that is not a child's shows "Wayfinder"
    /// whatever its stored role (every new member is stored as `scout`).
    @Test func aTeenOrAdultWhoIsNotACaptainShowsWayfinderWithoutBadge() {
        let scout = FamilyMemberRolePresentation.make(
            role: .scout,
            memberUserId: "scout-1",
            familyCreatorId: "founder",
            isChild: false
        )
        let sergeant = FamilyMemberRolePresentation.make(
            role: .sergeant,
            memberUserId: "sergeant-1",
            familyCreatorId: "founder",
            isChild: false
        )
        let retired = FamilyMemberRolePresentation.make(
            role: .retiredGeneral,
            memberUserId: "retired-1",
            familyCreatorId: "founder",
            isChild: false
        )

        #expect(scout.roleText == "Wayfinder".localized)
        #expect(sergeant.roleText == "Wayfinder".localized)
        #expect(retired.roleText == "Retired General".localized)
        #expect(scout.showsCreatorBadge == false)
        #expect(sergeant.showsCreatorBadge == false)
        #expect(retired.showsCreatorBadge == false)
    }

    /// SRS L126 (owner 2026-12-23): "Scouts are the child accounts".
    @Test func aChildAccountShowsScoutWhateverItsStoredRole() {
        for role in [FamilyMember.FamilyRole.scout, .sergeant] {
            let child = FamilyMemberRolePresentation.make(
                role: role,
                memberUserId: "child-1",
                familyCreatorId: "founder",
                isChild: true
            )
            #expect(child.roleText == "Scout".localized)
            #expect(child.showsCreatorBadge == false)
        }
    }

    /// Rights go by stored role: a captain's name never follows the age group.
    @Test func aCaptainStaysCaptainEvenWithAChildProjection() {
        let captain = FamilyMemberRolePresentation.make(
            role: .captain,
            memberUserId: "captain-1",
            familyCreatorId: "founder",
            isChild: true
        )
        #expect(captain.roleText == "Captain".localized)
    }

    @Test func missingCreatorIdFallsBackToCreatorRoleForBadge() {
        let presentation = FamilyMemberRolePresentation.make(
            role: .creator,
            memberUserId: "founder",
            familyCreatorId: nil,
            isChild: false
        )
        #expect(presentation.roleText == "Captain".localized)
        #expect(presentation.showsCreatorBadge == true)
    }
}
