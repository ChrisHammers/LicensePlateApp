//
//  FamilyCaptainRoleTests.swift
//  LicensePlateAppTests
//
//  SRS L126 (owner 2026-12-23): "Captain is an adult, but the second one should be marked by
//  the creator", one Captain besides the creator, and "Adults only" for creating a family.
//  The pure rules first, then the settings view model with a stand-in for the server.
//

import Foundation
import FirebaseFunctions
import SwiftData
import Testing
@testable import LicensePlateApp

// MARK: - The rules

struct FamilyCaptainRolePolicyTests {

    /// The creator looking at an adult member's row in a family with no Captain yet.
    private func action(
        actorIsCreator: Bool = true,
        currentUserId: String? = "creator",
        memberUserId: String = "mom",
        familyCreatorId: String? = "creator",
        memberRole: FamilyMember.FamilyRole = .scout,
        memberIsChild: Bool = false,
        memberIsTeen: Bool = false,
        captainCount: Int = 0
    ) -> FamilyCaptainRoleAction? {
        FamilyCaptainRolePolicy.action(
            actorIsCreator: actorIsCreator,
            currentUserId: currentUserId,
            memberUserId: memberUserId,
            familyCreatorId: familyCreatorId,
            memberRole: memberRole,
            memberIsChild: memberIsChild,
            memberIsTeen: memberIsTeen,
            captainCount: captainCount
        )
    }

    @Test func oneCaptainBesidesTheCreator() {
        #expect(FamilyCaptainRolePolicy.maxCaptainsBesideCreator == 1)
    }

    @Test func theCreatorCanNameAnAdultStoredAsScoutOrWayfinder() {
        #expect(action(memberRole: .scout) == .make)
        #expect(action(memberRole: .sergeant) == .make)
    }

    @Test func theCreatorCanTakeTheRoleBackFromTheCaptain() {
        #expect(action(memberRole: .captain, captainCount: 1) == .takeBack)
    }

    @Test func onlyTheCreatorGetsAControl() {
        #expect(action(actorIsCreator: false) == nil)
        #expect(action(actorIsCreator: false, memberRole: .captain, captainCount: 1) == nil)
    }

    @Test func noControlWithoutASignedInViewer() {
        #expect(action(currentUserId: nil) == nil)
        #expect(action(currentUserId: "") == nil)
    }

    @Test func noControlOnTheCreatorsOwnRow() {
        #expect(action(memberUserId: "creator", memberRole: .creator) == nil)
        // A stored role that says scout does not open the creator's row either.
        #expect(action(memberUserId: "creator", memberRole: .scout) == nil)
    }

    @Test func aChildOrATeenIsNotOfferedTheRole() {
        #expect(action(memberIsChild: true) == nil)
        #expect(action(memberIsTeen: true) == nil)
        #expect(action(memberIsChild: true, memberIsTeen: true) == nil)
    }

    @Test func noSecondNamingWhileTheFamilyHasItsCaptain() {
        #expect(action(memberUserId: "uncle", captainCount: 1) == nil)
    }

    @Test func aRetiredGeneralGetsNoControl() {
        #expect(action(memberRole: .retiredGeneral) == nil)
    }

    @Test func theRoleSentToTheServer() {
        #expect(FamilyCaptainRoleAction.make.newRole == .captain)
        #expect(FamilyCaptainRoleAction.takeBack.newRole == .scout)
        #expect(FamilyCaptainRoleAction.make.newRole.rawValue == "captain")
        #expect(FamilyCaptainRoleAction.takeBack.newRole.rawValue == "scout")
    }

    // MARK: Adults only

    @Test func onlyAnAdultIsOfferedCreateAFamily() {
        #expect(FamilyCreationPolicy.offersCreateFamily(isChildSession: false, isTeenSession: false))
        #expect(!FamilyCreationPolicy.offersCreateFamily(isChildSession: false, isTeenSession: true))
        #expect(!FamilyCreationPolicy.offersCreateFamily(isChildSession: true, isTeenSession: false))
        #expect(!FamilyCreationPolicy.offersCreateFamily(isChildSession: true, isTeenSession: true))
    }

    @Test @MainActor func onboardingSendsATeenToJoinAFamily() {
        #expect(OnboardingCoordinator.familySetupStep(ageCategory: .teenAdult, isTeenSession: true) == .joinFamily)
        #expect(OnboardingCoordinator.familySetupStep(ageCategory: .teenAdult, isTeenSession: false) == .createFamily)
        #expect(OnboardingCoordinator.familySetupStep(ageCategory: nil, isTeenSession: false) == .createFamily)
        // A child stays join-only whatever the teen read says.
        #expect(OnboardingCoordinator.familySetupStep(ageCategory: .under13, isTeenSession: false) == .joinFamily)
        #expect(OnboardingCoordinator.familySetupStep(ageCategory: .under13, isTeenSession: true) == .joinFamily)
    }

    // MARK: What cannot be done to a Captain

    @Test func aCaptainIsNotOfferedTheChildOrTeenMark() {
        let onCaptain = FamilyChildManagePolicy.canManageChildStatus(
            isCaptainOrCreator: true,
            currentUserId: "creator",
            memberUserId: "mom",
            familyCreatorId: "creator",
            memberRole: .captain
        )
        #expect(!onCaptain)
        let onScout = FamilyChildManagePolicy.canManageChildStatus(
            isCaptainOrCreator: true,
            currentUserId: "creator",
            memberUserId: "mom",
            familyCreatorId: "creator",
            memberRole: .scout
        )
        #expect(onScout)
    }

    @Test func aCaptainCannotRemoveTheCreatorOrACaptain() {
        func canRemove(_ memberId: String, _ role: FamilyMember.FamilyRole) -> Bool {
            FamilyMemberRemovalPolicy.canRemove(
                actorIsCreator: false,
                actorIsCaptainOrCreator: true,
                currentUserId: "mom",
                memberUserId: memberId,
                familyCreatorId: "creator",
                memberRole: role
            )
        }
        #expect(!canRemove("creator", .creator))
        #expect(!canRemove("other", .captain))
        #expect(canRemove("uncle", .scout))
    }

    // MARK: Each refusal has its own sentence

    @Test func everyNewRefusalHasItsOwnSentenceInThreeLanguages() throws {
        let reasons = [
            "teen_cannot_create_family",
            "manager_not_adult",
            "captain_change_creator_only",
            "captain_target_is_child",
            "captain_target_is_teen",
            "captain_target_not_registered",
            "captain_limit_reached",
            "member_is_captain",
        ]
        let keys = reasons.compactMap { CallableServerErrorText.reasonMessageKeys[$0] }
        #expect(keys.count == reasons.count)
        #expect(Set(keys).count == reasons.count)
        for language in ["en", "es", "fr"] {
            let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
            let bundle = try #require(Bundle(path: path))
            var sentences = Set<String>()
            for key in keys {
                let text = bundle.localizedString(forKey: key, value: nil, table: nil)
                #expect(text != key, "\(key) has no \(language) sentence")
                sentences.insert(text)
            }
            #expect(sentences.count == keys.count, "two reasons share a sentence in \(language)")
        }
    }

    @Test func theApprovalAndTheMarkReadTheTwoNewReasons() {
        #expect(FamilyChildApprovalRejection.teenRefusalReasons.contains("manager_not_adult"))
        // The create refusal belongs to createFamily's own mapper, not to these screens.
        #expect(!FamilyChildApprovalRejection.teenRefusalReasons.contains("teen_cannot_create_family"))
        #expect(FamilyChildApprovalRejection.teenRefusalReasons.contains("member_is_captain"))
        func refusal(_ reason: String) -> NSError {
            NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.failedPrecondition.rawValue,
                userInfo: [FunctionsErrorDetailsKey: ["reason": reason]]
            )
        }
        #expect(
            FamilyChildApprovalRejection.teenRefusalMessageKey(refusal("member_is_captain"))
                == "callable.error.member_is_captain"
        )
        #expect(
            FamilyChildApprovalRejection.teenRefusalMessageKey(refusal("manager_not_adult"))
                == "callable.error.manager_not_adult"
        )
    }

    @Test func aRoleChangeRefusalBecomesItsSentence() {
        let error = NSError(
            domain: FunctionsErrorDomain,
            code: FunctionsErrorCode.failedPrecondition.rawValue,
            userInfo: [
                NSLocalizedDescriptionKey: "This family already has its second Captain",
                FunctionsErrorDetailsKey: ["reason": "captain_limit_reached"],
            ]
        )
        let shown = CallableServerErrorText.localized(error, callable: .changeFamilyMemberRole)
        #expect(shown.localizedDescription == "callable.error.captain_limit_reached".localized)
        #expect(shown.localizedDescription != "This family already has its second Captain")
    }
}

// MARK: - The settings view model

/// Stands in for the server: records each call and can refuse.
private final class FakeCaptainRoleService: FamilyCaptainRoleChanging {
    struct Call: Equatable {
        let familyId: String
        let memberId: String
        let action: FamilyCaptainRoleAction
    }
    private(set) var calls: [Call] = []
    var error: Error?

    func setCaptainRole(familyId: String, memberId: String, action: FamilyCaptainRoleAction) async throws {
        calls.append(Call(familyId: familyId, memberId: memberId, action: action))
        if let error { throw error }
    }
}

@MainActor
struct FamilySettingsCaptainRoleTests {

    private struct Harness {
        let viewModel: FamilySettingsViewModel
        let service: FakeCaptainRoleService
        let analytics: MockAnalyticsService
        let repository: FamilyRepository
        let familyId = "fam-1"
    }

    private func makeHarness(
        viewerId: String = "creator",
        members: [(String, FamilyMember.FamilyRole)] = [("mom", .scout), ("uncle", .scout), ("kid", .scout), ("teen", .scout)],
        childMemberIds: Set<String> = ["kid"],
        teenMemberIds: Set<String> = ["teen"]
    ) throws -> Harness {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        let context = ModelContext(container)
        let familyId = "fam-1"
        context.insert(Family(familyId: familyId, name: "Hammers", creatorId: "creator"))
        context.insert(FamilyMember(familyId: familyId, userId: "creator", role: .creator))
        for (userId, role) in members {
            context.insert(FamilyMember(familyId: familyId, userId: userId, role: role))
        }
        try context.save()

        let repository = FamilyRepository()
        repository.setModelContext(context)
        repository.applyChildMemberFlags(
            Dictionary(uniqueKeysWithValues: childMemberIds.map { ($0, true) }),
            familyId: familyId
        )
        repository.applyTeenMemberIds(teenMemberIds, familyId: familyId)

        let service = FakeCaptainRoleService()
        let analytics = MockAnalyticsService()
        let viewModel = FamilySettingsViewModel(
            familyRepository: repository,
            authService: FirebaseAuthService(),
            childStatusService: MockFamilyChildStatusService(),
            captainRoleService: service,
            analytics: analytics,
            currentYearProvider: { 2026 }
        )
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: viewerId, userName: viewerId, firebaseUID: viewerId)
        viewModel.setAuthService(auth)
        viewModel.loadData(familyId: familyId)
        return Harness(viewModel: viewModel, service: service, analytics: analytics, repository: repository)
    }

    private func role(_ harness: Harness, _ memberId: String) -> FamilyMember.FamilyRole? {
        harness.viewModel.members.first { $0.userId == memberId }?.roleEnum
    }

    private func loggedRoleChange(_ harness: Harness) -> Bool {
        harness.analytics.loggedEvents.contains { event in
            if case .familyRoleChanged = event { return true }
            return false
        }
    }

    @Test func theCreatorSeesMakeCaptainOnAdultsOnly() throws {
        let vm = try makeHarness().viewModel
        #expect(vm.captainRoleAction(memberId: "mom") == .make)
        #expect(vm.captainRoleAction(memberId: "uncle") == .make)
        #expect(vm.captainRoleAction(memberId: "kid") == nil)
        #expect(vm.captainRoleAction(memberId: "teen") == nil)
        #expect(vm.captainRoleAction(memberId: "creator") == nil)
        #expect(vm.captainRoleAction(memberId: "nobody") == nil)
    }

    @Test func namingACaptainAsksFirstThenCallsTheServerAndMovesTheRow() async throws {
        let harness = try makeHarness()
        let vm = harness.viewModel

        vm.beginCaptainRoleChange(memberId: "mom")
        #expect(vm.captainRoleTarget == FamilyCaptainRoleTarget(memberUserId: "mom", displayName: "Member".localized, action: .make))
        #expect(harness.service.calls.isEmpty)

        vm.confirmCaptainRoleChange()
        #expect(vm.captainRoleTarget == nil)
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.service.calls == [.init(familyId: "fam-1", memberId: "mom", action: .make)])
        #expect(role(harness, "mom") == .captain)
        #expect(vm.isChangingCaptainRole == false)
        #expect(vm.showErrorAlert == false)
        #expect(loggedRoleChange(harness))

        // The family has its Captain: that row offers the way back, no other row offers the role.
        #expect(vm.captainRoleAction(memberId: "mom") == .takeBack)
        #expect(vm.captainRoleAction(memberId: "uncle") == nil)
        // The mark is not offered on a Captain.
        #expect(vm.canManageChildStatus(memberId: "mom") == false)
        #expect(vm.canManageChildStatus(memberId: "uncle"))
    }

    @Test func takingTheRoleBackStoresScoutAgain() async throws {
        let harness = try makeHarness(members: [("mom", .captain), ("uncle", .scout)], childMemberIds: [], teenMemberIds: [])
        let vm = harness.viewModel
        #expect(vm.captainRoleAction(memberId: "mom") == .takeBack)
        #expect(vm.captainRoleAction(memberId: "uncle") == nil)

        vm.beginCaptainRoleChange(memberId: "mom")
        #expect(vm.captainRoleTarget?.action == .takeBack)
        vm.confirmCaptainRoleChange()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.service.calls == [.init(familyId: "fam-1", memberId: "mom", action: .takeBack)])
        #expect(role(harness, "mom") == .scout)
        #expect(vm.captainRoleAction(memberId: "mom") == .make)
        #expect(vm.captainRoleAction(memberId: "uncle") == .make)
    }

    @Test func cancelSendsNothing() async throws {
        let harness = try makeHarness()
        harness.viewModel.beginCaptainRoleChange(memberId: "mom")
        harness.viewModel.cancelCaptainRoleChange()
        harness.viewModel.confirmCaptainRoleChange()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.calls.isEmpty)
        #expect(role(harness, "mom") == .scout)
        #expect(!loggedRoleChange(harness))
    }

    @Test func aRefusalShowsItsSentenceAndLeavesTheRowAsItWas() async throws {
        let harness = try makeHarness()
        let vm = harness.viewModel
        harness.service.error = NSError(
            domain: FunctionsErrorDomain,
            code: FunctionsErrorCode.failedPrecondition.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "callable.error.captain_target_not_registered".localized]
        )

        vm.beginCaptainRoleChange(memberId: "mom")
        vm.confirmCaptainRoleChange()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.service.calls.count == 1)
        #expect(role(harness, "mom") == .scout)
        #expect(vm.showErrorAlert)
        #expect(vm.errorMessage == "callable.error.captain_target_not_registered".localized)
        #expect(vm.isChangingCaptainRole == false)
        #expect(!loggedRoleChange(harness))
        // The control is still there for another try.
        #expect(vm.captainRoleAction(memberId: "mom") == .make)
    }

    @Test func aChildATeenAndTheCreatorCannotEvenBeAskedAbout() async throws {
        let harness = try makeHarness()
        for memberId in ["kid", "teen", "creator", "nobody"] {
            harness.viewModel.beginCaptainRoleChange(memberId: memberId)
            #expect(harness.viewModel.captainRoleTarget == nil)
        }
        harness.viewModel.confirmCaptainRoleChange()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.calls.isEmpty)
    }

    @Test func aCaptainSeesNoControlAndCanSendNothing() async throws {
        let harness = try makeHarness(
            viewerId: "mom",
            members: [("mom", .captain), ("uncle", .scout)],
            childMemberIds: [],
            teenMemberIds: []
        )
        let vm = harness.viewModel
        #expect(vm.isCreator == false)
        #expect(vm.isCaptainOrCreator)
        for memberId in ["mom", "uncle", "creator"] {
            #expect(vm.captainRoleAction(memberId: memberId) == nil)
            vm.beginCaptainRoleChange(memberId: memberId)
            #expect(vm.captainRoleTarget == nil)
        }
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.calls.isEmpty)
        // What a Captain keeps: the mark on a member, and removal of a member who is not a manager.
        #expect(vm.canManageChildStatus(memberId: "uncle"))
        #expect(vm.canRemove(memberId: "uncle"))
        #expect(vm.canRemove(memberId: "creator") == false)
        #expect(vm.canManageChildStatus(memberId: "creator") == false)
    }

    @Test func aRowThatChangedWhileTheQuestionWasOpenSendsNothing() async throws {
        let harness = try makeHarness()
        let vm = harness.viewModel
        vm.beginCaptainRoleChange(memberId: "uncle")
        // Meanwhile the other adult became the Captain (another phone, the listener).
        harness.repository.applyLocalMemberRole(familyId: "fam-1", memberUserId: "mom", role: .captain)
        vm.loadData(familyId: "fam-1")
        vm.confirmCaptainRoleChange()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.calls.isEmpty)
        #expect(role(harness, "uncle") == .scout)
    }
}
