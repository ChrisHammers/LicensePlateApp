//
//  TeenAgeGroupFamilyTests.swift
//  LicensePlateAppTests
//
//  SRS L125 v2 (owner 2026-12-22, "Teen should be similar to child, in terms of how it is
//  set"): a family manager sets the teen group the way a child is set — the controls by
//  group in the family settings, the three answers on the approval card, the payloads the
//  server reads, the "Teen" projections, and one sentence per teen refusal.
//

import Foundation
import SwiftData
import Testing
import FirebaseFunctions
@testable import LicensePlateApp

// MARK: - Controls by group, payloads, the month (pure)

@MainActor
struct FamilyAgeGroupControlTests {
    @Test func eachGroupIsOfferedTheOtherTwo() {
        #expect(FamilyAgeGroupControlPolicy.controls(for: .child) == [.setAsTeen, .setAsAdult])
        #expect(FamilyAgeGroupControlPolicy.controls(for: .teen) == [.markAsChild, .setAsAdult])
        #expect(FamilyAgeGroupControlPolicy.controls(for: .adult) == [.markAsChild, .setAsTeen])
    }

    @Test func theChildFlagWinsOverTheTeenCopy() {
        #expect(FamilyMemberAgeGroup.of(isChild: true, isTeen: true) == .child)
        #expect(FamilyMemberAgeGroup.of(isChild: false, isTeen: true) == .teen)
        #expect(FamilyMemberAgeGroup.of(isChild: false, isTeen: false) == .adult)
    }

    @Test func aChildSetAsATeenIsTheCorrectionWithTheTeenRecord() {
        let payload = FamilyChildStatusPayload.ageGroupChange(
            familyId: "fam-1", memberUserId: "kid",
            change: .childToTeen(reason: .childTurned13, adultYearMonth: 203006)
        )
        #expect(payload["familyId"] as? String == "fam-1")
        #expect(payload["memberId"] as? String == "kid")
        #expect(payload["isChild"] as? Bool == false)
        #expect(payload["correctionReason"] as? String == "child_turned_13")
        #expect(payload["ageGroup"] as? String == "teen")
        #expect(payload["adultYearMonth"] as? Int == 203006)
        #expect(payload["clientMetadata"] == nil, "the repository adds it as a sibling")
    }

    @Test func anAdultSetAsATeenSendsTheGroupAndTheMonthOnly() {
        let payload = FamilyChildStatusPayload.ageGroupChange(
            familyId: "fam-1", memberUserId: "m", change: .setTeen(adultYearMonth: 202805)
        )
        #expect(Set(payload.keys) == ["familyId", "memberId", "ageGroup", "adultYearMonth"])
        #expect(payload["ageGroup"] as? String == "teen")
        #expect(payload["adultYearMonth"] as? Int == 202805)
    }

    @Test func aTeenSetAsAnAdultSendsTheTeenReason() {
        for reason in TeenStatusCorrectionReason.allCases {
            let payload = FamilyChildStatusPayload.ageGroupChange(
                familyId: "fam-1", memberUserId: "m", change: .teenToAdult(reason: reason)
            )
            #expect(Set(payload.keys) == ["familyId", "memberId", "ageGroup", "correctionReason"])
            #expect(payload["ageGroup"] as? String == "adult")
            #expect(payload["correctionReason"] as? String == reason.rawValue)
        }
        #expect(TeenStatusCorrectionReason.allCases.map(\.rawValue) == ["flag_set_in_error", "teen_turned_18"])
    }

    /// Mirrors the server's `isValidAdultYearMonth`.
    @Test func theMonthIsThisMonthOrLaterAndAtMostSixYearsAhead() {
        let now = 202612
        #expect(TeenAdultYearMonthOptions.isValid(202612, currentYearMonth: now))
        #expect(TeenAdultYearMonthOptions.isValid(203212, currentYearMonth: now))
        #expect(!TeenAdultYearMonthOptions.isValid(203301, currentYearMonth: now))
        #expect(!TeenAdultYearMonthOptions.isValid(202611, currentYearMonth: now))
        #expect(!TeenAdultYearMonthOptions.isValid(202713, currentYearMonth: now))
        #expect(!TeenAdultYearMonthOptions.isValid(202700, currentYearMonth: now))
        #expect(!TeenAdultYearMonthOptions.isValid(nil, currentYearMonth: now))
        #expect(TeenAdultYearMonthOptions.yearOptions(currentYear: 2026) == Array(2026...2032))
    }
}

// MARK: - The approval card's answers by requester group (pure)

@MainActor
struct TeenApprovalChoiceTests {
    private let now = 202612

    /// Owner 2026-12-23 ("the same as a child"): a Wayfinder requester gets all three, as a
    /// child does; only an adult requester is not offered their own group.
    @Test func onlyAnAdultRequestersOwnGroupIsNotOffered() {
        #expect(ChildApprovalPolicy.offeredChoices(state: .notChild, requesterIsTeen: true) == [.child, .teen, .adult])
        #expect(ChildApprovalPolicy.offeredChoices(state: .notChild, requesterIsTeen: false) == [.child, .teen])
        #expect(ChildApprovalPolicy.offeredChoices(state: .alreadyChild, requesterIsTeen: false) == [.child, .teen, .adult])
        #expect(ChildApprovalPolicy.offeredChoices(state: .alreadyChild, requesterIsTeen: true) == [.child, .teen, .adult], "child wins")
        #expect(ChildApprovalPolicy.offeredChoices(state: .unknown, requesterIsTeen: false) == [.child, .teen, .adult])
    }

    /// Fix 6: an unreadable child flag with the pending row's teen mark is a teen: "An
    /// adult" asks for the teen evidence and sends `ageGroup: "adult"`.
    @Test func anUnreadableRequesterMarkedTeenIsATeen() {
        #expect(ChildApprovalPolicy.requesterGroup(state: .unknown, requesterIsTeen: true) == .teen)
        #expect(ChildApprovalPolicy.offeredChoices(state: .unknown, requesterIsTeen: true) == [.child, .teen, .adult])
        var draft = ChildApprovalDraft(isChild: false, nonChildGroup: .adult)
        #expect(ChildApprovalPolicy.showsTeenCorrectionBlock(state: .unknown, requesterIsTeen: true, draft: draft))
        #expect(!ChildApprovalPolicy.canApprove(state: .unknown, draft: draft, requesterIsTeen: true, currentYearMonth: now))
        draft.teenCorrection = TeenCorrectionDraft(reason: .flagSetInError, statusAcknowledged: true, guardianAffirmed: true)
        #expect(ChildApprovalPolicy.canApprove(state: .unknown, draft: draft, requesterIsTeen: true, currentYearMonth: now))
        let payload = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: true, declaration: draft
        )
        #expect(payload["ageGroup"] as? String == "adult")
        #expect(payload["correctionReason"] as? String == "flag_set_in_error")
        // Owner 2026-12-23: the answer is required, as a readable Wayfinder's is; "A
        // Wayfinder" keeps the group: no month, and the approval sends no group (a server
        // refusal re-reads the row).
        #expect(!ChildApprovalPolicy.isAnswerOptional(state: .unknown, requesterIsTeen: true))
        #expect(!ChildApprovalPolicy.canApprove(state: .unknown, draft: .initial(for: .unknown), requesterIsTeen: true, currentYearMonth: now))
        let keep = ChildApprovalDraft(isChild: false, nonChildGroup: .teen)
        #expect(!ChildApprovalPolicy.showsTeenMonthPicker(state: .unknown, requesterIsTeen: true, draft: keep))
        #expect(ChildApprovalPolicy.canApprove(state: .unknown, draft: keep, requesterIsTeen: true, currentYearMonth: now))
        let kept = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: true, declaration: keep
        )
        #expect(kept["isChild"] as? Bool == false)
        #expect(kept["ageGroup"] == nil)
        #expect(kept["adultYearMonth"] == nil)
    }

    /// Fix 7: the month is the server's (UTC), whatever the phone's time zone.
    @Test func theCurrentMonthIsUTC() throws {
        let lateUTC = try #require(ISO8601DateFormatter().date(from: "2026-12-31T23:30:00Z"))
        let earlyUTC = try #require(ISO8601DateFormatter().date(from: "2027-01-01T00:30:00Z"))
        #expect(TeenDeclarationPolicy.currentYearMonth(lateUTC) == 202612)
        #expect(TeenDeclarationPolicy.currentYearMonth(earlyUTC) == 202701)
    }

    /// Owner 2026-12-23 ("the same as a child"): a Wayfinder requester's answer is required,
    /// as a child requester's is; only an adult requester's is optional.
    @Test func onlyAnAdultRequestersAnswerIsOptional() {
        #expect(ChildApprovalPolicy.isAnswerOptional(state: .notChild, requesterIsTeen: false))
        #expect(!ChildApprovalPolicy.isAnswerOptional(state: .notChild, requesterIsTeen: true))
        #expect(!ChildApprovalPolicy.isAnswerOptional(state: .alreadyChild, requesterIsTeen: false))
        #expect(!ChildApprovalPolicy.isAnswerOptional(state: .alreadyChild, requesterIsTeen: true), "child wins")
        #expect(!ChildApprovalPolicy.isAnswerOptional(state: .unknown, requesterIsTeen: false))
        #expect(!ChildApprovalPolicy.canApprove(state: .unknown, draft: .initial(for: .unknown), requesterIsTeen: false, currentYearMonth: now))
        // No answer approves an adult requester (they stay an adult), never a Wayfinder.
        #expect(ChildApprovalPolicy.canApprove(state: .notChild, draft: .initial(for: .notChild), requesterIsTeen: false, currentYearMonth: now))
        #expect(!ChildApprovalPolicy.canApprove(state: .notChild, draft: .initial(for: .notChild), requesterIsTeen: true, currentYearMonth: now))
        #expect(ChildApprovalDraft.initial(for: .notChild).selectedChoice(state: .notChild) == nil)
    }

    @Test func aTeenAnswerWaitsForAValidMonth() {
        var draft = ChildApprovalDraft(isChild: false, nonChildGroup: .teen)
        #expect(ChildApprovalPolicy.showsTeenMonthPicker(state: .notChild, requesterIsTeen: false, draft: draft))
        #expect(ChildApprovalPolicy.showsTeenMonthPicker(state: .alreadyChild, requesterIsTeen: false, draft: draft))
        #expect(!ChildApprovalPolicy.canApprove(state: .notChild, draft: draft, currentYearMonth: now))
        draft.teenAdultYearMonth = 202611
        #expect(!ChildApprovalPolicy.canApprove(state: .notChild, draft: draft, currentYearMonth: now))
        draft.teenAdultYearMonth = 202805
        #expect(ChildApprovalPolicy.canApprove(state: .notChild, draft: draft, currentYearMonth: now))
        #expect(draft.selectedChoice(state: .notChild) == .teen)
    }

    @Test func aTeenSetAsAnAdultWaitsForTheReasonAndBothBoxes() {
        var draft = ChildApprovalDraft(isChild: false, nonChildGroup: .adult)
        #expect(ChildApprovalPolicy.showsTeenCorrectionBlock(state: .notChild, requesterIsTeen: true, draft: draft))
        #expect(!ChildApprovalPolicy.showsTeenCorrectionBlock(state: .notChild, requesterIsTeen: false, draft: draft))
        #expect(!ChildApprovalPolicy.canApprove(state: .notChild, draft: draft, requesterIsTeen: true, currentYearMonth: now))
        draft.teenCorrection.reason = .teenTurned18
        draft.teenCorrection.statusAcknowledged = true
        #expect(!ChildApprovalPolicy.canApprove(state: .notChild, draft: draft, requesterIsTeen: true, currentYearMonth: now))
        draft.teenCorrection.guardianAffirmed = true
        #expect(ChildApprovalPolicy.canApprove(state: .notChild, draft: draft, requesterIsTeen: true, currentYearMonth: now))
    }

    /// A child requester set as a teen: today's correction (reason and boxes) and the month.
    @Test func aChildSetAsATeenNeedsTheCorrectionAndTheMonth() {
        var draft = ChildApprovalDraft(isChild: false, nonChildGroup: .teen, teenAdultYearMonth: 202805)
        #expect(ChildApprovalPolicy.showsCorrectionBlock(state: .alreadyChild, draft: draft))
        #expect(!ChildApprovalPolicy.canApprove(state: .alreadyChild, draft: draft, currentYearMonth: now))
        draft.correction.reason = .childTurned13
        draft.correction.statusAcknowledged = true
        draft.correction.guardianAffirmed = true
        #expect(ChildApprovalPolicy.canApprove(state: .alreadyChild, draft: draft, currentYearMonth: now))
        // Today's "not a child" (no group chosen) still reads as "An adult" there.
        #expect(ChildApprovalDraft(isChild: false).selectedChoice(state: .alreadyChild) == .adult)
    }

    @Test func theTeenAnswerSendsTheGroupAndTheMonth() {
        let draft = ChildApprovalDraft(isChild: false, nonChildGroup: .teen, teenAdultYearMonth: 202805)
        let payload = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: true, declaration: draft
        )
        #expect(payload["isChild"] as? Bool == false)
        #expect(payload["ageGroup"] as? String == "teen")
        #expect(payload["adultYearMonth"] as? Int == 202805)
        #expect(payload["correctionReason"] == nil)
    }

    @Test func aChildSetAsATeenSendsTheChildReasonWithTheTeenRecord() {
        var draft = ChildApprovalDraft(isChild: false, nonChildGroup: .teen, teenAdultYearMonth: 202805)
        draft.correction.reason = .flagSetInError
        draft.correction.statusAcknowledged = true
        draft.correction.guardianAffirmed = true
        let payload = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: true, declaration: draft
        )
        #expect(payload["ageGroup"] as? String == "teen")
        #expect(payload["adultYearMonth"] as? Int == 202805)
        #expect(payload["correctionReason"] as? String == "flag_set_in_error")
        #expect(payload["consentAcknowledged"] as? Bool == true)
        #expect(payload["guardianAffirmed"] as? Bool == true)
    }

    @Test func aTeenSetAsAnAdultSendsTheTeenReasonAndBothBoxes() {
        var draft = ChildApprovalDraft(isChild: false, nonChildGroup: .adult)
        draft.teenCorrection = TeenCorrectionDraft(reason: .teenTurned18, statusAcknowledged: true, guardianAffirmed: true)
        let payload = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: true, declaration: draft
        )
        #expect(payload["ageGroup"] as? String == "adult")
        #expect(payload["correctionReason"] as? String == "teen_turned_18")
        #expect(payload["consentAcknowledged"] as? Bool == true)
        #expect(payload["guardianAffirmed"] as? Bool == true)
        #expect(payload["adultYearMonth"] == nil)
    }

    /// No answer, or an adult requester left as an adult: today's plain approval.
    @Test func noAnswerSendsNoGroup() {
        let payload = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: true, declaration: .initial(for: .notChild)
        )
        #expect(payload["isChild"] as? Bool == false)
        #expect(payload["ageGroup"] == nil)
        #expect(payload["adultYearMonth"] == nil)
        let declined = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: false,
            declaration: ChildApprovalDraft(isChild: false, nonChildGroup: .teen, teenAdultYearMonth: 202805)
        )
        #expect(declined["ageGroup"] == nil)
    }
}

// MARK: - The approval card's view model

@MainActor
struct TeenApprovalViewModelTests {
    @MainActor
    private final class World {
        var requesterIsTeen = false
        var targetFlag: Bool? = false
        private(set) var respondCalls: [ChildApprovalDraft?] = []

        func dependencies() -> FamilyPendingApprovalsViewModel.Dependencies {
            FamilyPendingApprovalsViewModel.Dependencies(
                resolveIsChildAccount: { [weak self] _ in self?.targetFlag },
                respondToPendingRequest: { [weak self] _, _, _, declaration in
                    self?.respondCalls.append(declaration)
                },
                fetchPendingRequests: { _ in throw CancellationError() },
                isRequesterTeen: { [weak self] _, _ in self?.requesterIsTeen ?? false },
                currentYearMonth: { 202612 }
            )
        }
    }

    private func make(_ world: World) async throws -> (FamilyPendingApprovalsViewModel, PendingJoinRequest) {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
        let context = ModelContext(container)
        let request = PendingJoinRequest(requestId: "req-1", familyId: "fam-1", userId: "target-1", requestedBy: "target-1", method: .code)
        context.insert(request)
        try context.save()
        let repository = FamilyRepository()
        repository.setModelContext(context)
        let viewModel = FamilyPendingApprovalsViewModel(
            familyId: "fam-1",
            familyRepository: repository,
            userRepository: UserRepository(),
            analytics: MockAnalyticsService(),
            dependencies: world.dependencies()
        )
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "captain", userName: "captain", firebaseUID: "captain")
        viewModel.configure(authService: auth, modelContext: context)
        viewModel.onAppear()
        await viewModel.resolveChildTargetStates()
        return (viewModel, request)
    }

    @Test func aTeenRequesterSetAsAnAdultApprovesOnlyWithTheEvidence() async throws {
        let world = World()
        world.requesterIsTeen = true
        let (vm, request) = try await make(world)
        #expect(vm.offeredAgeGroupChoices(for: request) == [.child, .teen, .adult])
        #expect(!vm.canApprove(request: request), "a Wayfinder requester answers, as a child requester does")

        vm.setAgeGroupChoice(.adult, for: request)
        #expect(!vm.canApprove(request: request))
        vm.setTeenCorrectionReason(.flagSetInError, for: request)
        vm.setTeenCorrectionAcknowledged(true, for: request)
        vm.setTeenCorrectionGuardianAffirmed(true, for: request)
        #expect(vm.canApprove(request: request))

        _ = await vm.approve(request: request)
        let sent = try #require(world.respondCalls.last ?? nil)
        #expect(sent.isChild == false)
        #expect(sent.nonChildGroup == .adult)
        #expect(sent.teenCorrection.isComplete)
    }

    @Test func anAdultRequesterSetAsATeenApprovesWithTheMonth() async throws {
        let world = World()
        let (vm, request) = try await make(world)
        #expect(vm.offeredAgeGroupChoices(for: request) == [.child, .teen])
        #expect(vm.teenAdultYearOptions == Array(2026...2032))

        vm.setAgeGroupChoice(.teen, for: request)
        #expect(!vm.canApprove(request: request))
        vm.setTeenAdultYearMonth(202805, for: request)
        #expect(vm.canApprove(request: request))

        _ = await vm.approve(request: request)
        let sent = try #require(world.respondCalls.last ?? nil)
        #expect(sent.nonChildGroup == .teen)
        #expect(sent.teenAdultYearMonth == 202805)
    }

    /// Tapping the chosen answer again clears an optional answer; switching drops the other
    /// answer's evidence.
    @Test func clearingAndSwitchingTheAnswerDropsItsEvidence() async throws {
        let world = World()
        let (vm, request) = try await make(world)
        vm.setAgeGroupChoice(.teen, for: request)
        vm.setTeenAdultYearMonth(202805, for: request)
        vm.setAgeGroupChoice(nil, for: request)
        #expect(vm.childDraft(for: request) == .initial(for: .notChild))

        vm.setAgeGroupChoice(.teen, for: request)
        #expect(vm.childDraft(for: request).teenAdultYearMonth == nil)
        vm.setTeenAdultYearMonth(202805, for: request)
        vm.setAgeGroupChoice(.child, for: request)
        #expect(vm.childDraft(for: request).isChild == true)
        #expect(vm.childDraft(for: request).teenAdultYearMonth == nil)
        #expect(!vm.canApprove(request: request), "a child answer needs the consent boxes")
    }

    /// Owner 2026-12-23 ("the same as a child"): a Wayfinder requester's "A Wayfinder" is
    /// the answer that keeps the group: no month is asked and none is sent (another month is
    /// a change the server holds to the clear rules), and the answer cannot be cleared.
    @Test func aWayfinderRequesterKeepsTheirGroupByAnsweringAWayfinder() async throws {
        let world = World()
        world.requesterIsTeen = true
        let (vm, request) = try await make(world)
        #expect(!vm.canApprove(request: request))
        vm.setAgeGroupChoice(.teen, for: request)
        #expect(vm.childDraft(for: request).selectedChoice(state: .notChild) == .teen)
        #expect(vm.canApprove(request: request), "no month is asked to keep the group")
        vm.setAgeGroupChoice(nil, for: request)
        #expect(vm.childDraft(for: request).nonChildGroup == .teen, "a required answer cannot be cleared")

        _ = await vm.approve(request: request)
        let sent = try #require(world.respondCalls.last ?? nil)
        let payload = FamilyChildStatusPayload.respondToPendingRequest(
            familyId: "fam-1", requestId: "req-1", approve: true, declaration: sent
        )
        #expect(payload["isChild"] as? Bool == false)
        #expect(payload["ageGroup"] == nil)
        #expect(payload["adultYearMonth"] == nil)
    }

    /// A child requester's answer is required: nil cannot clear it.
    @Test func aChildRequestersAnswerCannotBeCleared() async throws {
        let world = World()
        world.targetFlag = true
        let (vm, request) = try await make(world)
        #expect(vm.offeredAgeGroupChoices(for: request) == [.child, .teen, .adult])
        vm.setAgeGroupChoice(.teen, for: request)
        vm.setAgeGroupChoice(nil, for: request)
        #expect(vm.childDraft(for: request).nonChildGroup == .teen)
    }
}

// MARK: - The family settings' "Set as a teen" / "Set as an adult"

@MainActor
struct TeenFamilySettingsTests {
    private struct Harness {
        let viewModel: FamilySettingsViewModel
        let service: MockFamilyChildStatusService
        let analytics: MockAnalyticsService
    }

    private func make(childIds: Set<String> = [], teenIds: Set<String> = []) throws -> Harness {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
        let context = ModelContext(container)
        let familyId = "fam-1"
        context.insert(Family(familyId: familyId, name: "Hammers", creatorId: "creator"))
        context.insert(FamilyMember(familyId: familyId, userId: "creator", role: .creator))
        context.insert(FamilyMember(familyId: familyId, userId: "captain", role: .captain))
        context.insert(FamilyMember(familyId: familyId, userId: "scout", role: .scout))
        try context.save()

        let repository = FamilyRepository()
        repository.setModelContext(context)
        repository.applyChildMemberFlags(Dictionary(uniqueKeysWithValues: childIds.map { ($0, true) }), familyId: familyId)
        repository.applyTeenMemberIds(teenIds, familyId: familyId)

        let service = MockFamilyChildStatusService()
        let analytics = MockAnalyticsService()
        let viewModel = FamilySettingsViewModel(
            familyRepository: repository,
            authService: FirebaseAuthService(),
            childStatusService: service,
            analytics: analytics,
            currentYearProvider: { 2026 },
            currentYearMonthProvider: { 202612 }
        )
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "captain", userName: "captain", firebaseUID: "captain")
        viewModel.setAuthService(auth)
        viewModel.loadData(familyId: familyId)
        return Harness(viewModel: viewModel, service: service, analytics: analytics)
    }

    private let scout = FamilyChildMemberTarget(memberUserId: "scout", displayName: "Sam")

    @Test func theTeenBadgeComesFromTheRepositoryAndTheChildFlagWins() throws {
        let teen = try make(teenIds: ["scout"])
        #expect(teen.viewModel.isTeenMember(memberId: "scout"))
        #expect(teen.viewModel.memberAgeGroup(memberId: "scout") == .teen)
        #expect(!teen.viewModel.isTeenMember(memberId: "captain"))

        let both = try make(childIds: ["scout"], teenIds: ["scout"])
        #expect(!both.viewModel.isTeenMember(memberId: "scout"))
        #expect(both.viewModel.memberAgeGroup(memberId: "scout") == .child)
    }

    @Test func anAdultSetAsATeenSendsTheMonthAndSaysSaved() async throws {
        let harness = try make()
        let vm = harness.viewModel
        vm.beginSetAsTeen(scout)
        #expect(vm.teenSetTarget != nil)
        #expect(!vm.teenSetTargetIsChild)
        #expect(!vm.canConfirmSetAsTeen)
        vm.teenSetAdultYearMonth = 202805
        #expect(vm.canConfirmSetAsTeen)
        vm.confirmSetAsTeen()
        #expect(vm.teenSetTarget == nil)
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.service.setAgeGroupCalls == [.init(familyId: "fam-1", memberUserId: "scout", change: .setTeen(adultYearMonth: 202805))])
        #expect(vm.ageGroupSavedMessage == "family.age_group.saved".localized("Sam"))
        #expect(!harness.analytics.loggedEvents.contains { if case .familyChildStatusCorrected = $0 { return true }; return false })
    }

    @Test func aChildSetAsATeenNeedsTheReasonAndLogsTheCorrection() async throws {
        let harness = try make(childIds: ["scout"])
        let vm = harness.viewModel
        vm.beginSetAsTeen(scout)
        #expect(vm.teenSetTargetIsChild)
        vm.teenSetAdultYearMonth = 202805
        #expect(!vm.canConfirmSetAsTeen)
        vm.teenSetReason = .childTurned13
        #expect(vm.canConfirmSetAsTeen)
        vm.confirmSetAsTeen()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.service.setAgeGroupCalls.first?.change == .childToTeen(reason: .childTurned13, adultYearMonth: 202805))
        #expect(harness.analytics.loggedEvents.contains { event in
            if case .familyChildStatusCorrected(let reason) = event { return reason == "child_turned_13" }
            return false
        })
    }

    @Test func aPastOrFarMonthCannotBeSaved() throws {
        let harness = try make()
        let vm = harness.viewModel
        vm.beginSetAsTeen(scout)
        vm.teenSetAdultYearMonth = 202611
        #expect(!vm.canConfirmSetAsTeen)
        vm.teenSetAdultYearMonth = 203301
        #expect(!vm.canConfirmSetAsTeen)
        vm.confirmSetAsTeen()
        #expect(harness.service.setAgeGroupCalls.isEmpty)
    }

    @Test func aTeenIsNotOfferedSetAsATeen() throws {
        let harness = try make(teenIds: ["scout"])
        harness.viewModel.beginSetAsTeen(scout)
        #expect(harness.viewModel.teenSetTarget == nil)
    }

    @Test func aTeenSetAsAnAdultSendsTheTeenReason() async throws {
        let harness = try make(teenIds: ["scout"])
        let vm = harness.viewModel
        vm.beginSetAsAdult(scout)
        #expect(vm.teenAdultTarget != nil)
        #expect(vm.childCorrectionTarget == nil)
        vm.applyTeenToAdult(reason: .teenTurned18)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(harness.service.setAgeGroupCalls.first?.change == .teenToAdult(reason: .teenTurned18))
        #expect(vm.ageGroupSavedMessage == "family.age_group.saved".localized("Sam"))
    }

    /// A child's "Set as an adult" is today's correction dialog and call, now with "Saved".
    @Test func aChildSetAsAnAdultIsTodaysCorrection() async throws {
        let harness = try make(childIds: ["scout"])
        let vm = harness.viewModel
        vm.beginSetAsAdult(scout)
        #expect(vm.childCorrectionTarget != nil)
        #expect(vm.teenAdultTarget == nil)
        vm.applyCorrection(reason: .flagSetInError)
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(harness.service.setChildStatusCalls.first?.isChild == false)
        #expect(harness.service.setAgeGroupCalls.isEmpty)
        #expect(vm.ageGroupSavedMessage == "family.age_group.saved".localized("Sam"))
    }

    @Test func cancellingSendsNothing() async throws {
        let harness = try make(teenIds: ["scout"])
        let vm = harness.viewModel
        vm.beginSetAsAdult(scout)
        vm.cancelTeenToAdult()
        vm.applyTeenToAdult(reason: .flagSetInError)
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.setAgeGroupCalls.isEmpty)
    }
}

// MARK: - Projections and refusals

@MainActor
struct TeenFamilyProjectionTests {
    @Test func theTeenMemberCopyIsReadAndTheChildFlagWins() {
        let ids = FamilyRepository.parseTeenMemberIds(documents: [
            (id: "teen", data: ["isTeen": true]),
            (id: "both", data: ["isTeen": true, "isChild": true]),
            (id: "adult", data: ["isTeen": false]),
            (id: "old", data: [:]),
        ])
        #expect(ids == ["teen"])
    }

    @Test func thePendingRowsTeenMarkIsRead() {
        let ids = FamilyRepository.parsePendingRequesterTeenIds(documents: [
            (requestId: "r1", data: ["requesterIsTeen": true]),
            (requestId: "r2", data: ["requesterIsTeen": false]),
            (requestId: "r3", data: [:]),
        ])
        #expect(ids == ["r1"])
    }

    private func refusal(_ reason: String, code: FunctionsErrorCode = .failedPrecondition) -> NSError {
        NSError(
            domain: FunctionsErrorDomain,
            code: code.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "server English", FunctionsErrorDetailsKey: ["reason": reason]]
        )
    }

    @Test func eachTeenRefusalHasItsOwnSentence() {
        var keys: Set<String> = []
        for reason in FamilyChildApprovalRejection.teenRefusalReasons {
            let key = FamilyChildApprovalRejection.teenRefusalMessageKey(refusal(reason))
            #expect(key == "callable.error.\(reason)", "\(reason)")
            if let key { keys.insert(key) }
        }
        #expect(keys.count == FamilyChildApprovalRejection.teenRefusalReasons.count)
        #expect(FamilyChildApprovalRejection.teenRefusalMessageKey(refusal("child_clear_evidence_required")) == nil)
        #expect(FamilyChildApprovalRejection.teenRefusalMessageKey(NSError(domain: "other", code: 9)) == nil)
    }

    @Test func theRepositoryKeepsTheCodeAndReplacesTheMessage() throws {
        let original = refusal("member_not_teen")
        let mapped = try #require(FamilyRepository.teenRefusalError(original) as NSError?)
        #expect(mapped.domain == FunctionsErrorDomain)
        #expect(mapped.code == original.code)
        #expect(mapped.localizedDescription == "callable.error.member_not_teen".localized)
        #expect(CallableServerErrorText.reason(of: mapped) == "member_not_teen")
        #expect(FamilyRepository.teenRefusalError(refusal("member_not_found")) == nil)
    }
}

// MARK: - The family dashboard's "Teen" badge

@MainActor
struct TeenFamilyDashboardTests {
    private let familyId = "fam-dash"

    /// The dashboard view model the way the view builds it, with the family published the way
    /// the listener publishes it. The signed-in user has no active family on purpose, so no
    /// Firestore load starts; the projections then arrive on the repository's own channels.
    private func make() throws -> (FamilyDashboardViewModel, FamilyRepository, FirebaseAuthService) {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
        let context = ModelContext(container)
        context.insert(Family(familyId: familyId, name: "Hammers", creatorId: "creator"))
        context.insert(FamilyMember(familyId: familyId, userId: "creator", role: .creator))
        context.insert(FamilyMember(familyId: familyId, userId: "teen", role: .scout))
        context.insert(FamilyMember(familyId: familyId, userId: "kid", role: .scout))
        try context.save()

        let repository = FamilyRepository()
        repository.currentUserIdProvider = { "creator" }
        repository.setModelContext(context)
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "creator", userName: "creator", firebaseUID: "creator")
        let viewModel = FamilyDashboardViewModel(
            familyRepository: repository,
            userRepository: UserRepository(),
            authService: FirebaseAuthService()
        )
        viewModel.setAuthService(auth)
        repository.families = [try #require(repository.getFamily(familyId: familyId))]
        return (viewModel, repository, auth)
    }

    @Test func theTeenBadgeFollowsTheRepositoryAndTheChildFlagWins() throws {
        let (viewModel, repository, _) = try make()
        #expect(viewModel.family?.familyId == familyId)
        repository.applyChildMemberFlags(["kid": true], familyId: familyId)
        // The repository's parse already leaves a child out; the dashboard keeps the rule itself too.
        repository.applyTeenMemberIds(["teen", "kid"], familyId: familyId)
        repository.applyTeenMemberIds(["creator"], familyId: "other-family")

        #expect(viewModel.isTeenMember(memberId: "teen"))
        #expect(!viewModel.isChildMember(memberId: "teen"))
        #expect(viewModel.isChildMember(memberId: "kid"))
        #expect(!viewModel.isTeenMember(memberId: "kid"))
        #expect(!viewModel.isTeenMember(memberId: "creator"))

        repository.applyTeenMemberIds([], familyId: familyId)
        #expect(!viewModel.isTeenMember(memberId: "teen"))
    }

    @Test func leavingTheFamilyClearsTheTeenBadgeWithTheChildBadge() throws {
        let (viewModel, repository, auth) = try make()
        repository.applyChildMemberFlags(["kid": true], familyId: familyId)
        repository.applyTeenMemberIds(["teen"], familyId: familyId)
        #expect(viewModel.isTeenMember(memberId: "teen"))
        #expect(viewModel.isChildMember(memberId: "kid"))

        // The user record comes back with no active family: the dashboard's clearing moment.
        auth.currentUser = AppUser(id: "creator", userName: "creator", firebaseUID: "creator")
        #expect(viewModel.teenMemberIds.isEmpty)
        #expect(viewModel.childMemberIds.isEmpty)
        #expect(!viewModel.isTeenMember(memberId: "teen"))
    }
}
