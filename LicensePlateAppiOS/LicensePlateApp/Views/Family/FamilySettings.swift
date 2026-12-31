//
//  FamilySettings.swift
//  LicensePlateApp
//
//  Created for Friends & Family MVP
//

import SwiftUI
import SwiftData

struct FamilySettings: View {
    let familyId: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var authService: FirebaseAuthService
    @StateObject private var viewModel: FamilySettingsViewModel
    @State private var showLeaveFamilyConfirmation = false
    @State private var showDeleteFamilyConfirmation = false
    
    init(familyId: String) {
        self.familyId = familyId
        let familyRepo = FamilyRepository.shared
        _viewModel = StateObject(wrappedValue: FamilySettingsViewModel(
            familyRepository: familyRepo,
            authService: FirebaseAuthService()
        ))
    }
    
    var body: some View {
        NavigationStack {
            AppBackgroundView {
                List {
                    // Family Name
                    if viewModel.isCaptainOrCreator {
                        Section("Family Name".localized) {
                            HStack(spacing: 12) {
                                FamilyInitialAvatarView(
                                    familyName: viewModel.familyName.isEmpty ? "?" : viewModel.familyName,
                                    size: 44
                                )
                                .accessibilityHidden(true)
                                SettingEditableTextRow(
                                    title: "Name".localized,
                                    value: $viewModel.familyName,
                                    placeholder: "Enter family name".localized,
                                    detail: nil,
                                    // SRS L147: the field stops at the longest family name.
                                    maxLength: NameLengthLimit.familyName,
                                    isDisabled: viewModel.isSavingName || !authService.isOnline,
                                    onSave: {
                                        viewModel.saveFamilyName()
                                    },
                                    onCancel: {
                                        viewModel.cancelFamilyNameEditing()
                                    }
                                )
                            }
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                        
                        // Members
                        Section("Members".localized) {
                            ForEach(viewModel.members) { member in
                                FamilyMemberSettingsRow(
                                    member: member,
                                    familyCreatorId: viewModel.family?.creatorId,
                                    isChild: viewModel.isChildMember(memberId: member.userId),
                                    isConsentPending: viewModel.isConsentPendingMember(memberId: member.userId),
                                    isTeen: viewModel.isTeenMember(memberId: member.userId)
                                )
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    if viewModel.canRemove(memberId: member.userId) {
                                        Button(role: .destructive) {
                                            viewModel.confirmRemoveMember(memberId: member.userId)
                                        } label: {
                                            Label("Remove".localized, systemImage: "person.fill.xmark")
                                        }
                                        .disabled(viewModel.isRemovingMember)
                                    }
                                }

                                // COPPA F-8 (FR-2/5/20/29/30): creator/captain-only child
                                // controls. Mirrors the server's target rules — no self,
                                // no creator — so a control is never offered that the
                                // callable would reject.
                                if viewModel.canManageChildStatus(memberId: member.userId) {
                                    FamilyChildManageControls(
                                        target: viewModel.childMemberTarget(for: member),
                                        isChild: viewModel.isChildMember(memberId: member.userId),
                                        // Fix 2 (2026-08-16): every row disables while ANY
                                        // deletion is in flight, but only the matching row
                                        // spins — see `isDeletingChildData(memberId:)`.
                                        isBusy: viewModel.isSavingChildStatus || viewModel.isChildDataDeletionInFlight || viewModel.isRemovingMember || viewModel.isAdoptingChildHere || viewModel.isChangingCaptainRole,
                                        isDeletingChildData: viewModel.isDeletingChildData(memberId: member.userId),
                                        onMarkAsChild: { viewModel.beginMarkAsChild($0) },
                                        onCorrect: { viewModel.beginCorrectChildStatus($0) },
                                        onOpenPrivacy: { viewModel.openChildPrivacy($0) },
                                        // FR-63(a): the manage control routes into the SAME
                                        // removal choice as swipe-Remove — never straight
                                        // into deletion.
                                        onRemove: { viewModel.confirmRemoveMember(memberId: $0.memberUserId) },
                                        onTransferDevice: { viewModel.openChildDeviceTransfer($0) },
                                        onAdoptHere: { viewModel.beginAdoptChildHere($0) },
                                        isAdoptingHere: viewModel.isAdoptingChildHere(memberId: member.userId),
                                        ageLine: viewModel.memberAgeLine(memberId: member.userId),
                                        isTeen: viewModel.isTeenMember(memberId: member.userId),
                                        onSetAsTeen: { viewModel.beginSetAsTeen($0) },
                                        onSetAsAdult: { viewModel.beginSetAsAdult($0) }
                                    )
                                }

                                // SRS L126: the creator names one adult member Captain, or
                                // takes the role back. Offered only where the server allows it.
                                if let captainAction = viewModel.captainRoleAction(memberId: member.userId) {
                                    FamilyCaptainRoleControl(
                                        action: captainAction,
                                        memberDisplayName: member.user?.displayName ?? "Member".localized,
                                        isBusy: viewModel.isChangingCaptainRole(memberId: member.userId),
                                        isDisabled: viewModel.isChangingCaptainRole || viewModel.isSavingChildStatus || viewModel.isRemovingMember,
                                        onTap: { viewModel.beginCaptainRoleChange(memberId: member.userId) }
                                    )
                                }
                            }
                        }
                        .listRowBackground(Color.Theme.cardBackground)

                    }

                    
                    // FR-61/FR-62: children this account consented for who are no
                    // longer on the roster — review and deletion rights survive the
                    // child's removal. Personal to the guardian, so outside the
                    // captain-only blocks.
                    if !viewModel.pastGuardedChildren.isEmpty {
                        Section {
                            ForEach(viewModel.pastGuardedChildren) { row in
                                GuardedChildRowView(
                                    row: row,
                                    isBusy: viewModel.isChildDataDeletionInFlight,
                                    isDeleting: viewModel.isDeletingChildData(memberId: row.childUserId),
                                    onOpenPrivacy: { viewModel.openGuardedChildPrivacy(row) },
                                    onDeleteData: { viewModel.beginDeleteDataForGuardedChild(row) }
                                )
                            }
                        } header: {
                            Text("family.guardianship.section_title".localized)
                        } footer: {
                            Text("family.guardianship.section_footer".localized)
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                    }

                    // Leave Family (All members except creator)
                    if !viewModel.isCreator {
                        Section {
                            Button(role: .destructive) {
                                showLeaveFamilyConfirmation = true
                            } label: {
                                if viewModel.isLeavingFamily {
                                    HStack {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                        Text("Leaving...".localized)
                                    }
                                } else {
                                    Text("Leave Family".localized)
                                        .foregroundColor(.red)
                                }
                            }
                            .disabled(viewModel.isLeavingFamily)
                            .accessibleButton(label: "Leave Family".localized)
                        } header: {
                            Text("Leave Family".localized)
                        } footer: {
                            Text("You will be removed from this family and will need to be invited again to rejoin.".localized)
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                    }
                    
                    // Danger Zone (Creator only)
                    if viewModel.isCreator {
                        Section {
                            Button(role: .destructive) {
                                showDeleteFamilyConfirmation = true
                            } label: {
                                if viewModel.isDeletingFamily {
                                    HStack {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                        Text("Deleting...".localized)
                                    }
                                } else {
                                    Text("Delete Family".localized)
                                }
                            }
                            .foregroundColor(.red)
                            .disabled(viewModel.isDeletingFamily)
                            .accessibleButton(
                                label: viewModel.isDeletingFamily
                                    ? "Deleting...".localized
                                    : "Delete Family".localized
                            )
                        } header: {
                            Text("Danger Zone".localized)
                        } footer: {
                            Text("This will permanently delete the family and remove all members. This action cannot be undone.".localized)
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Family Settings".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done".localized) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                viewModel.setModelContext(modelContext)
                viewModel.setAuthService(authService)
                viewModel.loadData(familyId: familyId)
                // Owner (2026-08-16): roster hydration only fetches a member's user doc
                // once per session and caches it — this forces a fresh read so avatar/
                // username edits made elsewhere stop being stuck on the old copy.
                viewModel.refreshMemberIdentitiesIfNeeded()
                // FR-61 ex-member entry: the guardian's past children, server-fed.
                viewModel.refreshGuardedChildren()
            }
            .onChange(of: viewModel.didLeaveOrDelete) { _, didLeave in
                if didLeave { dismiss() }
            }
            .alert("Leave Family".localized, isPresented: $showLeaveFamilyConfirmation) {
                Button("Cancel".localized, role: .cancel) {}
                Button("Leave".localized, role: .destructive) {
                    viewModel.leaveFamily()
                }
            } message: {
                Text("Are you sure you want to leave this family? You will need to be invited again to rejoin.".localized)
            }
            .alert(
                "Remove Family Member".localized,
                isPresented: Binding(
                    get: { viewModel.memberIdPendingRemoval != nil },
                    set: { if !$0 { viewModel.cancelRemoveMember() } }
                )
            ) {
                Button("Cancel".localized, role: .cancel) {
                    viewModel.cancelRemoveMember()
                }
                if viewModel.pendingRemovalIsChild {
                    // FR-63(a): removing a child is a consent revocation — §312.6(a)(2)
                    // requires the explicit choice between stopping collection (account
                    // kept restricted, rights retained) and deleting the data now.
                    // BOTH entry surfaces land here: swipe-Remove and the manage
                    // control's "Remove from family…".
                    Button("family.child.remove_keep_data".localized) {
                        viewModel.removePendingMember()
                    }
                    Button("family.child.remove_and_delete".localized, role: .destructive) {
                        viewModel.chooseDeletionForPendingRemoval()
                    }
                } else {
                    Button("Remove".localized, role: .destructive) {
                        viewModel.removePendingMember()
                    }
                }
            } message: {
                if viewModel.pendingRemovalIsChild {
                    Text("family.child.remove_choice_message".localized)
                } else {
                    Text("They will be removed from this family and must be invited again to rejoin.".localized)
                }
            }
            .alert("Error".localized, isPresented: $viewModel.showErrorAlert) {
                Button("OK".localized) {
                    viewModel.errorMessage = nil
                }
            } message: {
                if let error = viewModel.errorMessage {
                    Text(error)
                }
            }
            .alert("Delete Family".localized, isPresented: $showDeleteFamilyConfirmation) {
                Button("Cancel".localized, role: .cancel) {}
                Button("Delete".localized, role: .destructive) {
                    viewModel.deleteFamily()
                }
            } message: {
                if viewModel.childMemberIds.isEmpty {
                    Text("Are you sure you want to delete this family? This will permanently remove the family and all its members. This action cannot be undone.".localized)
                } else {
                    // FR-63(a), family-teardown variant: the child outcome is stated
                    // explicitly — accounts stay protected and paused, and each child's
                    // data can be deleted from their row before (or reviewed after)
                    // the teardown. Per-child deletion at teardown time itself is
                    // deliberately NOT offered here (one dialog, N children).
                    Text("family.child.delete_family_children_message".localized)
                }
            }
            .modifier(FamilyChildManagementPresentations(viewModel: viewModel))
            .modifier(FamilyCaptainRolePresentation(viewModel: viewModel))
        }
    }
}

/// COPPA F-8 presentation layer, split out so `FamilySettings.body` stays inside the
/// type checker's budget. Sheets present through `item:` (identity preserved per member).
/// Deletion is two deliberate steps: the FR-63(a) removal choice (on `FamilySettings`,
/// shared with swipe-Remove) arms the FR-30 final confirmation presented here.
private struct FamilyChildManagementPresentations: ViewModifier {
    @ObservedObject var viewModel: FamilySettingsViewModel
    @Environment(\.dismiss) private var dismiss

    /// SRS L110: the age line of the member the correction dialog is about.
    private var correctionTargetAgeLine: Int? {
        viewModel.childCorrectionTarget.flatMap { viewModel.memberAgeLine(memberId: $0.memberUserId) }
    }

    func body(content: Content) -> some View {
        content
            // FR-2 set-true: consent capture before the callable is ever sent.
            .sheet(item: $viewModel.childConsentTarget) { target in
                FamilyChildConsentSheet(target: target, viewModel: viewModel)
            }
            // FR-29/FR-61: read-only review with the live inventory. An EX-member row
            // has no roster entry, but it is only reachable from the guarded-children
            // section — always a child — so the roster miss defaults to child.
            // FR-84 (F-41): the guardian mints the code here; the server re-runs the FR-62
            // ladder and the currently-consented check, so this presentation is not authority.
            .sheet(item: $viewModel.childDeviceTransferTarget) { target in
                DeviceTransferCodeSheet(
                    childUserId: target.memberUserId,
                    childDisplayName: target.displayName,
                    familyId: viewModel.familyId
                )
            }
            // Owner follow-up 2026-09-10 (FR-84): the hand-me-down case — the guardian is signed
            // in on the device that should become the child's. One confirmed tap mints and
            // redeems; the server allows a registered adult to redeem (owner ruling 2). The
            // screen dismisses once this device is the child's: the family it was showing
            // belongs to the adult who is no longer signed in here.
            .alert(
                "family.child.adopt_here.confirm_title".localized(viewModel.childAdoptHereTarget?.displayName ?? ""),
                isPresented: Binding(
                    get: { viewModel.childAdoptHereTarget != nil },
                    set: { if !$0 { viewModel.childAdoptHereTarget = nil } }
                ),
                presenting: viewModel.childAdoptHereTarget
            ) { target in
                // §3.1.1 item 26 (owner ruling 2026-10-06): with play still waiting to upload,
                // the same confirmation also warns, and its keep choice becomes "Wait for sync".
                // The move stays available — warn and allow, never block.
                if viewModel.adoptHereHasUnsyncedPlay {
                    Button("unsynced_play.wait_for_sync".localized, role: .cancel) {
                        Task { await viewModel.waitForSyncInsteadOfAdoptingHere() }
                    }
                    Button("family.child.adopt_here.confirm_button".localized(target.displayName), role: .destructive) {
                        viewModel.adoptChildOnThisDevice(target)
                    }
                } else {
                    Button("family.child.adopt_here.confirm_button".localized(target.displayName)) {
                        viewModel.adoptChildOnThisDevice(target)
                    }
                    Button("Cancel".localized, role: .cancel) {}
                }
            } message: { target in
                // The dirty variant drops "nothing about your account changes": with play
                // still queued, that is no longer true.
                if viewModel.adoptHereHasUnsyncedPlay {
                    Text("family.child.adopt_here.confirm_message_unsynced".localized(target.displayName)
                         + "\n\n" + "unsynced_play.message".localized)
                } else {
                    Text("family.child.adopt_here.confirm_message".localized(target.displayName))
                }
            }
            .onChange(of: viewModel.didAdoptChildHere) { _, done in
                if done { dismiss() }
            }
            .sheet(item: $viewModel.childPrivacyTarget) { target in
                FamilyChildPrivacyView(
                    target: target,
                    isChild: viewModel.isChildMember(memberId: target.memberUserId)
                        || !viewModel.members.contains(where: { $0.userId == target.memberUserId }),
                    loadConsentHistory: { childUserId in
                        try await viewModel.loadConsentHistory(childUserId: childUserId)
                    },
                    loadInventory: { childUserId in
                        try await viewModel.loadChildDataInventory(childUserId: childUserId)
                    }
                )
            }
            // FR-5: corrections only — the two enumerated reasons, with the
            // participation-ending paths signposted separately in the message.
            .confirmationDialog(
                "family.child.correction_dialog_title".localized,
                isPresented: Binding(
                    get: { viewModel.childCorrectionTarget != nil },
                    set: { if !$0 { viewModel.cancelCorrectChildStatus() } }
                ),
                titleVisibility: .visible
            ) {
                ForEach(ChildStatusCorrectionReason.allCases) { reason in
                    Button(reason.localizedTitle(ageLine: correctionTargetAgeLine)) {
                        viewModel.applyCorrection(reason: reason)
                    }
                }
                Button("Cancel".localized, role: .cancel) {
                    viewModel.cancelCorrectChildStatus()
                }
            } message: {
                Text(AgeLinePolicy.memberText(
                    "family.child.correction_dialog_message",
                    notKnownKey: "family.child.correction_dialog_message.not_known",
                    ageLine: correctionTargetAgeLine
                ))
            }
            // SRS L125 v2: "Set as a teen" (for a child: the correction's reason too).
            .sheet(item: $viewModel.teenSetTarget) { target in
                FamilySetTeenSheet(
                    target: target,
                    isChild: viewModel.teenSetTargetIsChild,
                    ageLine: viewModel.memberAgeLine(memberId: target.memberUserId),
                    reason: viewModel.teenSetReason,
                    adultYearMonth: viewModel.teenSetAdultYearMonth,
                    yearOptions: viewModel.teenAdultYearOptions,
                    canSave: viewModel.canConfirmSetAsTeen,
                    isSaving: viewModel.isSavingChildStatus,
                    onReasonChange: { viewModel.teenSetReason = $0 },
                    onAdultYearMonthChange: { viewModel.teenSetAdultYearMonth = $0 },
                    onCancel: { viewModel.cancelSetAsTeen() },
                    onSave: { viewModel.confirmSetAsTeen() }
                )
            }
            // SRS L125 v2: a teen's "Set as an adult": the two teen reasons only.
            .confirmationDialog(
                "family.age_group.set_adult".localized,
                isPresented: Binding(
                    get: { viewModel.teenAdultTarget != nil },
                    set: { if !$0 { viewModel.cancelTeenToAdult() } }
                ),
                titleVisibility: .visible
            ) {
                ForEach(TeenStatusCorrectionReason.allCases) { reason in
                    Button(reason.localizedTitle) {
                        viewModel.applyTeenToAdult(reason: reason)
                    }
                }
                Button("Cancel".localized, role: .cancel) {
                    viewModel.cancelTeenToAdult()
                }
            } message: {
                Text("family.teen.adult_dialog_message".localized)
            }
            .alert(
                viewModel.ageGroupSavedMessage ?? "",
                isPresented: Binding(
                    get: { viewModel.ageGroupSavedMessage != nil },
                    set: { if !$0 { viewModel.ageGroupSavedMessage = nil } }
                )
            ) {
                Button("OK".localized, role: .cancel) { viewModel.ageGroupSavedMessage = nil }
            }
            // FR-30 final confirm — the irreversible one, reached only through the
            // FR-63(a) removal choice (both entry surfaces). Buttons name their
            // outcomes (owner finding 2026-08-29): the cancel role keeps the child in
            // the family, because nothing has been requested yet.
            .alert(
                "family.child.remove_delete_final_title".localized,
                isPresented: Binding(
                    get: { viewModel.childDeletionFinalTarget != nil },
                    set: { if !$0 { viewModel.cancelChildDataDeletion() } }
                )
            ) {
                Button("family.child.remove_delete_keep_family".localized, role: .cancel) {
                    viewModel.cancelChildDataDeletion()
                }
                Button("family.child.remove_delete_permanently".localized, role: .destructive) {
                    viewModel.confirmChildDataDeletion()
                }
            } message: {
                Text("family.child.remove_delete_final_message".localized)
            }
    }
}

/// Per-member manage controls (creator/captain only). Rendered inline under the member
/// row so the action and its subject are never ambiguous.
struct FamilyChildManageControls: View {
    let target: FamilyChildMemberTarget
    let isChild: Bool
    let isBusy: Bool
    /// F-8 device testing (2026-08-15): the FR-30 deletion specifically, so its control
    /// can show its own progress feedback instead of just going silently unresponsive
    /// for however long the callable takes (`isBusy` already disables every control
    /// in this stack; this additionally drives the spinner on the one causing it).
    var isDeletingChildData: Bool = false
    let onMarkAsChild: (FamilyChildMemberTarget) -> Void
    let onCorrect: (FamilyChildMemberTarget) -> Void
    let onOpenPrivacy: (FamilyChildMemberTarget) -> Void
    let onRemove: (FamilyChildMemberTarget) -> Void
    /// FR-84 (F-41). Defaulted so the existing previews and any other call site keep
    /// compiling unchanged — the smallest diff that adds a control to this stack.
    var onTransferDevice: (FamilyChildMemberTarget) -> Void = { _ in }
    /// Owner follow-up 2026-09-10: this device becomes the child's, in one confirmed tap.
    var onAdoptHere: (FamilyChildMemberTarget) -> Void = { _ in }
    /// Spins this row's "Move to this device" control while its transfer runs.
    var isAdoptingHere: Bool = false
    /// SRS L110: this member's age line for the texts below; `nil` names both numbers.
    var ageLine: Int? = nil
    /// SRS L125 v2: the member is a teen (`members/{uid}.isTeen`; a child is never one).
    var isTeen: Bool = false
    /// SRS L125 v2: "Set as a teen" (child or adult) and a teen's "Set as an adult". A
    /// child's "Set as an adult" is today's correction (`onCorrect`).
    var onSetAsTeen: (FamilyChildMemberTarget) -> Void = { _ in }
    var onSetAsAdult: (FamilyChildMemberTarget) -> Void = { _ in }

    /// SRS L125 v2: the age-group controls, by present group, never offering it.
    private var ageGroupControls: [FamilyAgeGroupControl] {
        FamilyAgeGroupControlPolicy.controls(for: .of(isChild: isChild, isTeen: isTeen))
    }

    @ViewBuilder
    private func ageGroupControl(_ control: FamilyAgeGroupControl) -> some View {
        switch control {
        case .markAsChild:
            controlButton(
                title: AgeLinePolicy.memberText(
                    "family.child.manage_mark",
                    notKnownKey: "family.child.manage_mark.not_known",
                    ageLine: ageLine
                ),
                systemImage: "figure.child",
                hint: "family.child.manage_mark_hint".localized
            ) {
                onMarkAsChild(target)
            }
        case .setAsTeen:
            controlButton(
                title: "family.age_group.set_teen".localized,
                systemImage: "figure.walk",
                hint: "family.age_group.set_teen_hint".localized
            ) {
                onSetAsTeen(target)
            }
        case .setAsAdult:
            controlButton(
                title: "family.age_group.set_adult".localized,
                systemImage: "pencil.and.outline",
                hint: isChild
                    ? AgeLinePolicy.memberText(
                        "family.child.manage_clear_hint",
                        notKnownKey: "family.child.manage_clear_hint.not_known",
                        ageLine: ageLine
                    )
                    : "family.age_group.set_adult_teen_hint".localized
            ) {
                if isChild { onCorrect(target) } else { onSetAsAdult(target) }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isChild {
                controlButton(
                    title: "family.child.manage_privacy".localized,
                    systemImage: "lock.shield",
                    hint: "family.child.manage_privacy_hint".localized
                ) {
                    onOpenPrivacy(target)
                }
                ForEach(ageGroupControls, id: \.self) { control in
                    ageGroupControl(control)
                }
                // FR-84 (F-41): the account this child plays on has no credentials by
                // design, so a new phone would strand their XP, achievements and trip
                // history permanently. Placed with the other non-destructive controls,
                // deliberately above the removal one — moving a device is routine, and it
                // must not read as a step on the way to taking the account away.
                controlButton(
                    title: "family.child.manage_transfer".localized,
                    systemImage: "iphone.and.arrow.forward",
                    hint: "family.child.manage_transfer_hint".localized
                ) {
                    onTransferDevice(target)
                }
                // The hand-me-down case (owner 2026-09-10): the guardian is holding the device
                // that should become the child's. No code to read aloud, no sign-out, no
                // relaunch — one confirmed tap, and this device is theirs.
                controlButton(
                    title: "family.child.manage_adopt_here".localized,
                    systemImage: "arrow.down.to.line",
                    hint: "family.child.manage_adopt_here_hint".localized,
                    isBusy: isAdoptingHere,
                    busyTitle: "family.child.adopt_here.busy".localized
                ) {
                    onAdoptHere(target)
                }
                // FR-63(a): the FIRST step is the §312.6(a)(2) choice — this control
                // opens the same removal dialog as swipe-Remove (keep data / delete /
                // cancel), never a delete-only flow.
                controlButton(
                    title: "family.child.manage_remove".localized,
                    systemImage: "person.fill.xmark",
                    hint: "family.child.manage_remove_hint".localized,
                    isDestructive: true,
                    isBusy: isDeletingChildData,
                    busyTitle: "Deleting...".localized
                ) {
                    onRemove(target)
                }
            } else {
                ForEach(ageGroupControls, id: \.self) { control in
                    ageGroupControl(control)
                }
            }
        }
        .padding(.leading, 52)
        .padding(.bottom, 4)
        .disabled(isBusy)
    }

    private func controlButton(
        title: String,
        systemImage: String,
        hint: String,
        isDestructive: Bool = false,
        isBusy: Bool = false,
        busyTitle: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text(busyTitle ?? title)
                        .font(.system(.footnote, design: .rounded))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 13))
                        .accessibleDecorative()
                    Text(title)
                        .font(.system(.footnote, design: .rounded))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(isDestructive ? Color.red : Color.Theme.primaryBlue)
            .frame(minHeight: 44, alignment: .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibleButton(
            label: "\(isBusy ? (busyTitle ?? title) : title), \(target.displayName)",
            hint: hint
        )
    }
}

/// FR-61/FR-62: one past child the account is the recorded guardian for — review and
/// delete rights that survived the child's removal. Delete routes into the SAME
/// outcome-named final confirmation as the roster paths.
struct GuardedChildRowView: View {
    let row: GuardedChildSummary
    let isBusy: Bool
    let isDeleting: Bool
    let onOpenPrivacy: () -> Void
    let onDeleteData: () -> Void

    private static let endedDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.childUserName ?? "Member".localized)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Color.Theme.primaryBlue)
                Text(endedSubtitle)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            Button(action: onOpenPrivacy) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 13))
                        .accessibleDecorative()
                    Text("family.guardianship.review".localized)
                        .font(.system(.footnote, design: .rounded))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.Theme.primaryBlue)
                .frame(minHeight: 44, alignment: .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibleButton(
                label: "\("family.guardianship.review".localized), \(row.childUserName ?? "Member".localized)",
                hint: "family.guardianship.review_hint".localized
            )

            Button(action: onDeleteData) {
                HStack(spacing: 8) {
                    if isDeleting {
                        ProgressView().scaleEffect(0.8)
                        Text("Deleting...".localized)
                            .font(.system(.footnote, design: .rounded))
                    } else {
                        Image(systemName: "trash")
                            .font(.system(size: 13))
                            .accessibleDecorative()
                        Text("family.guardianship.delete_data".localized)
                            .font(.system(.footnote, design: .rounded))
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.red)
                .frame(minHeight: 44, alignment: .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibleButton(
                label: "\("family.guardianship.delete_data".localized), \(row.childUserName ?? "Member".localized)",
                hint: "family.guardianship.delete_data_hint".localized
            )
        }
        .padding(.vertical, 4)
    }

    private var endedSubtitle: String {
        if let endedAt = row.endedAt {
            return "family.guardianship.ended_subtitle".localized(
                Self.endedDateFormatter.string(from: endedAt)
            )
        }
        return "family.guardianship.not_in_family".localized
    }
}

/// FR-2 set-true consent sheet. The same `FamilyChildConsentBlock` the approval flow
/// uses, so the affirmation wording can never fork.
private struct FamilyChildConsentSheet: View {
    let target: FamilyChildMemberTarget
    @ObservedObject var viewModel: FamilySettingsViewModel

    var body: some View {
        NavigationStack {
            AppBackgroundView {
                List {
                    Section {
                        Text(AgeLinePolicy.memberText(
                            "family.child.set_sheet_subject",
                            notKnownKey: "family.child.set_sheet_subject.not_known",
                            ageLine: viewModel.memberAgeLine(memberId: target.memberUserId),
                            target.displayName
                        ))
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .listRowBackground(Color.Theme.cardBackground)

                    Section {
                        FamilyChildConsentBlock(
                            // Mark as a child: the member_flag card copy, and (owner ruling
                            // 2026-08-28) the turns-13 attestation is required here, since it
                            // is an existing member's only age-out source.
                            kind: .memberFlag,
                            memberAgeLine: viewModel.memberAgeLine(memberId: target.memberUserId),
                            draft: viewModel.childConsentDraft,
                            yearOptions: viewModel.expectedAgeOutYearOptions,
                            onConsentAcknowledgedChange: { viewModel.setChildConsentAcknowledged($0) },
                            onGuardianAffirmedChange: { viewModel.setChildGuardianAffirmed($0) },
                            onExpectedAgeOutYearMonthChange: { viewModel.setChildExpectedAgeOutYearMonth($0) }
                        )
                    }
                    .listRowBackground(Color.Theme.cardBackground)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("family.child.set_sheet_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel".localized) { viewModel.cancelMarkAsChild() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("family.child.set_confirm".localized) {
                        viewModel.confirmMarkAsChild()
                    }
                    .disabled(!viewModel.canConfirmMarkAsChild || viewModel.isSavingChildStatus)
                    .accessibleButton(
                        label: "family.child.set_confirm".localized,
                        hint: viewModel.canConfirmMarkAsChild
                            ? nil
                            : "family.child.approve_blocked_hint".localized
                    )
                }
            }
        }
    }
}

struct FamilyMemberSettingsRow: View {
    let member: FamilyMember
    let familyCreatorId: String?
    /// COPPA FR-20 projection (`families/{id}/members/{uid}.isChild`), passed in by the
    /// view model. The row never derives it.
    var isChild: Bool = false
    /// Owner ruling 2026-08-28: the member's email_plus consent is still awaiting the
    /// guardian's email confirmation (`consentPending` server projection).
    var isConsentPending: Bool = false
    /// SRS L125 v2: `members/{uid}.isTeen` (never with `isChild`), passed in by the view model.
    var isTeen: Bool = false
    @EnvironmentObject private var authService: FirebaseAuthService

    private var rolePresentation: FamilyMemberRolePresentation {
        FamilyMemberRolePresentation.make(
            role: member.roleEnum,
            memberUserId: member.userId,
            familyCreatorId: familyCreatorId,
            isChild: isChild
        )
    }

    private var currentUserId: String? {
        authService.currentUser?.firebaseUID ?? authService.currentUser?.id
    }

    private var isSelfMember: Bool {
        guard let user = member.user else {
            return member.userId == currentUserId
        }
        return UserDetailNavigation.isSelfProfile(user: user, currentUserId: currentUserId)
    }

    private func decoratedMemberName(for user: AppUser?) -> String {
        let raw = user?.displayName ?? "Member".localized
        guard user != nil else { return raw }
        return ParticipantDisplayName.decorated(raw, isCurrentUser: isSelfMember)
    }

    var body: some View {
        if let user = member.user {
            UserDetailNavigationLink(
                user: user,
                isSelfProfile: isSelfMember
            ) {
                settingsRowContent(user: user)
            }
            .padding(.vertical, 8)
            .accessibilityLabel(settingsMemberAccessibilityLabel)
        } else {
            settingsRowContent(user: nil)
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(settingsMemberAccessibilityLabel)
        }
    }

    private func settingsRowContent(user: AppUser?) -> some View {
        HStack {
            if let user {
                AvatarImageView(user: user, size: 40)
            } else {
                AvatarImageView(avatarId: nil, size: 40)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(decoratedMemberName(for: user))
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Color.Theme.primaryBlue)

                if let userName = user?.userName {
                    Text("@\(userName)")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }

                Text(rolePresentation.roleText)
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.7))

                if isConsentPending {
                    // FR-22 discipline: text, never a color-only cue.
                    Text("family.member.consent_pending_subtitle".localized)
                        .font(.system(.caption2, design: .rounded))
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            if isChild {
                FamilyChildBadge()
            } else if isTeen {
                FamilyTeenBadge()
            }

            if rolePresentation.showsCreatorBadge {
                FamilyCreatorBadge()
            }
        }
    }

    private var settingsMemberAccessibilityLabel: String {
        // FR-22: child status reaches VoiceOver as text, never as a color-only cue.
        var childSuffix = isChild
            ? ", \("family.child.a11y.badge".localized)"
            : isTeen ? ", \("family.teen.a11y.badge".localized)" : ""
        if isConsentPending {
            childSuffix += ", \("family.member.consent_pending_subtitle".localized)"
        }
        if let user = member.user {
            return "\(decoratedMemberName(for: user)), @\(user.userName), \(rolePresentation.accessibilityText)\(childSuffix)"
        }
        return "\("Member".localized), \(rolePresentation.accessibilityText)\(childSuffix)"
    }
}

#Preview("Family settings — creator") {
    FamilySettings(familyId: "test")
        .environmentObject(FirebaseAuthService())
}

#Preview("Family settings — member") {
    FamilySettings(familyId: "test")
        .environmentObject(FirebaseAuthService())
}

#Preview("Child manage controls — flagged child") {
    List {
        FamilyChildManageControls(
            target: FamilyChildMemberTarget(memberUserId: "child-1", displayName: "Sam"),
            isChild: true,
            isBusy: false,
            onMarkAsChild: { _ in },
            onCorrect: { _ in },
            onOpenPrivacy: { _ in },
            onRemove: { _ in }
        )
    }
}

#Preview("Child manage controls — deleting data") {
    List {
        FamilyChildManageControls(
            target: FamilyChildMemberTarget(memberUserId: "child-1", displayName: "Sam"),
            isChild: true,
            isBusy: true,
            isDeletingChildData: true,
            onMarkAsChild: { _ in },
            onCorrect: { _ in },
            onOpenPrivacy: { _ in },
            onRemove: { _ in }
        )
    }
}

#Preview("Child manage controls — not a child, dark") {
    List {
        FamilyChildManageControls(
            target: FamilyChildMemberTarget(memberUserId: "member-1", displayName: "Alex"),
            isChild: false,
            isBusy: false,
            onMarkAsChild: { _ in },
            onCorrect: { _ in },
            onOpenPrivacy: { _ in },
            onRemove: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Child manage controls — accessibility text size") {
    List {
        FamilyChildManageControls(
            target: FamilyChildMemberTarget(memberUserId: "child-1", displayName: "Sam"),
            isChild: true,
            isBusy: false,
            onMarkAsChild: { _ in },
            onCorrect: { _ in },
            onOpenPrivacy: { _ in },
            onRemove: { _ in }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility2)
}

#Preview("Age group controls — teen (SRS L125 v2)") {
    List {
        FamilyChildManageControls(
            target: FamilyChildMemberTarget(memberUserId: "teen-1", displayName: "Jo"),
            isChild: false,
            isBusy: false,
            onMarkAsChild: { _ in },
            onCorrect: { _ in },
            onOpenPrivacy: { _ in },
            onRemove: { _ in },
            isTeen: true
        )
    }
}

#Preview("Age group controls — adult, large text") {
    List {
        FamilyChildManageControls(
            target: FamilyChildMemberTarget(memberUserId: "adult-1", displayName: "Alex"),
            isChild: false,
            isBusy: false,
            onMarkAsChild: { _ in },
            onCorrect: { _ in },
            onOpenPrivacy: { _ in },
            onRemove: { _ in }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}
