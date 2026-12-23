//
//  FamilyPendingApprovalsViewModel.swift
//  LicensePlateApp
//

import Foundation
import SwiftData
import Combine
import UIKit

@MainActor
final class FamilyPendingApprovalsViewModel: ObservableObject {
    let familyId: String

    @Published var pendingRequests: [PendingJoinRequest] = []
    @Published var errorMessage: String?
    @Published var showError = false
    /// Busy state PER ROW.
    ///
    /// Device pass 2026-08-17: this was one `busyRequestId` for the whole surface, so while a
    /// call was in flight on row A, row B's Approve and Decline silently no-op'd — the guard
    /// returned `false` before touching anything, while the buttons stayed enabled and gave no
    /// feedback whatsoever ("declining the second row was blocked while the first was in
    /// flight"). Pending rows resolve independently server-side; nothing ever justified
    /// serialising them, and serialising them turned one stalled call into a dead screen.
    @Published private(set) var busyKindByRequestId: [String: InviteBusyKind] = [:]
    @Published private(set) var processedRequestIds: Set<String> = []

    /// COPPA FR-1/FR-25 approval-time child declaration, one draft per pending request.
    @Published private(set) var childTargetStates: [String: ChildApprovalTargetState] = [:]
    @Published private(set) var childDrafts: [String: ChildApprovalDraft] = [:]

    var isProcessing: Bool { !busyKindByRequestId.isEmpty }

    /// Firebase-touching seams, isolated so the declaration state machine is testable
    /// without the network (same idiom as `ChildSessionPostureCoordinator.Dependencies`).
    struct Dependencies {
        /// Fresh read of a pending target's `isChildAccount`; `nil` = unreadable.
        var resolveIsChildAccount: (String) async -> Bool?
        var respondToPendingRequest: (
            _ familyId: String,
            _ requestId: String,
            _ approve: Bool,
            _ declaration: ChildApprovalDraft?
        ) async throws -> Void
        var fetchPendingRequests: (String) async throws -> [PendingJoinRequest]
        /// SRS L125 v2: the pending row's `requesterIsTeen` `(familyId, requestId)`.
        var isRequesterTeen: (String, String) -> Bool = { _, _ in false }
        var currentYearMonth: () -> Int = { TeenDeclarationPolicy.currentYearMonth() }

        @MainActor
        static func live(
            familyRepository: FamilyRepository,
            userRepository: UserRepository
        ) -> Dependencies {
            Dependencies(
                resolveIsChildAccount: { await userRepository.fetchIsChildAccount(userId: $0) },
                respondToPendingRequest: { familyId, requestId, approve, declaration in
                    try await familyRepository.respondToPendingRequest(
                        familyId: familyId,
                        requestId: requestId,
                        approve: approve,
                        childDeclaration: declaration
                    )
                },
                fetchPendingRequests: { try await familyRepository.fetchPendingRequests(familyId: $0) },
                isRequesterTeen: { familyRepository.isPendingRequesterTeen(familyId: $0, requestId: $1) }
            )
        }
    }

    private var authService: FirebaseAuthService?
    private var pendingObservation: AnyCancellable?
    private let familyRepository: FamilyRepository
    private let userRepository: UserRepository
    private let analytics: AnalyticsLogging
    private let deps: Dependencies

    init(
        familyId: String,
        familyRepository: FamilyRepository = .shared,
        userRepository: UserRepository = .shared,
        analytics: AnalyticsLogging = AnalyticsService.shared,
        dependencies: Dependencies? = nil
    ) {
        self.familyId = familyId
        self.familyRepository = familyRepository
        self.userRepository = userRepository
        self.analytics = analytics
        self.deps = dependencies ?? .live(
            familyRepository: familyRepository,
            userRepository: userRepository
        )
    }

    func isBusy(requestId: String, kind: InviteBusyKind) -> Bool {
        busyKindByRequestId[requestId] == kind
    }

    func isRowDisabled(requestId: String) -> Bool {
        if processedRequestIds.contains(requestId) { return true }
        if busyKindByRequestId[requestId] != nil { return true }
        guard let request = pendingRequests.first(where: { $0.requestId == requestId }) else {
            return false
        }
        return isExpired(request)
    }

    func configure(authService: FirebaseAuthService, modelContext: ModelContext) {
        self.authService = authService
        familyRepository.setModelContext(modelContext)
        userRepository.setModelContext(modelContext)
    }

    func onAppear() {
        loadPendingRequests()
        startObservingPendingRequests()
    }

    func onDisappear() {
        pendingObservation?.cancel()
        pendingObservation = nil
    }

    /// Reconciles the list against the server.
    ///
    /// Both halves run under `FamilyCallable.bounded` because both are chains of Firestore
    /// reads, and a Firestore read has NO client-side deadline — offline it serves cache, but
    /// against a wedged stream it simply never returns. `.refreshable` and `.task` await this
    /// directly, so an unbounded hang here is a pull-to-refresh spinner that never stops.
    /// Timing out falls back to the local store, which is the same path an error already took.
    func refreshPendingRequests() async {
        do {
            let linked = try await FamilyCallable.bounded(name: "fetchPendingRequests") {
                [deps, familyId] in try await deps.fetchPendingRequests(familyId)
            }
            pendingRequests = linked.filter { $0.statusEnum.isLiveOnApprovalSurface }
        } catch {
            loadPendingRequests()
        }
        await resolveChildTargetStates()
    }

    /// FR-86 render projection for the approve screen (device pass 2026-08-17). The stamp is
    /// parsed at decode and published by the repository beside the rows — it cannot live on
    /// `PendingJoinRequest` itself (frozen V1 schema), and as a `@Transient` it never
    /// survived the `getPendingRequests` fetch the rows actually come from. `nil` keeps the
    /// existing generic-placeholder fallback.
    func identityStamp(for request: PendingJoinRequest) -> PendingIdentityStamp? {
        familyRepository.pendingIdentityStamp(
            familyId: request.familyId,
            requestId: request.requestId
        )
    }

    // MARK: - Child declaration (FR-1 / FR-25)

    func childTargetState(for request: PendingJoinRequest) -> ChildApprovalTargetState {
        childTargetStates[request.requestId] ?? .unknown
    }

    func childDraft(for request: PendingJoinRequest) -> ChildApprovalDraft {
        childDrafts[request.requestId] ?? .initial(for: childTargetState(for: request))
    }

    /// SRS L125 v2: the requester was a teen when they asked (child wins: only read for a
    /// requester the fresh read shows is not a child).
    func requesterIsTeen(_ request: PendingJoinRequest) -> Bool {
        deps.isRequesterTeen(request.familyId, request.requestId)
    }

    /// SRS L125 v2: the answers offered for this request (an adult requester is not offered
    /// "An adult"; everyone else gets all three).
    func offeredAgeGroupChoices(for request: PendingJoinRequest) -> [MemberAgeGroupChoice] {
        ChildApprovalPolicy.offeredChoices(
            state: childTargetState(for: request),
            requesterIsTeen: requesterIsTeen(request)
        )
    }

    /// "When they turn 18": the years offered.
    var teenAdultYearOptions: [Int] {
        TeenAdultYearMonthOptions.yearOptions(currentYear: deps.currentYearMonth() / 100)
    }

    /// Whether the consent block is expanded for this request.
    func showsConsentBlock(for request: PendingJoinRequest) -> Bool {
        ChildApprovalPolicy.showsConsentBlock(draft: childDraft(for: request))
    }

    /// FR-1/FR-25: Approve stays disabled until the declaration is complete. The server
    /// enforces the same rule; blocking here is what keeps a manager off a raw error.
    func canApprove(request: PendingJoinRequest) -> Bool {
        guard !isExpired(request) else { return false }
        return ChildApprovalPolicy.canApprove(
            state: childTargetState(for: request),
            draft: childDraft(for: request),
            requesterIsTeen: requesterIsTeen(request),
            currentYearMonth: deps.currentYearMonth()
        )
    }

    // MARK: - Decision window (device pass 2026-08-17)

    /// Past its 7-day decision window. The server sweep retires the row within five minutes;
    /// until it does, the row renders TERMINAL rather than offering actions the server refuses.
    func isExpired(_ request: PendingJoinRequest) -> Bool {
        FamilyPendingRequestLifetime.isExpired(createdAt: request.createdAt)
    }

    /// "Expires in 4 days" / "Expires today" / "Expired". On screen from the moment the row
    /// appears, so its eventual retirement is foreseeable instead of a row that vanishes.
    func expiryLabel(for request: PendingJoinRequest) -> String {
        FamilyPendingRequestLifetime.localizedLabel(createdAt: request.createdAt)
    }

    func setIsChild(_ isChild: Bool, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        guard draft.isChild != isChild else { return }
        draft.isChild = isChild
        // Turning the answer back to "not a child" discards any captured consent so a
        // stale acknowledgment can never ride along with a later `true`.
        if !isChild {
            draft.consent.reset()
        } else {
            // ...and symmetrically, answering "yes, a child" discards a half-filled
            // FR-66(b) correction, so clear-evidence can never ride along with a capture.
            draft.correction.reset()
        }
        childDrafts[request.requestId] = draft
    }

    /// SRS L125 v2: "Is this member a child, a teen, or an adult?". nil clears an optional
    /// answer (a teen or adult requester keeps their group); a required answer cannot be
    /// cleared. Switching answers drops the evidence that belonged to the other one.
    func setAgeGroupChoice(_ choice: MemberAgeGroupChoice?, for request: PendingJoinRequest) {
        let state = childTargetState(for: request)
        var draft = childDraft(for: request)
        switch choice {
        case nil:
            guard ChildApprovalPolicy.isAnswerOptional(state: state, requesterIsTeen: requesterIsTeen(request)) else { return }
            draft = .initial(for: state)
        case .child:
            guard draft.isChild != true else { return }
            draft = ChildApprovalDraft(isChild: true, consent: draft.consent)
        case let picked?:
            // Only an offered answer. A Wayfinder requester's "A Wayfinder" keeps their group:
            // no month is asked and none is sent (another month is a change the server holds
            // to the clear rules, which this card never asks).
            guard offeredAgeGroupChoices(for: request).contains(picked),
                  ChildApprovalPolicy.canChoose(picked, state: state) else { return }
            let group: ApprovalNonChildGroup = picked == .teen ? .teen : .adult
            guard draft.isChild != false || draft.nonChildGroup != group else { return }
            // A child requester's correction (reason and boxes) applies to both answers and
            // is kept between them; the month and the teen evidence belong to one answer.
            draft = ChildApprovalDraft(
                isChild: false,
                correction: draft.isChild == false ? draft.correction : ChildCorrectionDraft(),
                nonChildGroup: group,
                teenAdultYearMonth: group == .teen ? draft.teenAdultYearMonth : nil,
                teenCorrection: group == .adult ? draft.teenCorrection : TeenCorrectionDraft()
            )
        }
        childDrafts[request.requestId] = draft
    }

    func setTeenAdultYearMonth(_ yearMonth: Int?, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        draft.teenAdultYearMonth = yearMonth
        childDrafts[request.requestId] = draft
    }

    func setTeenCorrectionReason(_ reason: TeenStatusCorrectionReason?, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        draft.teenCorrection.reason = reason
        childDrafts[request.requestId] = draft
    }

    func setTeenCorrectionAcknowledged(_ acknowledged: Bool, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        draft.teenCorrection.statusAcknowledged = acknowledged
        childDrafts[request.requestId] = draft
    }

    func setTeenCorrectionGuardianAffirmed(_ affirmed: Bool, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        draft.teenCorrection.guardianAffirmed = affirmed
        childDrafts[request.requestId] = draft
    }

    func setConsentAcknowledged(_ acknowledged: Bool, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        let wasComplete = draft.consent.isComplete
        draft.consent.consentAcknowledged = acknowledged
        childDrafts[request.requestId] = draft
        logConsentAcknowledged(wasComplete: wasComplete, isComplete: draft.consent.isComplete)
    }

    func setGuardianAffirmed(_ affirmed: Bool, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        let wasComplete = draft.consent.isComplete
        draft.consent.guardianAffirmed = affirmed
        childDrafts[request.requestId] = draft
        logConsentAcknowledged(wasComplete: wasComplete, isComplete: draft.consent.isComplete)
    }

    func setExpectedAgeOutYearMonth(_ year: Int?, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        draft.consent.expectedAgeOutYearMonth = year
        childDrafts[request.requestId] = draft
    }

    // MARK: - FR-66(b) new-guardian correction

    func setCorrectionReason(
        _ reason: ChildStatusCorrectionReason?,
        for request: PendingJoinRequest
    ) {
        var draft = childDraft(for: request)
        draft.correction.reason = reason
        childDrafts[request.requestId] = draft
    }

    func setCorrectionAcknowledged(_ acknowledged: Bool, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        draft.correction.statusAcknowledged = acknowledged
        childDrafts[request.requestId] = draft
    }

    func setCorrectionGuardianAffirmed(_ affirmed: Bool, for request: PendingJoinRequest) {
        var draft = childDraft(for: request)
        draft.correction.guardianAffirmed = affirmed
        childDrafts[request.requestId] = draft
    }

    /// One fresh read per pending target. `nil` (unreadable — FR-12 denies peer reads of
    /// a non-family child's doc) is `.unknown`, which demands the same explicit answer as
    /// a confirmed child: nothing is ever assumed to be an adult.
    ///
    /// Bounded as a whole rather than per row: N rows under N separate deadlines would be N
    /// times the worst case. An abandoned pass leaves the rows it had not reached at
    /// `.unknown`, which is the fail-closed direction — `.unknown` demands the same explicit
    /// declaration a confirmed child does, so a timeout can never soften an approval.
    func resolveChildTargetStates() async {
        // Device pass 2026-08-17: bounded PER ROW as well as overall. One row is routinely
        // unreadable — FR-12 denies a peer read of a non-member child's doc, and a requester
        // whose account was deleted leaves a row naming a uid whose document is gone for good.
        // Under a single shared deadline that one row could consume the whole budget and leave
        // every row after it at `.unknown`, which disables Approve on rows that had nothing
        // wrong with them: one dead uid, a dead screen. The outer bound still caps the total.
        try? await FamilyCallable.bounded(name: "resolveChildTargetStates") { [weak self] in
            guard let self else { return }
            for request in self.pendingRequests {
                let resolved = try? await FamilyCallable.bounded(
                    name: "resolveIsChildAccount",
                    seconds: Self.perRowChildResolveDeadline
                ) { [deps = self.deps, userId = request.userId] in
                    await deps.resolveIsChildAccount(userId)
                }
                // `try?` flattens, so a per-row timeout and an unreadable doc both land on
                // `nil` — the same fail-closed `.unknown` either way, which is the point.
                let state: ChildApprovalTargetState
                switch resolved {
                case .some(true): state = .alreadyChild
                case .some(false): state = .notChild
                // SRS L102 review: an unreadable read never downgrades a row the server
                // itself has shown to be a child (the child_clear_evidence_required
                // refusal); a refresh would otherwise put the "could not check" card back.
                case .none:
                    state = self.childTargetStates[request.requestId] == .alreadyChild
                        ? .alreadyChild : .unknown
                }
                self.applyTargetState(state, requestId: request.requestId)
            }
        }
    }

    /// Per-row slice of the surface deadline. Short enough that a wedged or denied row cannot
    /// starve the rows behind it, long enough to cover an ordinary cold `users/{uid}` read.
    private static let perRowChildResolveDeadline: TimeInterval = 6

    /// Speaks the notice the child card shows (same keys as `FamilyPendingApprovals`).
    private static func announceChildCard() {
        let prefix = ChildApprovalPolicy.allowsClearAtApproval
            ? "family.child.sticky_notice" : "family.child.declared_notice"
        let title = (prefix + "_title").localized
        let body = (prefix + "_body").localized
        let text = title + ". " + body
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    private func applyTargetState(_ state: ChildApprovalTargetState, requestId: String) {
        let previous = childTargetStates[requestId]
        childTargetStates[requestId] = state
        // Re-seed only an UNTOUCHED draft: a manager's own answer is never overwritten,
        // but a seeded "not a child" default is, the moment the target turns out to be
        // (or might be) flagged.
        let untouched = childDrafts[requestId] == nil
            || childDrafts[requestId] == .initial(for: previous ?? state)
        if untouched {
            childDrafts[requestId] = .initial(for: state)
        }
    }

    /// SRS §12: one event per consent capture, on the parent's instance, no parameters.
    private func logConsentAcknowledged(wasComplete: Bool, isComplete: Bool) {
        guard !wasComplete, isComplete else { return }
        analytics.log(.familyChildConsentAcknowledged)
    }

    // MARK: - Actions

    func approve(request: PendingJoinRequest) async -> Bool {
        guard canApprove(request: request) else { return false }
        return await respond(to: request, approve: true)
    }

    func decline(request: PendingJoinRequest) async -> Bool {
        await respond(to: request, approve: false)
    }

    private func respond(to request: PendingJoinRequest, approve: Bool) async -> Bool {
        // Per-row, not per-surface: a second row must stay actionable while this one runs.
        guard busyKindByRequestId[request.requestId] == nil else { return false }
        guard !processedRequestIds.contains(request.requestId) else { return false }

        guard let authService, authService.isOnline else {
            errorMessage = "Requires network connection".localized
            showError = true
            return false
        }

        let declaration = approve ? childDraft(for: request) : nil

        busyKindByRequestId[request.requestId] = approve ? .approve : .decline

        let outcome: Result<Void, Error>
        do {
            try await deps.respondToPendingRequest(
                familyId,
                request.requestId,
                approve,
                declaration
            )
            outcome = .success(())
        } catch {
            outcome = .failure(error)
        }

        // Release the row BEFORE any reconcile, and outside a `defer` that would only fire
        // once the whole function — reconcile included — had returned. The reconcile awaits
        // Firestore reads that carry no client deadline of their own, so holding the flag
        // across them is what let a SUCCESSFUL approve leave its row disabled until the app
        // was relaunched. The decision is already made at this point; nothing below needs
        // the row locked.
        busyKindByRequestId.removeValue(forKey: request.requestId)

        do {
            try outcome.get()
            if approve {
                analytics.log(.familyJoinRequestApproved)
                logChildDeclarationOutcome(declaration, targetState: childTargetState(for: request))
            } else {
                analytics.log(.familyJoinRequestDeclined)
            }
            // FR-59.1: an APPROVED child row comes back as awaiting_guardian and must stay
            // actionable (its Cancel is the guardian's way out) — marking it processed
            // would disable that button forever. Declines are terminal and stay marked.
            // The refresh below is authoritative either way: adult rows drop out on their
            // own, child rows return wearing the awaiting state.
            if !approve {
                processedRequestIds.insert(request.requestId)
            }
            childDrafts.removeValue(forKey: request.requestId)
            childTargetStates.removeValue(forKey: request.requestId)
            await refreshPendingRequests()
            return true
        } catch {
            // FR-25 race: the target was flagged after our read (or their doc was never
            // readable). Convert the server's rejection into the explicit-choice state
            // instead of surfacing a raw error the manager cannot act on.
            // SRS L102: the same for "not a child" sent for a target the server knows is
            // flagged (the parent could not read it, so the card was `.unknown`): no alert
            // with the server's English sentence; the row becomes the child card.
            if approve,
               FamilyChildApprovalRejection.isMissingExplicitChildDeclaration(error)
                || FamilyChildApprovalRejection.isChildClearEvidenceRequired(error) {
                // SRS L102: while the clear is allowed here, a "No, 13 or older" the parent
                // chose on the yes/no card stays and the card opens the reason-and-boxes
                // section for it; otherwise the answer is cleared and only "Yes, under 13"
                // or Decline is left. (A `.notChild` row's `false` is the seeded toggle,
                // not a chosen answer, so it is cleared as before.)
                let keepsNotChildAnswer = ChildApprovalPolicy.allowsClearAtApproval
                    && FamilyChildApprovalRejection.isChildClearEvidenceRequired(error)
                    && declaration?.isChild == false
                    && childTargetState(for: request).requiresExplicitDeclaration
                applyTargetState(.alreadyChild, requestId: request.requestId)
                var draft = childDraft(for: request)
                draft.isChild = keepsNotChildAnswer ? false : nil
                draft.consent.reset()
                draft.correction.reset()
                childDrafts[request.requestId] = draft
                // SRS L102 review: the alert used to be read aloud; say what the card now
                // says, so a VoiceOver parent knows their answer was replaced.
                Self.announceChildCard()
                return false
            }
            // The request was already resolved (approved/declined elsewhere, or its doc
            // is gone). Reconcile the list instead of alerting on something the manager
            // cannot act on.
            if FamilyMembershipRecoveryPolicy.isAlreadyRemoved(error) {
                processedRequestIds.insert(request.requestId)
                childDrafts.removeValue(forKey: request.requestId)
                childTargetStates.removeValue(forKey: request.requestId)
                await refreshPendingRequests()
                return false
            }
            // SRS L102: a complete correction refused because the family is too new
            // (FR-66(b) seasoning): one translated sentence, never the English server text.
            // The card stays as it is; the parent can approve as a child or decline.
            if approve, FamilyChildApprovalRejection.isFamilyTooNewForChildClear(error) {
                errorMessage = FamilyChildApprovalRejection.familyTooNewMessageKey.localized
                showError = true
                return false
            }
            // SRS L125 v2: a teen refusal is one translated sentence (the repository's
            // `teenRefusalError` already carries it; mapped here too for a raw error).
            if approve, let key = FamilyChildApprovalRejection.teenRefusalMessageKey(error) {
                errorMessage = key.localized
                showError = true
                return false
            }
            // F-21 (FR-65): the server refused this build's consent text or scope selection;
            // only an app update fixes it.
            if approve, FamilyChildApprovalRejection.requiresAppUpdate(error) {
                errorMessage = FamilyChildApprovalRejection.updateRequiredMessageKey.localized
                showError = true
                return false
            }
            errorMessage = error.localizedDescription
            showError = true
            return false
        }
    }

    /// SRS §12: parent-instance events only, with fixed slugs — never a uid or a name.
    private func logChildDeclarationOutcome(
        _ declaration: ChildApprovalDraft?,
        targetState: ChildApprovalTargetState
    ) {
        guard let isChild = declaration?.isChild else { return }
        if isChild {
            analytics.log(.familyChildStatusSet(source: FamilyChildStatusAnalyticsSource.approval.rawValue))
        } else if targetState == .alreadyChild, let reason = declaration?.correction.reason?.rawValue {
            // FR-25: an explicit `false` on a flagged target is a new-guardian correction.
            // FR-66(b): the manager's enumerated reason is what both the server audit row
            // and this event record. A reason-less clear cannot reach here — the UI blocks
            // approval until one is chosen and the server rejects the payload without it.
            analytics.log(.familyChildStatusCorrected(reason: reason))
        }
    }

    private func loadPendingRequests() {
        pendingRequests = familyRepository.getPendingRequests(familyId: familyId)
            .filter { $0.statusEnum.isLiveOnApprovalSurface }
    }

    private func startObservingPendingRequests() {
        pendingObservation?.cancel()
        pendingObservation = familyRepository.$pendingRequests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] pendingByFamily in
                guard let self, pendingByFamily[self.familyId] != nil else { return }
                self.loadPendingRequests()
            }
    }
}
