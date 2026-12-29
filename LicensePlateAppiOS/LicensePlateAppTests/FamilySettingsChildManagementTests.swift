//
//  FamilySettingsChildManagementTests.swift
//  LicensePlateAppTests
//
//  COPPA F-8 (FR-2/5/20/29/30): the manage controls' gating and flows.
//  Every dependency is injected — isolated `FamilyRepository`, in-memory store, fake
//  callable service, spy analytics — so nothing here touches a singleton or Firebase.
//

import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

@MainActor
struct FamilySettingsChildManagementTests {

    private struct Harness {
        let viewModel: FamilySettingsViewModel
        let service: MockFamilyChildStatusService
        let analytics: MockAnalyticsService
        let repository: FamilyRepository
        let familyId = "fam-1"
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [config]
        )
    }

    private func auth(userId: String?) -> FirebaseAuthService {
        let auth = FirebaseAuthService()
        if let userId {
            auth.currentUser = AppUser(id: userId, userName: userId, firebaseUID: userId)
        }
        return auth
    }

    /// Builds the view model the way `FamilySettings` does: a THROWAWAY auth service in
    /// `init`, then the environment's real one via `setAuthService`.
    private func makeHarness(
        viewerId: String,
        viewerRole: FamilyMember.FamilyRole,
        creatorId: String = "creator",
        extraMembers: [(String, FamilyMember.FamilyRole)] = [("scout", .scout)],
        childMemberIds: Set<String> = [],
        configureAuthService: Bool = true
    ) throws -> Harness {
        let container = try makeContainer()
        let context = ModelContext(container)
        let familyId = "fam-1"

        context.insert(Family(familyId: familyId, name: "Hammers", creatorId: creatorId))
        context.insert(FamilyMember(familyId: familyId, userId: creatorId, role: .creator))
        if viewerId != creatorId {
            context.insert(FamilyMember(familyId: familyId, userId: viewerId, role: viewerRole))
        }
        for (userId, role) in extraMembers where userId != viewerId && userId != creatorId {
            context.insert(FamilyMember(familyId: familyId, userId: userId, role: role))
        }
        try context.save()

        let repository = FamilyRepository()
        repository.setModelContext(context)
        repository.applyChildMemberFlags(
            Dictionary(uniqueKeysWithValues: childMemberIds.map { ($0, true) }),
            familyId: familyId
        )

        let service = MockFamilyChildStatusService()
        let analytics = MockAnalyticsService()
        let viewModel = FamilySettingsViewModel(
            familyRepository: repository,
            // The throwaway the view builds in `init` — never the real viewer.
            authService: FirebaseAuthService(),
            childStatusService: service,
            analytics: analytics,
            currentYearProvider: { 2026 }
        )
        if configureAuthService {
            viewModel.setAuthService(auth(userId: viewerId))
        }
        viewModel.loadData(familyId: familyId)

        return Harness(viewModel: viewModel, service: service, analytics: analytics, repository: repository)
    }

    private func target(_ id: String, _ name: String = "Sam") -> FamilyChildMemberTarget {
        FamilyChildMemberTarget(memberUserId: id, displayName: name)
    }

    // MARK: - canManageChildStatus uses the CONFIGURED auth service (SRS §14)

    @Test func canManageChildStatusIsFalseWhileOnlyTheThrowawayAuthServiceIsSet() throws {
        // Regression pin: the view builds `FirebaseAuthService()` in `init` and swaps in
        // the environment instance in `onAppear`. Reading the throwaway would report a
        // signed-out viewer forever — or worse, gate off a stale identity.
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            configureAuthService: false
        )
        #expect(harness.viewModel.currentUserId == nil)
        #expect(harness.viewModel.canManageChildStatus == false)
        #expect(harness.viewModel.canManageChildStatus(memberId: "scout") == false)
    }

    @Test func canManageChildStatusFollowsTheConfiguredAuthService() throws {
        let harness = try makeHarness(viewerId: "captain", viewerRole: .captain)
        #expect(harness.viewModel.canManageChildStatus)
        #expect(harness.viewModel.canManageChildStatus(memberId: "scout"))

        // Swapping the configured service to a plain member revokes the controls.
        harness.viewModel.setAuthService(auth(userId: "scout"))
        #expect(harness.viewModel.canManageChildStatus == false)
        #expect(harness.viewModel.canManageChildStatus(memberId: "creator") == false)
    }

    @Test func managePolicyRefusesSelfAndCreatorTargets() throws {
        let harness = try makeHarness(viewerId: "captain", viewerRole: .captain)
        #expect(!harness.viewModel.canManageChildStatus(memberId: "captain"))
        #expect(!harness.viewModel.canManageChildStatus(memberId: "creator"))
        #expect(!harness.viewModel.canManageChildStatus(memberId: "not-a-member"))
    }

    // MARK: - Child projection (FR-20)

    @Test func childBadgeProjectionComesFromTheRepositoryNotTheModel() throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        #expect(harness.viewModel.isChildMember(memberId: "scout"))
        #expect(!harness.viewModel.isChildMember(memberId: "creator"))
        // §7.4: nothing was written to the frozen SwiftData model.
        #expect(harness.viewModel.members.contains { $0.userId == "scout" })
    }

    // MARK: - Mark as child (FR-2 set-true / FR-31)

    @Test func markAsChildRequiresBothAcknowledgmentsBeforeTheCallable() async throws {
        let harness = try makeHarness(viewerId: "captain", viewerRole: .captain)
        let vm = harness.viewModel

        vm.beginMarkAsChild(target("scout"))
        #expect(vm.childConsentTarget != nil)
        #expect(!vm.canConfirmMarkAsChild)

        vm.setChildConsentAcknowledged(true)
        #expect(!vm.canConfirmMarkAsChild)

        vm.setChildGuardianAffirmed(true)
        // Owner ruling 2026-08-28 (manager_set → email_plus): both boxes are no longer
        // enough — an existing member's only age-out source is the turns-13 attestation,
        // so Confirm stays disabled until it is chosen.
        #expect(!vm.canConfirmMarkAsChild)

        vm.setChildExpectedAgeOutYearMonth(203107)
        #expect(vm.canConfirmMarkAsChild)

        // FR-31: the acknowledgment pair is a single parent-instance event.
        #expect(harness.analytics.loggedEvents.contains { event in
            if case .familyChildConsentAcknowledged = event { return true }
            return false
        })

        vm.confirmMarkAsChild()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.service.setChildStatusCalls.count == 1)
        let call = try #require(harness.service.setChildStatusCalls.first)
        #expect(call.isChild)
        #expect(call.consentAcknowledged)
        #expect(call.guardianAffirmed)
        #expect(call.correctionReason == nil)
        #expect(vm.childConsentTarget == nil)
        #expect(harness.analytics.loggedEvents.contains { event in
            if case .familyChildStatusSet(let source) = event { return source == "family_settings" }
            return false
        })
    }

    @Test func markAsChildDoesNothingWithoutConsent() async throws {
        let harness = try makeHarness(viewerId: "captain", viewerRole: .captain)
        harness.viewModel.beginMarkAsChild(target("scout"))
        harness.viewModel.setChildConsentAcknowledged(true)
        harness.viewModel.confirmMarkAsChild()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.setChildStatusCalls.isEmpty)
    }

    @Test func markAsChildCarriesTheOptionalAgeOutYear() async throws {
        let harness = try makeHarness(viewerId: "captain", viewerRole: .captain)
        let vm = harness.viewModel
        vm.beginMarkAsChild(target("scout"))
        vm.setChildConsentAcknowledged(true)
        vm.setChildGuardianAffirmed(true)
        vm.setChildExpectedAgeOutYearMonth(203103)
        #expect(vm.expectedAgeOutYearOptions.first == 2026)
        vm.confirmMarkAsChild()
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(harness.service.setChildStatusCalls.first?.expectedAgeOutYearMonth == 203103)
    }

    @Test func markAsChildIsRefusedForNonManageableTargets() {
        let harness = try? makeHarness(viewerId: "captain", viewerRole: .captain)
        harness?.viewModel.beginMarkAsChild(target("creator"))
        #expect(harness?.viewModel.childConsentTarget == nil)
    }

    @Test func cancellingClearsAnyCapturedConsent() throws {
        let harness = try makeHarness(viewerId: "captain", viewerRole: .captain)
        let vm = harness.viewModel
        vm.beginMarkAsChild(target("scout"))
        vm.setChildConsentAcknowledged(true)
        vm.setChildGuardianAffirmed(true)
        vm.cancelMarkAsChild()
        #expect(vm.childConsentTarget == nil)
        #expect(vm.childConsentDraft == ChildConsentDraft())

        // Re-opening starts clean — a previous session's consent can never be reused.
        vm.beginMarkAsChild(target("scout"))
        #expect(!vm.canConfirmMarkAsChild)
    }

    // MARK: - Correction (FR-5)

    @Test func correctionOffersExactlyTheTwoEnumeratedReasons() {
        #expect(ChildStatusCorrectionReason.allCases.count == 2)
        #expect(ChildStatusCorrectionReason.allCases.contains(.flagSetInError))
        #expect(ChildStatusCorrectionReason.allCases.contains(.childTurned13))
    }

    @Test func applyingACorrectionSendsTheReasonAndNoConsent() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        let vm = harness.viewModel

        vm.beginCorrectChildStatus(target("scout"))
        #expect(vm.childCorrectionTarget != nil)

        vm.applyCorrection(reason: .childTurned13)
        try await Task.sleep(nanoseconds: 50_000_000)

        let call = try #require(harness.service.setChildStatusCalls.first)
        #expect(call.isChild == false)
        #expect(call.correctionReason == .childTurned13)
        #expect(call.consentAcknowledged == false)
        #expect(call.guardianAffirmed == false)
        #expect(vm.childCorrectionTarget == nil)
        #expect(harness.analytics.loggedEvents.contains { event in
            if case .familyChildStatusCorrected(let reason) = event { return reason == "child_turned_13" }
            return false
        })
    }

    @Test func cancellingTheCorrectionDialogSendsNothing() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        harness.viewModel.beginCorrectChildStatus(target("scout"))
        harness.viewModel.cancelCorrectChildStatus()
        harness.viewModel.applyCorrection(reason: .flagSetInError)
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.setChildStatusCalls.isEmpty)
    }

    // MARK: - Remove a child: FR-63(a) choice → FR-30 final confirm

    /// FR-63(a), owner finding 2026-08-29: the manage control was delete-only while
    /// §312.6(a)(2) requires offering stop-collection-without-deletion on every
    /// revocation surface a parent actually uses. Its entry now routes through
    /// `confirmRemoveMember` — the SAME three-way choice swipe-Remove presents —
    /// with captain authority included (server-mirrored removal policy).
    @Test func manageControlEntryArmsTheSameRemovalChoiceAsSwipe() throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        let vm = harness.viewModel

        #expect(vm.canRemove(memberId: "scout"))
        vm.confirmRemoveMember(memberId: "scout")
        #expect(vm.memberIdPendingRemoval == "scout")
        #expect(vm.pendingRemovalIsChild)
        // The choice alone arms no deletion — keep-their-data stays a plain removal.
        #expect(vm.childDeletionFinalTarget == nil)
    }

    @Test func deletionRequiresTheChoiceAndTheFinalConfirmation() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        let vm = harness.viewModel

        vm.confirmRemoveMember(memberId: "scout")
        #expect(vm.pendingRemovalIsChild)
        #expect(vm.childDeletionFinalTarget == nil)

        // Confirming while only the choice dialog is up must not delete anything.
        vm.confirmChildDataDeletion()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.deletionCalls.isEmpty)

        vm.chooseDeletionForPendingRemoval()
        #expect(vm.memberIdPendingRemoval == nil)
        #expect(vm.childDeletionFinalTarget != nil)

        vm.confirmChildDataDeletion()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.service.deletionCalls == [
            MockFamilyChildStatusService.DeletionCall(familyId: "fam-1", childUserId: "scout")
        ])
        #expect(vm.childDeletionFinalTarget == nil)
    }

    /// Owner regression class (2026-08-12 step-8 retest, re-pinned for the FR-63(a)
    /// shape): SwiftUI dismisses an alert AFTER running the tapped button's action — so
    /// right after the choice's delete button arms the final target, the choice alert's
    /// `isPresented` binding fires `set(false)`, which routes to `cancelRemoveMember()`.
    /// That dismissal must clear only its own pending-removal state, never the
    /// just-armed final confirmation, or the second alert silently never presents.
    /// This walks the exact UI callback sequence.
    @Test func choiceDismissalAfterPickingDeleteDoesNotKillTheFinalConfirmation() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        let vm = harness.viewModel

        vm.confirmRemoveMember(memberId: "scout")
        // User taps "Remove & delete their data": action runs first…
        vm.chooseDeletionForPendingRemoval()
        // …then SwiftUI dismisses the choice alert via the isPresented binding.
        vm.cancelRemoveMember()

        // The final confirmation must still be armed (the second alert presents).
        #expect(vm.childDeletionFinalTarget != nil)

        vm.confirmChildDataDeletion()
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(harness.service.deletionCalls == [
            MockFamilyChildStatusService.DeletionCall(familyId: "fam-1", childUserId: "scout")
        ])
    }

    @Test func deletionCanBeCancelledAtEitherStep() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        let vm = harness.viewModel

        vm.confirmRemoveMember(memberId: "scout")
        vm.cancelRemoveMember()
        #expect(vm.memberIdPendingRemoval == nil)
        #expect(vm.childDeletionFinalTarget == nil)

        // "Keep them in the family" on the final confirm: the child stays — nothing
        // was requested yet.
        vm.confirmRemoveMember(memberId: "scout")
        vm.chooseDeletionForPendingRemoval()
        vm.cancelChildDataDeletion()
        #expect(vm.childDeletionFinalTarget == nil)

        vm.confirmChildDataDeletion()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(harness.service.deletionCalls.isEmpty)
    }

    @Test func deletionIsOnlyArmedForFlaggedChildren() {
        // FR-30 targets `isChildAccount == true` members; the server rejects anyone
        // else. An adult's removal dialog is plain Remove — a stray delete-choice call
        // arms nothing and just closes the dialog.
        let harness = try? makeHarness(viewerId: "captain", viewerRole: .captain)
        harness?.viewModel.confirmRemoveMember(memberId: "scout")
        #expect(harness?.viewModel.pendingRemovalIsChild == false)
        harness?.viewModel.chooseDeletionForPendingRemoval()
        #expect(harness?.viewModel.childDeletionFinalTarget == nil)
        #expect(harness?.viewModel.memberIdPendingRemoval == nil)
    }

    @Test func deletionFailureSurfacesAnErrorAndKeepsTheMember() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        harness.service.deletionError = NSError(
            domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "nope"]
        )
        harness.viewModel.confirmRemoveMember(memberId: "scout")
        harness.viewModel.chooseDeletionForPendingRemoval()
        harness.viewModel.confirmChildDataDeletion()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(harness.viewModel.showErrorAlert)
        #expect(harness.viewModel.errorMessage == "nope")
    }

    /// F-8 device pass wave 2 (2026-08-16) regression: wave 1 wired a single
    /// `isDeletingChildData` Bool into every row's controls, so deleting ONE child's
    /// data showed the "Deleting..." spinner on a DIFFERENT child's row too. The
    /// scoping must be per-member: only the targeted row spins. Every row's
    /// destructive controls still disable while any deletion is in flight — this pins
    /// that OTHER rows disable (`isChildDataDeletionInFlight`) without spinning
    /// (`isDeletingChildData(memberId:)`).
    @Test func deletionSpinnerIsScopedToTheMemberBeingDeletedNotEveryRow() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            extraMembers: [("scout", .scout), ("scout2", .scout)],
            childMemberIds: ["scout", "scout2"]
        )
        let vm = harness.viewModel

        vm.confirmRemoveMember(memberId: "scout")
        vm.chooseDeletionForPendingRemoval()
        vm.confirmChildDataDeletion()

        // Synchronous, pre-Task state: `deletingChildDataMemberId` is set before the
        // callable's Task is even created, so this is deterministic without waiting.
        #expect(vm.isDeletingChildData(memberId: "scout"))
        #expect(!vm.isDeletingChildData(memberId: "scout2"))
        // ...but the sibling row's controls still disable (not spin) meanwhile.
        #expect(vm.isChildDataDeletionInFlight)

        try await Task.sleep(nanoseconds: 50_000_000)

        // Both flags clear once the callable resolves — no row is stuck busy forever.
        #expect(!vm.isDeletingChildData(memberId: "scout"))
        #expect(!vm.isChildDataDeletionInFlight)
        #expect(harness.service.deletionCalls == [
            MockFamilyChildStatusService.DeletionCall(familyId: "fam-1", childUserId: "scout")
        ])
    }

    /// The scoping fix must not reopen the door to two concurrent deletions: a second
    /// child's deletion, confirmed while the first is still in flight, is refused —
    /// single-flight, just correctly attributed to the row actually running.
    @Test func aSecondDeletionIsRefusedWhileAnotherIsInFlight() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            extraMembers: [("scout", .scout), ("scout2", .scout)],
            childMemberIds: ["scout", "scout2"]
        )
        let vm = harness.viewModel

        vm.confirmRemoveMember(memberId: "scout")
        vm.chooseDeletionForPendingRemoval()
        vm.confirmChildDataDeletion()
        #expect(vm.isDeletingChildData(memberId: "scout"))

        vm.confirmRemoveMember(memberId: "scout2")
        vm.chooseDeletionForPendingRemoval()
        vm.confirmChildDataDeletion()

        // Refused: the in-flight member id is unchanged, and scout2 never shows busy.
        #expect(vm.isDeletingChildData(memberId: "scout"))
        #expect(!vm.isDeletingChildData(memberId: "scout2"))

        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(harness.service.deletionCalls == [
            MockFamilyChildStatusService.DeletionCall(familyId: "fam-1", childUserId: "scout")
        ])
    }

    // MARK: - Child privacy (FR-29)

    @Test func childPrivacyOpensOnlyForManageableMembersAndLoadsHistory() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        harness.service.consentStatusResult = ParentalConsentStatus(records: [
            ParentalConsentRecord(
                id: "1",
                eventType: .granted,
                rawEventType: ParentalConsentEventType.granted.rawValue,
                createdAt: Date(timeIntervalSince1970: 100),
                correctionReason: nil,
                guardianAffirmed: true,
                expectedAgeOutYearMonth: nil
            )
        ])

        harness.viewModel.openChildPrivacy(target("creator"))
        #expect(harness.viewModel.childPrivacyTarget == nil)

        harness.viewModel.openChildPrivacy(target("scout"))
        #expect(harness.viewModel.childPrivacyTarget?.memberUserId == "scout")

        let status = try await harness.viewModel.loadConsentHistory(childUserId: "scout")
        #expect(status.records.count == 1)
        #expect(harness.service.consentStatusCalls.first?.familyId == "fam-1")
    }

    // MARK: - Guarded children (FR-61 ex-member entry; FR-62 rights survive removal)

    @Test func pastGuardedChildrenFiltersToThisFamilysExRosterChildren() async throws {
        let harness = try makeHarness(
            viewerId: "captain",
            viewerRole: .captain,
            childMemberIds: ["scout"]
        )
        let vm = harness.viewModel
        harness.service.guardedChildrenResult = [
            // Current member — the roster's own controls cover them.
            GuardedChildSummary(
                childUserId: "scout", familyId: "fam-1", childUserName: "Live",
                accountExists: true, grantedAt: nil, endedAt: nil, endedReason: nil
            ),
            // Ex-member of THIS family — the row the section exists for.
            GuardedChildSummary(
                childUserId: "gone-kid", familyId: "fam-1", childUserName: "Gone",
                accountExists: true, grantedAt: nil,
                endedAt: Date(timeIntervalSince1970: 1), endedReason: "parent_removed_child"
            ),
            // Another family's record — not this screen's scope.
            GuardedChildSummary(
                childUserId: "other-fam-kid", familyId: "fam-2", childUserName: "Else",
                accountExists: true, grantedAt: nil, endedAt: nil, endedReason: nil
            ),
            // Deleted account — nothing left to review or delete.
            GuardedChildSummary(
                childUserId: "deleted-kid", familyId: "fam-1", childUserName: nil,
                accountExists: false, grantedAt: nil, endedAt: nil, endedReason: nil
            ),
        ]

        vm.refreshGuardedChildren()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(vm.pastGuardedChildren.map(\.childUserId) == ["gone-kid"])
    }

    @Test func guardedChildRowOpensPrivacyAndArmsTheOutcomeNamedFinalConfirm() async throws {
        let harness = try makeHarness(viewerId: "captain", viewerRole: .captain)
        let vm = harness.viewModel
        let row = GuardedChildSummary(
            childUserId: "gone-kid", familyId: "fam-1", childUserName: "Gone",
            accountExists: true, grantedAt: nil, endedAt: nil,
            endedReason: "parent_removed_child"
        )

        vm.openGuardedChildPrivacy(row)
        #expect(vm.childPrivacyTarget?.memberUserId == "gone-kid")
        vm.childPrivacyTarget = nil

        // FR-63's "delete their data later", delivered: the ex-member delete goes
        // straight to the FINAL outcome-named confirm, and the existing confirm
        // machinery runs the callable (the server authorizes the recorded guardian).
        vm.beginDeleteDataForGuardedChild(row)
        #expect(vm.childDeletionFinalTarget?.memberUserId == "gone-kid")

        vm.confirmChildDataDeletion()
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(harness.service.deletionCalls == [
            MockFamilyChildStatusService.DeletionCall(familyId: "fam-1", childUserId: "gone-kid")
        ])
    }
}

// MARK: - Child privacy view model (FR-29 graceful degradation)

@MainActor
struct FamilyChildPrivacyViewModelTests {

    private func sampleInventory() -> ChildDataInventory {
        var inventory = ChildDataInventory(
            accountExists: true,
            viaGuardianship: false,
            generatedAt: Date(timeIntervalSince1970: 1_000)
        )
        inventory.profile = .init(userName: "KidRacer", avatarId: "fox", ageOutYearMonth: 203107)
        var gameplay = ChildDataInventory.Gameplay()
        gameplay.sessionCount = 1
        gameplay.trips = [
            ChildInventoryTripSummary(
                tripName: "Summer trip",
                status: "ended",
                createdAt: nil,
                endedAt: nil,
                authoredEventCountsByKind: ["region_found": 3],
                attributedEventCount: 3,
                anyLocationPayload: false
            )
        ]
        inventory.gameplay = gameplay
        return inventory
    }

    @Test func loadsAndSortsHistoryNewestFirst() async {
        let older = ParentalConsentRecord(
            id: "1", eventType: .declared, rawEventType: "AUDIT_CHILD_REGISTRATION_DECLARED",
            createdAt: Date(timeIntervalSince1970: 100), correctionReason: nil,
            guardianAffirmed: nil, expectedAgeOutYearMonth: nil
        )
        let newer = ParentalConsentRecord(
            id: "2", eventType: .granted, rawEventType: "AUDIT_PARENTAL_CONSENT_GRANTED",
            createdAt: Date(timeIntervalSince1970: 900), correctionReason: nil,
            guardianAffirmed: true, expectedAgeOutYearMonth: nil
        )
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: [older, newer]) },
            loadInventory: { _ in nil }
        )

        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        #expect(viewModel.historyState == .loaded(ParentalConsentStatus(records: [older, newer])))
        #expect(viewModel.recordsNewestFirst.map(\.id) == ["2", "1"])
    }

    @Test func aCallableFailureDegradesInsteadOfBlockingReview() async {
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in throw NSError(domain: "test", code: 7) },
            loadInventory: { _ in throw NSError(domain: "test", code: 7) }
        )
        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        #expect(viewModel.historyState == .unavailable)
        #expect(viewModel.inventoryState == .unavailable)
        #expect(viewModel.recordsNewestFirst.isEmpty)
        #expect(viewModel.exportText(childDisplayName: "Sam") == nil)
    }

    @Test func loadRunsOnlyOnce() async {
        var calls = 0
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in
                calls += 1
                return ParentalConsentStatus(records: [])
            },
            loadInventory: { _ in nil }
        )
        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        #expect(calls == 1)
    }

    // FR-61: one failing half never blocks the other — the review right degrades
    // per-section, and the export exists exactly when the inventory loaded.
    @Test func inventoryLoadsIndependentlyOfHistoryAndFeedsTheExport() async throws {
        let inventory = sampleInventory()
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in throw NSError(domain: "test", code: 7) },
            loadInventory: { _ in inventory }
        )

        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        #expect(viewModel.historyState == .unavailable)
        #expect(viewModel.inventoryState == .loaded(inventory))

        let export = viewModel.exportText(childDisplayName: "Sam")
        let text = try #require(export)
        #expect(text.contains("Sam"))
        #expect(text.contains("KidRacer"))
        #expect(text.contains("Summer trip"))
        // SRS L110: no saved home state, no line for it.
        #expect(!text.contains("family.child.inventory.home_region".localized))
    }

    /// SRS L110: the export names the child's saved home state, as the screen does.
    @Test(arguments: ["ca-nl", "other"])
    func theExportNamesTheHomeState(homeRegionId: String) async throws {
        var inventory = sampleInventory()
        inventory.profile?.homeRegionId = homeRegionId
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: []) },
            loadInventory: { _ in inventory }
        )
        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        let text = try #require(viewModel.exportText(childDisplayName: "Sam"))
        let shownName = HomeRegion.displayName(forId: homeRegionId)
        #expect(shownName != homeRegionId)
        #expect(text.contains("\("family.child.inventory.home_region".localized): \(shownName)"))
        let lines = text.components(separatedBy: "\n")
        let ageLine = try #require(lines.firstIndex {
            $0.hasPrefix(String(format: "family.child.inventory.age_out".localized, 13))
        })
        #expect(lines[ageLine + 1].hasPrefix("family.child.inventory.home_region".localized))
    }

    /// SRS L110: the review takes the child's age line from the place the inventory carries;
    /// before it loads, or with no place, the texts name both numbers.
    @Test func theReviewShowsTheChildsAgeLineFromTheInventory() async throws {
        var inventory = sampleInventory()
        inventory.profile?.homeRegionId = "ca-qc"
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: []) },
            loadInventory: { _ in inventory }
        )
        #expect(viewModel.childAgeLine == nil)
        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        #expect(viewModel.childAgeLine == 14)
        let text = try #require(viewModel.exportText(childDisplayName: "Sam"))
        #expect(text.contains("\(String(format: "family.child.inventory.age_out".localized, 14)): 203107"))

        let noPlace = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: []) },
            loadInventory: { [inventory = sampleInventory()] _ in inventory }
        )
        await noPlace.load(childUserId: "child-1", displayName: "Sam")
        #expect(noPlace.childAgeLine == nil)
        let notKnown = try #require(noPlace.exportText(childDisplayName: "Sam"))
        #expect(notKnown.contains("\("family.child.inventory.age_out.not_known".localized): 203107"))
    }

    // A parseable-but-nil server answer (unexpected shape) degrades the same way a
    // thrown error does.
    @Test func aNilInventoryParseDegradesToUnavailable() async {
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: []) },
            loadInventory: { _ in nil }
        )
        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        #expect(viewModel.inventoryState == .unavailable)
        #expect(viewModel.exportFileURL == nil)
    }

    // Owner finding 2026-08-29: the share sheet needs a default file name — the export
    // is written as a named temp file once the inventory loads.
    @Test func exportFileIsWrittenWithTheChildNamedFileName() async throws {
        let inventory = sampleInventory()
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: []) },
            loadInventory: { _ in inventory }
        )
        await viewModel.load(childUserId: "child-1", displayName: "Sam")

        let url = try #require(viewModel.exportFileURL)
        #expect(url.lastPathComponent.contains("Sam"))
        #expect(url.pathExtension == "txt")
        let contents = try String(contentsOf: url, encoding: .utf8)
        #expect(contents.contains("KidRacer"))
    }

    // Owner finding 2026-08-29: a process-level callable wedge shows as "unavailable"
    // — retry must reset both halves and actually reload.
    @Test func retryResetsAndReloadsAfterAFailedFirstAttempt() async {
        var attempts = 0
        let inventory = sampleInventory()
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: []) },
            loadInventory: { _ in
                attempts += 1
                if attempts == 1 { throw NSError(domain: "test", code: 7) }
                return inventory
            }
        )

        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        #expect(viewModel.inventoryState == .unavailable)

        await viewModel.retry(childUserId: "child-1", displayName: "Sam")
        #expect(viewModel.inventoryState == .loaded(inventory))
        #expect(viewModel.exportFileURL != nil)
    }

    // MARK: F-21 (FR-103): "What a parent agreed to"

    private static let launchScopes: [String: ConsentScopeGrantState] = [
        "core": .granted,
        "analytics_internal": .unavailable,
        "ads_child_directed": .unavailable,
        "location_family_shared": .unavailable,
        "cross_family_visibility": .unavailable,
    ]

    private func loadedViewModel(
        _ status: ParentalConsentStatus,
        inventory: ChildDataInventory? = nil
    ) async -> FamilyChildPrivacyViewModel {
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in status },
            loadInventory: { _ in inventory }
        )
        await viewModel.load(childUserId: "child-1", displayName: "Sam")
        return viewModel
    }

    @Test func theScopeSectionIsHiddenUntilTheStatusCallSettles() {
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in ParentalConsentStatus(records: []) },
            loadInventory: { _ in nil }
        )
        #expect(viewModel.scopeSection == nil)
    }

    @Test func theScopeSectionAndExportWaitWhileTheStatusCallIsInFlight() async throws {
        let inventory = sampleInventory()
        var releaseStatus: CheckedContinuation<Void, Never>?
        let status = ParentalConsentStatus(
            records: [], scopeStatus: .live, currentScopes: Self.launchScopes
        )
        let viewModel = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in
                await withCheckedContinuation { continuation in releaseStatus = continuation }
                return status
            },
            loadInventory: { _ in inventory }
        )

        let load = Task { @MainActor in
            await viewModel.load(childUserId: "child-1", displayName: "Sam")
        }
        for _ in 0..<100 where releaseStatus == nil || viewModel.inventoryState != .loaded(inventory) {
            await Task.yield()
        }
        #expect(viewModel.historyState == .loading)
        #expect(viewModel.inventoryState == .loaded(inventory))
        #expect(viewModel.scopeSection == nil)
        #expect(viewModel.exportText(childDisplayName: "Sam") == nil)

        try #require(releaseStatus).resume()
        await load.value
        #expect(viewModel.scopeSection?.status == .live)
        #expect(viewModel.exportText(childDisplayName: "Sam") != nil)
    }

    @Test func liveKeepsTheWholeStatusAndShowsReadOnlyCards() async throws {
        let status = ParentalConsentStatus(
            records: [], scopeStatus: .live, currentScopes: Self.launchScopes
        )
        let viewModel = await loadedViewModel(status)
        #expect(viewModel.historyState == .loaded(status))

        let section = try #require(viewModel.scopeSection)
        #expect(section.status == .live)
        #expect(section.cards.map(\.scope) == ConsentScopeId.allCases)
        #expect(section.cards.first?.state == .agreed)
        #expect(section.cards.dropFirst().allSatisfy { $0.state == .unavailable })
        // Nothing is switchable: no card is in the approval "required" state, and the
        // frozen cards' switch is the disabled, off one.
        #expect(section.cards.allSatisfy { $0.state != .required })
        #expect(section.lineKey == "family.consent_scope.manage_footer")
    }

    @Test(arguments: [
        (ConsentScopeStatus.pending, "family.consent_scope.manage_pending"),
        (ConsentScopeStatus.ended, "family.consent_scope.manage_ended"),
        (ConsentScopeStatus.noRecord, "family.consent_scope.manage_none"),
    ])
    func nonLiveStatusesShowNoCardsAndTheirLine(status: ConsentScopeStatus, key: String) async throws {
        let viewModel = await loadedViewModel(
            ParentalConsentStatus(records: [], scopeStatus: status)
        )
        let section = try #require(viewModel.scopeSection)
        #expect(section.status == status)
        #expect(section.cards.isEmpty)
        #expect(section.lineKey == key)
    }

    @Test func aFailedOrUnknownStatusShowsTheUnavailableLine() async throws {
        let failed = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in throw NSError(domain: "test", code: 7) },
            loadInventory: { _ in nil }
        )
        await failed.load(childUserId: "child-1", displayName: "Sam")
        let failedSection = try #require(failed.scopeSection)
        #expect(failedSection.cards.isEmpty)
        #expect(failedSection.lineKey == "family.consent_scope.manage_unavailable")

        // A response this build did not understand parses to a nil status.
        let unknown = await loadedViewModel(ParentalConsentStatus(records: []))
        let unknownSection = try #require(unknown.scopeSection)
        #expect(unknownSection.status == nil)
        #expect(unknownSection.cards.isEmpty)
        #expect(unknownSection.lineKey == "family.consent_scope.manage_unavailable")
    }

    @Test func theExportListsTheAgreedScopesWhenLive() async throws {
        let viewModel = await loadedViewModel(
            ParentalConsentStatus(records: [], scopeStatus: .live, currentScopes: Self.launchScopes),
            inventory: sampleInventory()
        )
        let text = try #require(viewModel.exportText(childDisplayName: "Sam"))
        #expect(text.contains("family.consent_scope.manage_title".localized))
        #expect(text.contains(
            "\("family.consent_scope.core.name".localized): \("family.consent_scope.state.agreed".localized)"
        ))
        for scope in ConsentScopeId.allCases where scope != .core {
            #expect(text.contains(
                "\(scope.nameKey.localized): \("family.consent_scope.state.unavailable".localized)"
            ))
        }
        #expect(!text.contains("family.consent_scope.manage_footer".localized))
    }

    @Test func theExportCarriesTheStatusLineWhenNotLive() async throws {
        let viewModel = await loadedViewModel(
            ParentalConsentStatus(records: [], scopeStatus: .pending),
            inventory: sampleInventory()
        )
        let text = try #require(viewModel.exportText(childDisplayName: "Sam"))
        #expect(text.contains("family.consent_scope.manage_title".localized))
        #expect(text.contains("family.consent_scope.manage_pending".localized))
        #expect(!text.contains("family.consent_scope.core.name".localized))

        let failed = FamilyChildPrivacyViewModel(
            loadConsentHistory: { _ in throw NSError(domain: "test", code: 7) },
            loadInventory: { _ in self.sampleInventory() }
        )
        await failed.load(childUserId: "child-1", displayName: "Sam")
        let failedText = try #require(failed.exportText(childDisplayName: "Sam"))
        #expect(failedText.contains("family.consent_scope.manage_unavailable".localized))
    }
}

// MARK: - FR-61 inventory parsing (server payload → model)

@MainActor
struct ChildDataInventoryParsingTests {

    private func serverPayload() -> [String: Any] {
        [
            "accountExists": true,
            "viaGuardianship": true,
            "generatedAtMillis": 1_787_000_000_000,
            "sections": [
                "user_profile": [
                    "present": true,
                    "userName": "KidRacer",
                    "avatarId": "fox",
                    "equippedBadgeId": "compass",
                    "equippedRingId": "teal",
                    "equippedAvatarVariantId": "steel",
                    "equippedLicenseCosmeticId": "carbon",
                    "ageOutYearMonth": 203107,
                    "homeRegion": "ca-nl",
                ],
                "private_subcollection": [
                    "present": true,
                    "pushTokenPresent": true,
                    "contact": ["hasEmail": true, "hasPhoneNumber": false],
                    "guardianship": ["grantedAtMillis": 1_000, "endedAtMillis": 2_000, "endedReason": "parent_removed_child"],
                ],
                "search_indexes": [
                    "present": false,
                    "usernameIndexed": false,
                    "emailIndexed": false,
                ],
                "friend_edges": ["present": false, "edgeCount": 0],
                "family_membership": ["present": false],
                "progression": ["present": true, "totalXp": 320, "level": 4, "xpGrantCount": 2],
                "achievements": ["present": true, "unlockedCount": 5],
                "public_lifetime_stats": ["present": true, "totals": ["platesFound": 12]],
                "invite_rate_limits": ["present": true, "counterCount": 1],
                "gameplay_residue": [
                    "present": true,
                    "sessionCount": 3,
                    "summarizedSessionCount": 1,
                    "truncated": true,
                    "authoredEventTotal": 9,
                    "attributedEventTotal": 11,
                    "anyLocationPayloadExists": true,
                    "tripInvitesSent": 0,
                    "tripInvitesReceived": 2,
                    "shareCodesCreated": 1,
                    "pendingNotifyBufferCount": 0,
                    "trips": [
                        [
                            "tripName": "Summer trip",
                            "status": "ended",
                            "createdAtMillis": 5_000,
                            "authoredEventCountsByKind": ["region_found": 9],
                            "attributedEventCount": 11,
                            "anyLocationPayload": true,
                        ],
                    ],
                ],
                "revenuecat_vendor": ["present": false, "configured": true],
                "analytics_vendor": ["present": false],
            ],
        ]
    }

    @Test func theExportNamesEveryPickAndLeavesOutWhatIsNotPicked() throws {
        var inventory = try #require(ChildDataInventory.parse(serverPayload()))
        let rows = try #require(inventory.profile?.pickRows)
        let full = ChildDataInventoryExportBuilder.text(
            childDisplayName: "Sam", inventory: inventory, scopeSection: nil, consentRecords: []
        )
        for row in rows {
            #expect(full.contains(row.labelKey.localized), "\(row.labelKey)")
            #expect(full.contains(row.value), "\(row.value)")
        }
        // A pick this build does not know is reported by its stored id.
        inventory.profile = .init(userName: "KidRacer", equippedRingId: "ring_from_later")
        #expect(inventory.profile?.pickRows.map(\.value) == ["ring_from_later"])
    }

    @Test func parsesTheFullServerShape() throws {
        let inventory = ChildDataInventory.parse(serverPayload())
        let parsed = try #require(inventory)

        #expect(parsed.accountExists)
        #expect(parsed.viaGuardianship)
        #expect(parsed.profile?.userName == "KidRacer")
        #expect(parsed.profile?.equippedBadgeId == "compass")
        #expect(parsed.profile?.badgeName == "user_badge.compass.name".localized)
        #expect(parsed.profile?.pickRows.map(\.value) == [
            "user_badge.compass.name".localized,
            "avatar_ring.teal.name".localized,
            "avatar_variant.steel.name".localized,
            LicenseCosmetic.first("carbon").localizedName,
        ])
        #expect(parsed.profile?.ageOutYearMonth == 203107)
        #expect(parsed.profile?.homeRegionId == "ca-nl")
        #expect(parsed.privateData?.hasEmail == true)
        #expect(parsed.privateData?.hasPhoneNumber == false)
        #expect(parsed.privateData?.pushTokenPresent == true)
        #expect(parsed.privateData?.guardianshipEndedReason == "parent_removed_child")
        #expect(parsed.searchIndexes?.anyIndexed == false)
        #expect(parsed.totalXp == 320)
        #expect(parsed.xpGrantCount == 2)
        #expect(parsed.achievementCount == 5)
        #expect(parsed.statsTotals == ["platesFound": 12])
        #expect(parsed.rateLimitCounterCount == 1)
        #expect(parsed.revenueCatConfigured)

        let gameplay = try #require(parsed.gameplay)
        #expect(gameplay.sessionCount == 3)
        #expect(gameplay.truncated)
        #expect(gameplay.anyLocationPayloadExists)
        #expect(gameplay.trips.count == 1)
        #expect(gameplay.trips.first?.tripName == "Summer trip")
        #expect(gameplay.trips.first?.authoredEventCountsByKind == ["region_found": 9])
    }

    /// SRS L110: no saved home state, or a value that is not text, parses to "none".
    @Test func aMissingOrMalformedHomeStateParsesToNone() throws {
        let values: [Any?] = [nil, NSNull(), 7, ["us-tx"]]
        for value in values {
            var payload = serverPayload()
            var sections = try #require(payload["sections"] as? [String: Any])
            var profile = try #require(sections["user_profile"] as? [String: Any])
            profile["homeRegion"] = value
            sections["user_profile"] = profile
            payload["sections"] = sections
            let parsed = try #require(ChildDataInventory.parse(payload))
            #expect(parsed.profile?.userName == "KidRacer")
            #expect(parsed.profile?.homeRegionId == nil)
        }
    }

    @Test func aMissingTopLevelShapeParsesToNil() {
        #expect(ChildDataInventory.parse(nil) == nil)
        #expect(ChildDataInventory.parse(["records": []]) == nil)
        #expect(ChildDataInventory.parse("garbage") == nil)
    }

    @Test func malformedSectionsDegradeToDefaultsNotFailure() throws {
        let inventory = ChildDataInventory.parse([
            "accountExists": true,
            "sections": [
                "user_profile": "garbage",
                "gameplay_residue": ["present": true, "trips": "garbage"],
            ],
        ])
        let parsed = try #require(inventory)
        #expect(parsed.profile == nil)
        #expect(parsed.gameplay?.trips.isEmpty == true)
    }

    @Test func guardedChildListParsesAndSkipsMalformedRows() {
        let rows = GuardedChildSummary.parseList([
            "children": [
                [
                    "childUserId": "kid-1",
                    "familyId": "fam-1",
                    "childUserName": "KidRacer",
                    "accountExists": true,
                    "grantedAtMillis": 1_000,
                    "endedAtMillis": 2_000,
                    "endedReason": "parent_removed_child",
                ],
                ["familyId": "fam-1"],
            ],
        ])
        #expect(rows.count == 1)
        #expect(rows.first?.childUserId == "kid-1")
        #expect(rows.first?.endedReason == "parent_removed_child")
        #expect(GuardedChildSummary.parseList(nil).isEmpty)
    }
}
