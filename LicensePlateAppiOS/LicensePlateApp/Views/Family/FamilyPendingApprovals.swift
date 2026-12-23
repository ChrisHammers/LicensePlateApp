//
//  FamilyPendingApprovals.swift
//  LicensePlateApp
//
//  Created for Friends & Family MVP
//

import SwiftUI
import SwiftData

struct FamilyPendingApprovals: View {
    let familyId: String
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var authService: FirebaseAuthService
    @StateObject private var viewModel: FamilyPendingApprovalsViewModel

    init(familyId: String) {
        self.familyId = familyId
        _viewModel = StateObject(wrappedValue: FamilyPendingApprovalsViewModel(familyId: familyId))
    }

    var body: some View {
        NavigationStack {
            AppBackgroundView {
                List {
                    if viewModel.pendingRequests.isEmpty {
                        Text("No pending requests".localized)
                            .foregroundStyle(Color.Theme.softBrown)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding()
                            .listRowBackground(Color.Theme.cardBackground)
                    } else {
                        ForEach(viewModel.pendingRequests) { request in
                            PendingApprovalRow(
                                request: request,
                                stamp: viewModel.identityStamp(for: request),
                                expiryLabel: viewModel.expiryLabel(for: request),
                                isExpired: viewModel.isExpired(request),
                                childTargetState: viewModel.childTargetState(for: request),
                                childDraft: viewModel.childDraft(for: request),
                                canApprove: viewModel.canApprove(request: request),
                                expectedAgeOutYearOptions: ExpectedAgeOutYearOptions.options(
                                    currentYear: Calendar.current.component(.year, from: .now)
                                ),
                                isApproveBusy: viewModel.isBusy(requestId: request.requestId, kind: .approve),
                                isDeclineBusy: viewModel.isBusy(requestId: request.requestId, kind: .decline),
                                isDisabled: viewModel.isRowDisabled(requestId: request.requestId),
                                isAwaitingGuardian: request.statusEnum == .awaitingGuardian,
                                onIsChildChange: { viewModel.setIsChild($0, for: request) },
                                onConsentAcknowledgedChange: {
                                    viewModel.setConsentAcknowledged($0, for: request)
                                },
                                onGuardianAffirmedChange: {
                                    viewModel.setGuardianAffirmed($0, for: request)
                                },
                                onExpectedAgeOutYearMonthChange: {
                                    viewModel.setExpectedAgeOutYearMonth($0, for: request)
                                },
                                onCorrectionReasonChange: {
                                    viewModel.setCorrectionReason($0, for: request)
                                },
                                onCorrectionAcknowledgedChange: {
                                    viewModel.setCorrectionAcknowledged($0, for: request)
                                },
                                onCorrectionGuardianAffirmedChange: {
                                    viewModel.setCorrectionGuardianAffirmed($0, for: request)
                                },
                                onApprove: {
                                    await viewModel.approve(request: request)
                                },
                                onDecline: {
                                    await viewModel.decline(request: request)
                                },
                                offeredChoices: viewModel.offeredAgeGroupChoices(for: request),
                                requesterIsTeen: viewModel.requesterIsTeen(request),
                                teenYearOptions: viewModel.teenAdultYearOptions,
                                onAgeGroupChoice: { viewModel.setAgeGroupChoice($0, for: request) },
                                onTeenAdultYearMonthChange: { viewModel.setTeenAdultYearMonth($0, for: request) },
                                onTeenCorrectionReasonChange: { viewModel.setTeenCorrectionReason($0, for: request) },
                                onTeenCorrectionAcknowledgedChange: {
                                    viewModel.setTeenCorrectionAcknowledged($0, for: request)
                                },
                                onTeenCorrectionGuardianAffirmedChange: {
                                    viewModel.setTeenCorrectionGuardianAffirmed($0, for: request)
                                }
                            )
                            .listRowBackground(Color.Theme.cardBackground)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Pending Approvals".localized)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                viewModel.configure(authService: authService, modelContext: modelContext)
                viewModel.onAppear()
            }
            .task(id: familyId) {
                viewModel.configure(authService: authService, modelContext: modelContext)
                await viewModel.refreshPendingRequests()
            }
            .onDisappear {
                viewModel.onDisappear()
            }
            .refreshable {
                await viewModel.refreshPendingRequests()
            }
            .alert("Error".localized, isPresented: $viewModel.showError) {
                Button("OK".localized, role: .cancel) { }
            } message: {
                Text(viewModel.errorMessage ?? "Unknown error".localized)
            }
        }
    }
}

struct PendingApprovalRow: View {
    let request: PendingJoinRequest
    /// FR-86: identity stamped onto the pending doc at creation (server agent), so two
    /// pending children are distinguishable on this approve screen before — or even
    /// without — a live user-doc resolve. Supplied by the view model from the repository's
    /// parsed projection; `nil` on unstamped rows, which keeps the generic placeholder.
    ///
    /// Device pass 2026-08-17: previously read off the request as a `@Transient`, which is
    /// nil on every row that comes back out of SwiftData — i.e. every row this list renders.
    var stamp: PendingIdentityStamp?
    /// Device pass 2026-08-17: the row's own decision window, rendered from the moment it
    /// appears. Both values are decided by the view model — see `FamilyPendingRequestLifetime`.
    var expiryLabel: String = ""
    var isExpired: Bool = false
    /// COPPA FR-1/FR-25 rendered projections — all decided by the view model.
    let childTargetState: ChildApprovalTargetState
    let childDraft: ChildApprovalDraft
    let canApprove: Bool
    let expectedAgeOutYearOptions: [Int]
    let isApproveBusy: Bool
    let isDeclineBusy: Bool
    let isDisabled: Bool
    /// FR-59.1: the captain approved and the guardian's email confirmation is out.
    /// Nothing here is approvable any more — the outstanding action is in the
    /// guardian's inbox — so the approve controls and the consent acks give way to a
    /// waiting state. Decline stays: it is the cancel.
    var isAwaitingGuardian: Bool = false
    let onIsChildChange: (Bool) -> Void
    let onConsentAcknowledgedChange: (Bool) -> Void
    let onGuardianAffirmedChange: (Bool) -> Void
    let onExpectedAgeOutYearMonthChange: (Int?) -> Void
    /// FR-66(b): the new-guardian correction block, shown only when clearing a KNOWN flag.
    let onCorrectionReasonChange: (ChildStatusCorrectionReason?) -> Void
    let onCorrectionAcknowledgedChange: (Bool) -> Void
    let onCorrectionGuardianAffirmedChange: (Bool) -> Void
    let onApprove: () async -> Bool
    let onDecline: () async -> Bool
    /// SRS L125 v2: "Is this member a child, a teen, or an adult?" — the answers offered
    /// (never a teen or adult requester's present group), decided by the view model.
    var offeredChoices: [MemberAgeGroupChoice] = MemberAgeGroupChoice.allCases
    var requesterIsTeen: Bool = false
    var teenYearOptions: [Int] = TeenAdultYearMonthOptions.yearOptions(
        currentYear: Calendar.current.component(.year, from: .now)
    )
    var onAgeGroupChoice: (MemberAgeGroupChoice?) -> Void = { _ in }
    var onTeenAdultYearMonthChange: (Int?) -> Void = { _ in }
    var onTeenCorrectionReasonChange: (TeenStatusCorrectionReason?) -> Void = { _ in }
    var onTeenCorrectionAcknowledgedChange: (Bool) -> Void = { _ in }
    var onTeenCorrectionGuardianAffirmedChange: (Bool) -> Void = { _ in }
    @State private var resolvedUser: AppUser?
    /// The radio mark of the yes/no tiles: 20 pt at the default text size, growing with the text.
    @ScaledMetric(relativeTo: .subheadline) private var choiceGlyphSize: CGFloat = 20

    private var displayUser: AppUser? {
        request.user ?? resolvedUser
    }

    private var stampedDisplayName: String? { stamp?.userName }

    private var stampedAvatarId: String? { stamp?.avatarId }

    private var isApproveDisabled: Bool {
        isDisabled || !canApprove
    }

    @ViewBuilder
    private var identity: some View {
        if let user = displayUser {
            UserIdentityRowView(user: user, subtitle: nil, avatarSize: 50)
        } else {
            HStack(spacing: 12) {
                // Unknown/absent id falls back to the standard placeholder icon
                // — same catalog lookup roster rows use (AvatarImageView(avatarId:)).
                AvatarImageView(avatarId: stampedAvatarId, size: 50)
                Text(stampedDisplayName ?? "User".localized)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
            }
        }
    }

    /// L60 (owner 2026-12-11): the actions sit at the bottom of the card, after the child
    /// section, so the captain reads the consent block before the buttons that act on it.
    /// Side by side when the pair fits the row, below each other when it does not. Never
    /// force them side by side: the buttons' fixed widths then pushed the whole row wider
    /// than the screen, and every line of the row, consent block included, was cut off at
    /// both edges (F-21, device pass 2026-11-19).
    /// Owner 2026-12-12: the pair sits at the trailing edge of the card, Approve outermost
    /// and Decline just before it. Stacked, both keep the trailing edge, Approve on top.
    private var actionButtons: some View {
        ViewThatFits(in: .horizontal) {
            approvalButtons
            VStack(alignment: .trailing, spacing: 12) {
                approveButton
                declineButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// Who is asking, then (L60) what the captain reads, then the actions — top to bottom,
    /// which is also the VoiceOver order. The identity has the full row width to itself, so
    /// the name no longer wraps beside the buttons at large text sizes. The whole card is one
    /// VoiceOver group labelled with the requester, so Approve / Decline / Cancel still
    /// announce whose request they act on, as they did when they sat in the name's group.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            identity

            if isAwaitingGuardian {
                awaitingGuardianLine

                awaitingGuardianButtons
            } else {
                expiryLine

                childDeclarationSection

                actionButtons
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(pendingApprovalAccessibilityLabel)
        .padding(.vertical, 8)
        .task(id: request.userId) {
            await resolveUserIfNeeded()
        }
    }

    /// FR-59.1 awaiting state, rendered from the Approval Level data
    /// (`ConsentAssurancePolicy.awaitingPresentation` — owner design 2026-08-27): the
    /// copy and icon belong to the verification METHOD in flight, so a future Level 2
    /// method describes its own channel without touching this view. Icon + text, never
    /// colour alone.
    private var awaitingPresentation: ConsentAssurancePolicy.AwaitingPresentation {
        ConsentAssurancePolicy.awaitingPresentation()
    }

    private var awaitingGuardianLine: some View {
        let presentation = awaitingPresentation
        return HStack(spacing: 6) {
            Image(systemName: presentation.iconSystemName)
                .font(.system(size: 12, weight: .semibold))
                .accessibleDecorative()
            Text(presentation.subtitleKey.localized)
                .font(.system(.caption, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.Theme.softBrown)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.subtitleKey.localized)
    }

    private var awaitingGuardianButtons: some View {
        let presentation = awaitingPresentation
        return Button {
            Task {
                guard !isDisabled else { return }
                _ = await onDecline()
            }
        } label: {
            InviteActionLabel(
                title: "Cancel".localized,
                isBusy: isDeclineBusy,
                busyKind: .decline
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.bordered)
        .disabled(isDisabled)
        .accessibleButton(
            label: presentation.cancelAccessibilityKey.localized,
            hint: presentation.subtitleKey.localized
        )
    }

    /// The decision window. Terminal state carries an icon as well as a colour — state is never
    /// conveyed by colour alone.
    @ViewBuilder
    private var expiryLine: some View {
        if !expiryLabel.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: isExpired ? "clock.badge.xmark" : "clock")
                    .font(.system(size: 12, weight: .semibold))
                    .accessibleDecorative()
                Text(expiryLabel)
                    .font(.system(.caption, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isExpired ? Color.Theme.primaryBlue : Color.Theme.softBrown)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(expiryLabel)
        }
    }

    /// Decline first, Approve last: Approve ends the row at the trailing edge.
    private var approvalButtons: some View {
        HStack(spacing: 12) {
            declineButton
            approveButton
        }
    }

    private var approveButton: some View {
        Button {
            Task {
                guard !isApproveDisabled else { return }
                _ = await onApprove()
            }
        } label: {
            InviteActionLabel(
                title: "Approve".localized,
                isBusy: isApproveBusy,
                busyKind: .approve
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.Theme.primaryBlue)
        .disabled(isApproveDisabled)
        .accessibleButton(
            label: isApproveBusy
                ? InviteBusyKind.approve.localizedBusyTitle
                : "family.a11y.approve_join".localized,
            hint: canApprove ? nil : "family.child.approve_blocked_hint".localized
        )
    }

    private var declineButton: some View {
        Button {
            Task {
                guard !isDisabled else { return }
                _ = await onDecline()
            }
        } label: {
            InviteActionLabel(
                title: "Decline".localized,
                isBusy: isDeclineBusy,
                busyKind: .decline
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.bordered)
        .disabled(isDisabled)
        .accessibleButton(
            label: isDeclineBusy
                ? InviteBusyKind.decline.localizedBusyTitle
                : "family.a11y.decline_join".localized
        )
    }

    /// FR-1 / SRS L125 v2: "Is this member a child, a teen, or an adult?" and the block the
    /// answer opens. FR-25: when the target is already flagged — or could not be read at
    /// all — the notice says so and an answer is required, because the server refuses a
    /// silent approval. A Wayfinder requester gets the same: their notice, and an answer
    /// before Approve (owner 2026-12-23). Only an adult requester's answer is optional: no
    /// answer keeps them an adult.
    @ViewBuilder
    private var childDeclarationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !ChildApprovalPolicy.isAnswerOptional(state: childTargetState, requesterIsTeen: requesterIsTeen) {
                stickyNotice
            }
            explicitChoicePicker

            if ChildApprovalPolicy.showsConsentBlock(draft: childDraft) {
                FamilyChildConsentBlock(
                    kind: .join,
                    draft: childDraft.consent,
                    yearOptions: expectedAgeOutYearOptions,
                    onConsentAcknowledgedChange: onConsentAcknowledgedChange,
                    onGuardianAffirmedChange: onGuardianAffirmedChange,
                    onExpectedAgeOutYearMonthChange: onExpectedAgeOutYearMonthChange
                )
                .disabled(isDisabled)
            }

            // FR-66(b): clearing a flag we KNOW is set now costs the same evidence as
            // setting one. Mutually exclusive with the consent block above, which is the
            // `isChild == true` branch.
            if ChildApprovalPolicy.showsCorrectionBlock(state: childTargetState, draft: childDraft) {
                FamilyChildCorrectionBlock(
                    draft: childDraft.correction,
                    onReasonChange: onCorrectionReasonChange,
                    onStatusAcknowledgedChange: onCorrectionAcknowledgedChange,
                    onGuardianAffirmedChange: onCorrectionGuardianAffirmedChange
                )
                .disabled(isDisabled)
            }

            // SRS L125 v2: "A teen" asks when they turn 18.
            if ChildApprovalPolicy.showsTeenMonthPicker(
                state: childTargetState,
                requesterIsTeen: requesterIsTeen,
                draft: childDraft
            ) {
                TeenAdultMonthPicker(
                    yearMonth: childDraft.teenAdultYearMonth,
                    yearOptions: teenYearOptions,
                    onChange: onTeenAdultYearMonthChange
                )
                .disabled(isDisabled)
            }

            // SRS L125 v2: a teen set as an adult carries a reason and both boxes.
            if ChildApprovalPolicy.showsTeenCorrectionBlock(
                state: childTargetState,
                requesterIsTeen: requesterIsTeen,
                draft: childDraft
            ) {
                FamilyTeenCorrectionBlock(
                    draft: childDraft.teenCorrection,
                    onReasonChange: onTeenCorrectionReasonChange,
                    onStatusAcknowledgedChange: onTeenCorrectionAcknowledgedChange,
                    onGuardianAffirmedChange: onTeenCorrectionGuardianAffirmedChange
                )
                .disabled(isDisabled)
            }
        }
    }

    @ViewBuilder
    private var stickyNotice: some View {
        let isSticky = childTargetState == .alreadyChild
        // SRS L102: while a flagged target cannot be cleared here, the notice says what is
        // left (approve as a child, or decline) instead of asking for a yes/no.
        let isDeclaredOnly = isSticky && !ChildApprovalPolicy.allowsClearAtApproval
        // SRS L125 v2 (owner 2026-12-23: "the same as a child"): a Wayfinder requester gets
        // the same notice, in Wayfinder words, with the badge's icon.
        let isWayfinder = ChildApprovalPolicy.requesterGroup(
            state: childTargetState,
            requesterIsTeen: requesterIsTeen
        ) == .teen
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isWayfinder ? "figure.walk" : isSticky ? "figure.child" : "questionmark.circle")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.Theme.primaryBlue)
                .accessibleDecorative()
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    (isWayfinder
                        ? "family.teen.sticky_notice_title"
                        : isDeclaredOnly
                        ? "family.child.declared_notice_title"
                        : isSticky
                        ? "family.child.sticky_notice_title"
                        : "family.child.unknown_notice_title").localized
                )
                .font(.system(.footnote, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                Text(
                    (isWayfinder
                        ? "family.teen.sticky_notice_body"
                        : isDeclaredOnly
                        ? "family.child.declared_notice_body"
                        : isSticky
                        ? "family.child.sticky_notice_body"
                        : "family.child.unknown_notice_body").localized
                )
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.Theme.primaryBlue.opacity(0.08))
        )
        .accessibilityElement(children: .combine)
    }

    /// FR-25: the required yes/no answer, as two separate choice tiles.
    ///
    /// Device report 2026-12-13 (owner: "I am having a hard time clicking the "Yes, under 13"
    /// and "No 13 or older" buttons when on a real phone"): this was a segmented control,
    /// measured at about 31 pt tall, that took a touch only inside that band. Each tile is a
    /// plain SwiftUI Button at least 48 pt tall and as wide as the card, with the whole tile as
    /// its target (the consent checkboxes' pattern), one under the other in every language and
    /// at every text size. Same strings, same answer (`onIsChildChange`), nothing chosen
    /// at first; the chosen tile is filled AND carries the filled radio mark, so the state
    /// never rests on colour alone. The labels are bold at subheadline size (large text for
    /// contrast purposes): white on the chosen fill and the theme blue on the card both clear
    /// 3:1 in light and dark, as does the unchosen tile's full-strength border.
    ///
    /// SRS L125 v2: three answers ("A child", "A Wayfinder", "An adult"), one tile each, the
    /// same tile; an adult requester is not offered "An adult", and only their answer is
    /// optional (tapping the chosen tile again clears it; the caption says what no answer
    /// does). A Wayfinder requester's "A Wayfinder" keeps their group.
    private var explicitChoicePicker: some View {
        let isOptional = ChildApprovalPolicy.isAnswerOptional(state: childTargetState, requesterIsTeen: requesterIsTeen)
        return VStack(alignment: .leading, spacing: 8) {
            Text("family.age_group.choice_label".localized)
                .font(.system(.footnote, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                .fixedSize(horizontal: false, vertical: true)

            if isOptional {
                Text("family.age_group.choice_optional".localized)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 8) {
                ForEach(offeredChoices) { choice in
                    choiceTile(choice, isOptional: isOptional)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("family.age_group.choice_label".localized)
        }
    }

    private func choiceTile(_ choice: MemberAgeGroupChoice, isOptional: Bool) -> some View {
        let isSelected = childDraft.selectedChoice(state: childTargetState) == choice
        // SRS L102: "A teen" and "An adult" stay on screen for a flagged target but cannot be
        // chosen while `ChildApprovalPolicy.allowsClearAtApproval` is off. Disabled, so
        // VoiceOver reads it as dimmed; greyed, and the notice above says why.
        let isLocked = !ChildApprovalPolicy.canChoose(choice, state: childTargetState)
        let title = choice.localizedTitle
        return Button {
            onAgeGroupChoice(isSelected && isOptional ? nil : choice)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: choiceGlyphSize))
                Text(title)
                    .font(.system(.subheadline, design: .rounded))
                    .fontWeight(.bold)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Color.white : Color.Theme.primaryBlue)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.Theme.primaryBlue : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.Theme.primaryBlue, lineWidth: isSelected ? 0 : 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isDisabled || isLocked ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(
            isSelected
                ? "family.child.a11y.checked".localized
                : "family.child.a11y.unchecked".localized
        )
        .accessibilityHint(
            isLocked ? "" : (isOptional ? "family.age_group.choice_optional_hint" : "family.child.choice_hint").localized
        )
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        // Last, after the accessibility modifiers: `.accessibilityElement(children: .ignore)`
        // builds a new element, and a `.disabled` before it is not exposed (no "dimmed").
        .disabled(isDisabled || isLocked)
    }

    private var pendingApprovalAccessibilityLabel: String {
        if let user = displayUser {
            return "\(user.displayName), @\(user.userName)"
        }
        if let name = stampedDisplayName {
            return name
        }
        return "User".localized
    }

    private func resolveUserIfNeeded() async {
        if request.user != nil {
            await MainActor.run { resolvedUser = nil }
            return
        }
        do {
            if let fetched = try await UserRepository.shared.getUser(userId: request.userId) {
                await MainActor.run {
                    self.resolvedUser = fetched
                }
            }
        } catch {
            #if DEBUG
            print("⚠️ PendingApprovalRow failed to resolve user \(request.userId): \(error.localizedDescription)")
            #endif
        }
    }
}

#Preview {
    FamilyPendingApprovals(familyId: "test")
        .environmentObject(FirebaseAuthService())
        .modelContainer(for: [PendingJoinRequest.self], inMemory: true)
}

#Preview("Approval row — adult target") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-1", familyId: "fam", userId: "u1", requestedBy: "u1", method: .code),
            childTargetState: .notChild,
            childDraft: .initial(for: .notChild),
            canApprove: true,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
}

#Preview("Approval row — child declared, consent pending") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-2", familyId: "fam", userId: "u2", requestedBy: "u2", method: .code),
            childTargetState: .notChild,
            childDraft: ChildApprovalDraft(isChild: true),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
}

/// L60: Approve and Decline under the consent block, at an accessibility text size — the
/// buttons go below each other when the pair is wider than the row; nothing is cut off.
#Preview("Approval row — child declared, accessibility size") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-7", familyId: "fam", userId: "u7", requestedBy: "u7", method: .code),
            stamp: PendingIdentityStamp(firestoreData: ["userName": "pending_pat", "avatarId": "scout_otter"]),
            childTargetState: .notChild,
            childDraft: ChildApprovalDraft(isChild: true),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility2)
}

/// L60: an adult request at an accessibility text size — child switch, then the buttons.
#Preview("Approval row — adult target, accessibility size") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-8", familyId: "fam", userId: "u8", requestedBy: "u8", method: .code),
            stamp: PendingIdentityStamp(firestoreData: ["userName": "pending_pat", "avatarId": "scout_otter"]),
            childTargetState: .notChild,
            childDraft: .initial(for: .notChild),
            canApprove: true,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility2)
}

/// FR-59.1 + L60: waiting for the guardian — the waiting line, then Cancel at the bottom.
#Preview("Approval row — awaiting guardian") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-9", familyId: "fam", userId: "u9", requestedBy: "u9", method: .code),
            stamp: PendingIdentityStamp(firestoreData: ["userName": "pending_pat", "avatarId": "scout_otter"]),
            childTargetState: .notChild,
            childDraft: ChildApprovalDraft(isChild: true),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            isAwaitingGuardian: true,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { false },
            onDecline: { true }
        )
    }
}

#Preview("Approval row — awaiting guardian, accessibility size") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-10", familyId: "fam", userId: "u10", requestedBy: "u10", method: .code),
            stamp: PendingIdentityStamp(firestoreData: ["userName": "pending_pat", "avatarId": "scout_otter"]),
            childTargetState: .notChild,
            childDraft: ChildApprovalDraft(isChild: true),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            isAwaitingGuardian: true,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { false },
            onDecline: { true }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility2)
}

/// FR-66(b): the state that used to approve with one tap and now cannot. SRS L102: also the
/// card right after the server refused a bare "No, 13 or older" (child_clear_evidence_required):
/// the answer stays "No", the reason and the two boxes are open, Approve waits for them. The
/// correction block shows here only while `ChildApprovalPolicy.allowsClearAtApproval` is on.
#Preview("Approval row — clearing a sticky flag") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-4", familyId: "fam", userId: "u4", requestedBy: "u4", method: .code),
            childTargetState: .alreadyChild,
            childDraft: ChildApprovalDraft(isChild: false),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
}

/// FR-86: no cached `AppUser` to resolve (the reinstall / non-readable-child case), so the
/// row renders entirely off the server's stamp instead of "User" + a placeholder avatar.
#Preview("Approval row — stamped identity, no resolved user") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-5", familyId: "fam", userId: "u5", requestedBy: "u5", method: .code),
            stamp: PendingIdentityStamp(
                firestoreData: ["userName": "pending_pat", "avatarId": "scout_otter"]
            ),
            childTargetState: .notChild,
            childDraft: .initial(for: .notChild),
            canApprove: true,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
}

/// Device pass 2026-08-17: the row past its 7-day decision window. Terminal and visibly so —
/// the state the owner previously saw as an ordinary, still-approvable row.
#Preview("Approval row — decision window elapsed") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(
                requestId: "req-6",
                familyId: "fam",
                userId: "u6",
                requestedBy: "u6",
                method: .code,
                createdAt: .now.addingTimeInterval(-8 * 24 * 60 * 60)
            ),
            stamp: PendingIdentityStamp(firestoreData: ["userName": "pending_pat"]),
            expiryLabel: "family.pending.expired".localized,
            isExpired: true,
            childTargetState: .notChild,
            childDraft: .initial(for: .notChild),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: true,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { false },
            onDecline: { true }
        )
    }
}

#Preview("Approval row — sticky child target, answered, accessibility size") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-3b", familyId: "fam", userId: "u3b", requestedBy: "u3b", method: .code),
            childTargetState: .alreadyChild,
            childDraft: ChildApprovalDraft(isChild: true),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}

/// SRS L102: the card after the server's evidence refusal, at a large text size: the answer
/// "No, 13 or older" kept, the notice, the reason picker and both confirm boxes, Approve off.
/// With `allowsClearAtApproval` off the same row shows the declared-child notice and a greyed
/// "No, 13 or older" instead (the answer is then cleared, see the view model).
#Preview("Approval row — after the evidence refusal, accessibility size") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-3c", familyId: "fam", userId: "u3c", requestedBy: "u3c", method: .code),
            childTargetState: .alreadyChild,
            childDraft: ChildApprovalDraft(isChild: false),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}

/// SRS L102: with `allowsClearAtApproval` off this shows the declared-child notice and the
/// greyed "No, 13 or older"; with it on, the sticky notice and both answers.
#Preview("Approval row — sticky child target") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-3", familyId: "fam", userId: "u3", requestedBy: "u3", method: .code),
            childTargetState: .alreadyChild,
            childDraft: .initial(for: .alreadyChild),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Approval row — adult requester set as a teen (SRS L125 v2)") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-t1", familyId: "fam", userId: "t1", requestedBy: "t1", method: .code),
            childTargetState: .notChild,
            childDraft: ChildApprovalDraft(isChild: false, nonChildGroup: .teen),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true },
            offeredChoices: [.child, .teen]
        )
    }
}

#Preview("Approval row — teen requester set as an adult, dark, large text") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-t2", familyId: "fam", userId: "t2", requestedBy: "t2", method: .code),
            childTargetState: .notChild,
            childDraft: ChildApprovalDraft(
                isChild: false,
                nonChildGroup: .adult,
                teenCorrection: TeenCorrectionDraft(reason: .teenTurned18)
            ),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true },
            offeredChoices: [.child, .adult],
            requesterIsTeen: true
        )
    }
    .preferredColorScheme(.dark)
    .environment(\.dynamicTypeSize, .accessibility2)
}

#Preview("Approval row — child requester, three answers") {
    List {
        PendingApprovalRow(
            request: PendingJoinRequest(requestId: "req-t3", familyId: "fam", userId: "t3", requestedBy: "t3", method: .code),
            childTargetState: .alreadyChild,
            childDraft: .initial(for: .alreadyChild),
            canApprove: false,
            expectedAgeOutYearOptions: Array(2026...2039),
            isApproveBusy: false,
            isDeclineBusy: false,
            isDisabled: false,
            onIsChildChange: { _ in },
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in },
            onCorrectionReasonChange: { _ in },
            onCorrectionAcknowledgedChange: { _ in },
            onCorrectionGuardianAffirmedChange: { _ in },
            onApprove: { true },
            onDecline: { true }
        )
    }
}
