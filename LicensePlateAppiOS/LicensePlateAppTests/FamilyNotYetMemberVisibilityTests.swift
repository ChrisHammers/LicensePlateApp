//
//  FamilyNotYetMemberVisibilityTests.swift
//  LicensePlateAppTests
//
//  E1c (owner decision 2026-11-18, confirmed 2026-11-21): a person who is not yet in a family
//  — invited to it, or asking to join — is visible only to that family's managers (creator
//  and captains). Privacy Policy §12.5: a child's nickname and avatar are visible only to
//  members of their own family, and a not-yet-member is not one. The rules now deny the reads
//  (`firestore.rules`, pinned in `functions/rulesTests/firestoreRules.test.ts`); these pin the
//  client half: a member who is not a manager issues none of those reads, holds none of that
//  data, and loses it the moment a captain is demoted. Listener attachment needs a live
//  Firestore, so that part is pinned at the source, like `PushRegistrationPinTests`.
//

import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

@MainActor
@Suite(.serialized)
struct FamilyNotYetMemberVisibilityTests {

    private let familyId = "fam-e1c"
    private let creatorId = "creator-uid"
    private let scoutId = "scout-uid"
    private let joinerId = "joining-child-uid"
    private let inviteeId = "invited-child-uid"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [config]
        )
        return ModelContext(container)
    }

    /// A family with a creator and a scout, one live join request and one pending outgoing
    /// family invite — both naming a child who is not in the family.
    private func seed(_ context: ModelContext) throws {
        context.insert(Family(familyId: familyId, name: "Hammers", creatorId: creatorId))
        context.insert(FamilyMember(familyId: familyId, userId: creatorId, role: .creator))
        context.insert(FamilyMember(familyId: familyId, userId: scoutId, role: .scout))
        context.insert(
            PendingJoinRequest(
                requestId: "req-1",
                familyId: familyId,
                userId: joinerId,
                requestedBy: joinerId,
                method: .code
            )
        )
        context.insert(
            Invite(
                inviteId: "inv-1",
                type: .family,
                fromUserId: creatorId,
                toUserId: inviteeId,
                familyId: familyId,
                method: .search,
                expiresAt: Date().addingTimeInterval(86_400)
            )
        )
        try context.save()
    }

    private func auth(_ uid: String) -> FirebaseAuthService {
        let service = FirebaseAuthService()
        let user = AppUser(id: uid, userName: uid, firebaseUID: uid)
        user.activeFamilyId = familyId
        service.currentUser = user
        return service
    }

    /// Builds the dashboard view model the way the view does, then publishes the repository
    /// state the listeners would publish — family, roster, pending rows, family invites.
    private func makeDashboard(
        as uid: String
    ) throws -> (FamilyDashboardViewModel, FamilyRepository, ModelContext) {
        let context = try makeContext()
        try seed(context)
        let repository = FamilyRepository()
        repository.currentUserIdProvider = { uid }
        repository.setModelContext(context)

        let viewModel = FamilyDashboardViewModel(
            familyRepository: repository,
            userRepository: UserRepository(),
            authService: FirebaseAuthService()
        )
        viewModel.setAuthService(auth(uid))
        viewModel.setModelContext(context)

        repository.families = [try #require(repository.getFamily(familyId: familyId))]
        repository.familyMembers[familyId] = repository.getMembers(familyId: familyId)
        repository.pendingRequests[familyId] = repository.getPendingRequests(familyId: familyId)
        InviteRepository.shared.familyInvites = [
            try #require(InviteRepository.shared.getInvite(inviteId: "inv-1"))
        ]
        return (viewModel, repository, context)
    }

    private func setRole(
        _ role: FamilyMember.FamilyRole,
        for uid: String,
        in repository: FamilyRepository,
        context: ModelContext
    ) throws {
        let member = try #require(repository.getMembers(familyId: familyId).first { $0.userId == uid })
        member.role = role.rawValue
        try context.save()
        repository.familyMembers[familyId] = repository.getMembers(familyId: familyId)
    }

    // MARK: - The rule

    @Test("Only the creator and captains may see a not-yet-member")
    func policy() {
        func members(_ role: FamilyMember.FamilyRole) -> [FamilyMember] {
            [FamilyMember(familyId: "f", userId: "me", role: role)]
        }
        #expect(FamilyPendingVisibilityPolicy.callerIsManager(userId: "me", members: members(.creator)) == true)
        #expect(FamilyPendingVisibilityPolicy.callerIsManager(userId: "me", members: members(.captain)) == true)
        for role in [FamilyMember.FamilyRole.scout, .sergeant, .retiredGeneral] {
            #expect(FamilyPendingVisibilityPolicy.callerIsManager(userId: "me", members: members(role)) == false)
        }
        // Not known locally is not "no": an empty or cache-served roster must neither expose
        // nor revoke anything (the same trap `FamilyRosterPublishPolicy` documents).
        #expect(FamilyPendingVisibilityPolicy.callerIsManager(userId: "me", members: []) == nil)
        #expect(FamilyPendingVisibilityPolicy.callerIsManager(userId: nil, members: members(.creator)) == nil)
    }

    // MARK: - Dashboard

    @Test("A scout's dashboard exposes no pending request and no outgoing invite")
    func scoutSeesNoNotYetMembers() throws {
        let (viewModel, _, _) = try makeDashboard(as: scoutId)

        #expect(viewModel.members.count == 2, "the roster still loads for a scout")
        #expect(viewModel.canManageFamily == false)
        #expect(viewModel.pendingRequests.isEmpty)
        #expect(viewModel.pendingMemberRequestsCount == 0)
        #expect(viewModel.outgoingPendingInvites.isEmpty)
    }

    @Test("The creator's dashboard keeps Pending Approvals and Waiting for response")
    func creatorKeepsEverything() throws {
        let (viewModel, _, _) = try makeDashboard(as: creatorId)

        #expect(viewModel.canManageFamily)
        #expect(viewModel.pendingRequests.map(\.userId) == [joinerId])
        #expect(viewModel.pendingMemberRequestsCount == 1)
        #expect(viewModel.outgoingPendingInvites.compactMap(\.toUserId) == [inviteeId])
    }

    @Test("A demoted captain loses the lists and the family-invite listener at once")
    func demotionClears() throws {
        let (viewModel, repository, context) = try makeDashboard(as: creatorId)
        #expect(!viewModel.pendingRequests.isEmpty)
        #expect(!viewModel.outgoingPendingInvites.isEmpty)

        try setRole(.scout, for: creatorId, in: repository, context: context)

        #expect(viewModel.canManageFamily == false)
        #expect(viewModel.pendingRequests.isEmpty)
        #expect(viewModel.outgoingPendingInvites.isEmpty)
        #expect(InviteRepository.shared.familyInvites.isEmpty, "the family-invite listener was not stopped")
    }

    @Test("A promoted scout starts seeing the sections")
    func promotionShows() throws {
        let (viewModel, repository, context) = try makeDashboard(as: scoutId)
        #expect(viewModel.pendingRequests.isEmpty)

        try setRole(.captain, for: scoutId, in: repository, context: context)

        #expect(viewModel.canManageFamily)
        #expect(viewModel.pendingRequests.map(\.userId) == [joinerId])
        #expect(viewModel.outgoingPendingInvites.compactMap(\.toUserId) == [inviteeId])
    }

    // MARK: - Repository

    private func makeRepository(as uid: String) throws -> (FamilyRepository, ModelContext) {
        let context = try makeContext()
        try seed(context)
        let repository = FamilyRepository()
        repository.currentUserIdProvider = { uid }
        repository.setModelContext(context)
        repository.pendingRequests[familyId] = repository.getPendingRequests(familyId: familyId)
        repository.applyPendingIdentityStamps(
            ["req-1": try #require(PendingIdentityStamp(firestoreData: ["userName": "JoiningKid"]))],
            familyId: familyId
        )
        return (repository, context)
    }

    @Test("A roster that shows the caller is not a manager revokes every pending trace")
    func reconcileRevokesForNonManager() throws {
        let (repository, _) = try makeRepository(as: scoutId)

        repository.reconcilePendingAccess(familyId: familyId, members: repository.getMembers(familyId: familyId))

        #expect(repository.pendingRequests[familyId]?.isEmpty == true)
        #expect(repository.pendingIdentityStamp(familyId: familyId, requestId: "req-1") == nil)
        #expect(repository.getPendingRequests(familyId: familyId).isEmpty, "the SwiftData rows survived")
    }

    @Test("A manager's roster, or an unknown one, leaves pending data alone")
    func reconcileKeepsForManagerAndUnknown() throws {
        let (repository, _) = try makeRepository(as: creatorId)
        repository.reconcilePendingAccess(familyId: familyId, members: repository.getMembers(familyId: familyId))
        #expect(repository.pendingRequests[familyId]?.count == 1)
        #expect(repository.pendingIdentityStamp(familyId: familyId, requestId: "req-1") != nil)

        let (unknown, _) = try makeRepository(as: scoutId)
        unknown.reconcilePendingAccess(familyId: familyId, members: [])
        #expect(unknown.pendingRequests[familyId]?.count == 1)
        #expect(unknown.getPendingRequests(familyId: familyId).count == 1)
    }

    @Test("fetchPendingRequests issues no read for a known non-manager")
    func fetchIsGatedForNonManager() async throws {
        let (repository, _) = try makeRepository(as: scoutId)
        // No Firestore in this test: were the read issued, it would throw or hang here.
        let result = try await repository.fetchPendingRequests(familyId: familyId)
        #expect(result.isEmpty)
        #expect(repository.getPendingRequests(familyId: familyId).isEmpty)
    }

    // MARK: - Source pins (no seam without a live Firestore)

    private static func source(_ relativePath: String) throws -> String {
        try String(
            contentsOf: EgressTripwireTests.appDir.appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }

    /// The pending listener is no longer attached up front with the family and roster: it is
    /// attached only once the roster shows the caller is a manager.
    @Test func pendingListenerIsAttachedOnlyThroughTheRoleCheck() throws {
        let source = try Self.source("Repositories/FamilyRepository.swift")
        let start = try #require(SessionEndPathPinTests.functionBody(named: "startListening", in: source))
        #expect(!start.contains(".collection(\"pending\")"), "startListening attaches the pending listener for everyone")
        #expect(start.contains(".collection(\"members\")"), "the roster listener must stay")

        let members = try #require(SessionEndPathPinTests.functionBody(named: "handleMembersSnapshot", in: source))
        #expect(members.contains("reconcilePendingAccess(familyId: familyId"))

        // A denied pending listener must not take the roster listener down with it.
        let pending = try #require(SessionEndPathPinTests.functionBody(named: "handlePendingSnapshot", in: source))
        #expect(pending.contains("revokePendingAccess(familyId: familyId)"))
    }

    /// A pending listener dropped on its own (a code-7 denial) leaves `isListening` true, so
    /// every re-arm path (`reassertBoundFamilyListening`, dashboard load) lands in
    /// `startListening`'s same-family early return. That branch must re-run the role check,
    /// or a manager whose pending listener was denied once never gets it back.
    @Test func sameFamilyRearmReattachesPendingThroughTheRoleCheck() throws {
        let source = try Self.source("Repositories/FamilyRepository.swift")
        let start = try #require(SessionEndPathPinTests.functionBody(named: "startListening", in: source))
        let guardRange = try #require(start.range(of: "if isListening && currentFamilyId == familyId {"))
        let afterGuard = start[guardRange.upperBound...]
        let returnRange = try #require(afterGuard.range(of: "return"))
        let earlyBranch = afterGuard[..<returnRange.lowerBound]
        #expect(
            earlyBranch.contains("reconcilePendingAccess(familyId: familyId, members: getMembers(familyId: familyId))"),
            "the same-family early return skips the pending re-arm"
        )
    }

    /// The View makes no rule decision: the non-manager "Pending" section is gone, and
    /// "Waiting for response" renders whatever the view model exposes (nothing, for others).
    @Test func dashboardHasNoNonManagerPendingSection() throws {
        let view = try Self.source("Views/Family/FamilyDashboard.swift")
        #expect(!view.contains("Section(\"Pending\".localized)"))
        #expect(!view.contains("visible to all members"))
    }

    /// A non-manager's dashboard load issues no pending fetch and no family-invite listener.
    @Test func dashboardLoadGatesBothReadsOnTheRole() throws {
        let source = try Self.source("ViewModels/FamilyDashboardViewModel.swift")
        let load = try #require(SessionEndPathPinTests.functionBody(named: "loadData", in: source))
        let gate = try #require(load.range(of: "FamilyPendingVisibilityPolicy.callerIsManager("))
        let fetch = try #require(load.range(of: "fetchPendingRequests(familyId: activeFamilyId)"))
        #expect(gate.lowerBound < fetch.lowerBound)
        #expect(load.contains("callerManages ? try await familyRepository.fetchPendingRequests"))
    }
}
