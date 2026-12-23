//
//  FamilyDashboard.swift
//  LicensePlateApp
//
//  Created for Friends & Family MVP
//

import SwiftUI
import SwiftData

struct FamilyDashboard: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var authService: FirebaseAuthService
    @StateObject private var viewModel: FamilyDashboardViewModel
    @State private var showSettings = false
    @State private var showCreateFamilySheet = false

    /// SRS L126 (owner 2026-12-23, "Adults only"): no "Create New Family" for a teen.
    private var offersCreateFamily: Bool {
        FamilyCreationPolicy.offersCreateFamilyNow(
            userId: authService.currentUser?.firebaseUID ?? authService.currentUser?.id
        )
    }
    @State private var showJoinFamilySheet = false
    @State private var showAddMemberSheet = false
    @State private var showCreateShareCodeSheet = false
    @State private var showFamilyInvitesView = false
    @State private var showPendingApprovalsView = false
    
    init() {
        // Temporary authService, replaced in onAppear. It must be created INSIDE the
        // StateObject expression: SwiftUI evaluates that once per visit to this screen.
        // Created outside it, every rebuild of this view made a new service, and each new
        // service's Firebase sign-in listener caused the next rebuild (a full core of CPU).
        _viewModel = StateObject(wrappedValue: FamilyDashboardViewModel(
            familyRepository: .shared,
            userRepository: UserRepository.shared,
            authService: FirebaseAuthService()
        ))
    }
    
    var body: some View {
     //   NavigationStack {
            AppBackgroundView {
                if viewModel.isLoading && viewModel.family == nil {
                    ProgressView()
                } else if let family = viewModel.family {
                    List {
                        // Header
                        Section {
                            HStack(spacing: 16) {
                                FamilyInitialAvatarView(familyName: family.name, size: 56)
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(family.name)
                                        .font(.system(.title, design: .rounded))
                                        .fontWeight(.bold)
                                        .foregroundStyle(Color.Theme.primaryBlue)
                                    
                                    Text("Your family".localized)
                                        .font(.system(.subheadline, design: .rounded))
                                        .foregroundStyle(Color.Theme.softBrown)
                                }
                            }
                            .padding(.vertical, 8)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(family.name), \("Your family".localized)")
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                        
                        // Members
                        Section("Members".localized) {
                            ForEach(viewModel.members) { member in
                                FamilyMemberRow(
                                    member: member,
                                    familyCreatorId: family.creatorId,
                                    isChild: viewModel.isChildMember(memberId: member.userId),
                                    isTeen: viewModel.isTeenMember(memberId: member.userId)
                                )
                            }
                            
                            // Invite buttons for creators/captains
                            if viewModel.canManageFamily {
                                Button {
                                    showAddMemberSheet = true
                                } label: {
                                    HStack {
                                        Image(systemName: "person.badge.plus")
                                            .accessibleDecorative()
                                        Text("Invite a Family Member".localized)
                                    }
                                    .font(.system(.body, design: .rounded))
                                    .foregroundStyle(Color.Theme.primaryBlue)
                                }
                                .disabled(!authService.isOnline)
                                .accessibleButton(
                                    label: "Invite a Family Member".localized,
                                    hint: "family.a11y.opens_invite_member".localized
                                )
                                
                                Button {
                                    showCreateShareCodeSheet = true
                                } label: {
                                    HStack {
                                        Image(systemName: "qrcode")
                                            .accessibleDecorative()
                                        Text(viewModel.shareCodeButtonText)
                                    }
                                    .font(.system(.body, design: .rounded))
                                    .foregroundStyle(Color.Theme.primaryBlue)
                                }
                                .disabled(!authService.isOnline)
                                .accessibleButton(
                                    label: viewModel.shareCodeButtonText,
                                    hint: "family.a11y.opens_share_code".localized
                                )
                            }
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                        
                        // Pending Invites Section
                        if viewModel.pendingFamilyInvitesCount > 0 {
                            Section {
                                Button {
                                    showFamilyInvitesView = true
                                } label: {
                                    HStack {
                                        Image(systemName: "envelope.fill")
                                            .foregroundStyle(Color.Theme.primaryBlue)
                                            .accessibleDecorative()
                                        Text("Pending Invites".localized)
                                            .font(.system(.body, design: .rounded))
                                            .foregroundStyle(Color.Theme.primaryBlue)
                                        Spacer()
                                        BadgeView(count: viewModel.pendingFamilyInvitesCount)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .accessibleButton(
                                    label: "family.a11y.pending_invites".localized(viewModel.pendingFamilyInvitesCount),
                                    hint: "family.a11y.opens_pending_invites".localized
                                )
                            }
                            .listRowBackground(Color.Theme.cardBackground)
                        }

                        // Outgoing invites waiting for invitee response. E1c: the view model
                        // exposes these to the creator and captains only.
                        if !viewModel.outgoingPendingInvites.isEmpty {
                            Section("Waiting for response".localized) {
                                ForEach(viewModel.outgoingPendingInvites) { invite in
                                    FamilyOutgoingInviteRow(
                                        invite: invite,
                                        stamp: viewModel.identityStamp(for: invite)
                                    )
                                }
                            }
                            .listRowBackground(Color.Theme.cardBackground)
                        }
                        
                        // Pending Member Requests (for creators/captains)
                        if viewModel.canManageFamily && viewModel.pendingMemberRequestsCount > 0 {
                            Section("Pending Approvals".localized) {
                                ForEach(viewModel.pendingRequests) { request in
                                    PendingRequestRow(
                                        request: request,
                                        stamp: viewModel.identityStamp(for: request)
                                    )
                                }
                                
                                // Show badge count in section header if needed
                                if viewModel.pendingMemberRequestsCount > 0 {
                                    Text("%d requests pending".localized(viewModel.pendingMemberRequestsCount))
                                        .font(.system(.caption, design: .rounded))
                                        .foregroundStyle(Color.Theme.softBrown)
                                }
                            }
                            .listRowBackground(Color.Theme.cardBackground)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                } else {
                    // No active family — awaiting captain approval, or create/join options
                    let isAwaitingApproval = viewModel.awaitingApprovalInvite != nil
                    VStack(spacing: 24) {
                        Spacer()
                        
                        VStack(spacing: 12) {
                            Image(systemName: isAwaitingApproval ? "hourglass.circle.fill" : "house.fill")
                                .font(.system(size: 60))
                                .foregroundStyle(Color.Theme.primaryBlue.opacity(0.6))
                                .accessibleDecorative()
                            
                            if let invite = viewModel.awaitingApprovalInvite {
                                let familyName: String? = {
                                    let name = invite.familyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                    return name.isEmpty ? nil : name
                                }()
                                Text(
                                    familyName.map { "family.awaiting_approval.title".localized($0) }
                                        ?? "Family".localized
                                )
                                    .font(.system(.title2, design: .rounded))
                                    .fontWeight(.bold)
                                    .foregroundStyle(Color.Theme.primaryBlue)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                                    .padding(.bottom, 15)
                                
                                Text(
                                    familyName.map { "family.awaiting_approval.request".localized($0) }
                                        ?? "family.awaiting_approval.request_generic".localized
                                )
                                    .font(.system(.body, design: .rounded))
                                    .foregroundStyle(Color.Theme.softBrown)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                                
                                Text("Waiting for Captain approval".localized)
                                    .font(.system(.subheadline, design: .rounded))
                                    .foregroundStyle(Color.Theme.softBrown.opacity(0.9))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                                    .padding(.bottom, 35)
                            } else {
                                Text("No active family".localized)
                                    .font(.system(.title2, design: .rounded))
                                    .fontWeight(.bold)
                                    .foregroundStyle(Color.Theme.primaryBlue)
                                
                                Text(
                                    offersCreateFamily
                                        ? "Create a new family or join an existing one".localized
                                        : "family.teen.create_not_offered".localized
                                )
                                    .font(.system(.body, design: .rounded))
                                    .foregroundStyle(Color.Theme.softBrown)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            isAwaitingApproval
                                ? {
                                    let name = viewModel.awaitingApprovalInvite?.familyName?
                                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                    return name.isEmpty
                                        ? "family.a11y.awaiting_approval_generic".localized
                                        : "family.a11y.awaiting_approval".localized(name)
                                }()
                                : (offersCreateFamily
                                    ? "family.a11y.empty_state".localized
                                    : "\("No active family".localized). \("family.teen.create_not_offered".localized)")
                        )
                        
                        VStack(spacing: 16) {
                            // SRS L126 ("Adults only"): a teen can join a family, not create one.
                            if offersCreateFamily {
                            Button {
                                showCreateFamilySheet = true
                            } label: {
                                HStack {
                                    Image(systemName: "plus.circle.fill")
                                        .accessibleDecorative()
                                    Text("Create New Family".localized)
                                }
                                .font(.system(.body, design: .rounded))
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.Theme.primaryBlue.opacity(isAwaitingApproval ? 0.45 : 1))
                                .foregroundColor(.white)
                                .cornerRadius(12)
                            }
                            .disabled(!authService.isOnline || isAwaitingApproval)
                            .accessibleButton(
                                label: "family.a11y.create_family".localized,
                                hint: isAwaitingApproval
                                    ? "family.a11y.awaiting_approval_actions_disabled".localized
                                    : nil
                            )
                            }
                            
                            Button {
                                showJoinFamilySheet = true
                            } label: {
                                HStack {
                                    Image(systemName: "person.2.badge.plus")
                                        .accessibleDecorative()
                                    Text("Join Family".localized)
                                }
                                .font(.system(.body, design: .rounded))
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.Theme.cardBackground)
                                .foregroundColor(
                                    Color.Theme.primaryBlue.opacity(isAwaitingApproval ? 0.45 : 1)
                                )
                                .cornerRadius(12)
                            }
                            .disabled(!authService.isOnline || isAwaitingApproval)
                            .accessibleButton(
                                label: "family.a11y.join_family".localized,
                                hint: isAwaitingApproval
                                    ? "family.a11y.awaiting_approval_actions_disabled".localized
                                    : nil
                            )
                        }
                        .padding(.horizontal, 32)
                        
                        if isAwaitingApproval {
                            Text("family.awaiting_approval.actions_locked".localized)
                                .font(.system(.caption, design: .rounded))
                                .foregroundStyle(Color.Theme.softBrown)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        } else if !authService.isOnline {
                            Text("Requires network connection".localized)
                                .font(.system(.caption, design: .rounded))
                                .foregroundStyle(Color.Theme.softBrown)
                                .padding(.top, 8)
                        }
                        
                        Spacer()
                    }
                    // SRS L126 (2026-12-23): at the largest text sizes the sentence was cut.
                    .modifier(ScrollsWhenTallerThanScreen())
                    .sheet(isPresented: $showCreateFamilySheet) {
                        CreateFamilySheet()
                            .environmentObject(authService)
                            .onDisappear {
                                // Reload data after creating family
                                viewModel.loadData()
                            }
                    }
                    .sheet(isPresented: $showJoinFamilySheet) {
                        JoinFamilySheet()
                            .environmentObject(authService)
                            .onDisappear {
                                // Reload data after joining family
                                viewModel.loadData()
                            }
                    }
                }
            }
            .navigationTitle("Family".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if viewModel.pendingFamilyInvitesCount > 0 {
                        Button {
                            showFamilyInvitesView = true
                        } label: {
                            Image(systemName: "envelope.fill")
                                .foregroundStyle(Color.Theme.primaryBlue)
                                .badge(viewModel.pendingFamilyInvitesCount)
                        }
                        .accessibleButton(
                            label: "family.a11y.pending_invites".localized(viewModel.pendingFamilyInvitesCount),
                            hint: "family.a11y.opens_pending_invites".localized
                        )
                    }
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        if viewModel.family != nil {
                            Button {
                                showSettings = true
                            } label: {
                                Image(systemName: "gearshape")
                                    .foregroundStyle(Color.Theme.primaryBlue)
                            }
                            .accessibleButton(
                                label: "Family Settings".localized,
                                hint: viewModel.canManageFamily
                                    ? "family.a11y.opens_settings".localized
                                    : "family.a11y.opens_settings_member".localized
                            )
                        }
                        if viewModel.canManageFamily, viewModel.pendingMemberRequestsCount > 0 {
                            Button {
                                showPendingApprovalsView = true
                            } label: {
                                Image(systemName: "person.badge.clock")
                                    .foregroundStyle(Color.Theme.primaryBlue)
                            }
                            .badge(viewModel.pendingMemberRequestsCount)
                            .accessibleButton(
                                label: "family.a11y.pending_approvals".localized(viewModel.pendingMemberRequestsCount),
                                hint: "family.a11y.opens_pending_approvals".localized
                            )
                        }
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                if let family = viewModel.family {
                    FamilySettings(familyId: family.familyId)
                        .environmentObject(authService)
                }
            }
            .sheet(isPresented: $showAddMemberSheet) {
                if let family = viewModel.family {
                    AddFamilyMemberSheet(familyId: family.familyId)
                        .environmentObject(authService)
                        .onDisappear {
                            // Reload data after inviting member
                            viewModel.loadData()
                        }
                }
            }
            .sheet(isPresented: $showCreateShareCodeSheet) {
                if let family = viewModel.family {
                    CreateFamilyShareCodeSheet(
                        familyId: family.familyId,
                        existingShareCode: viewModel.activeShareCode
                    )
                    .environmentObject(authService)
                    .onDisappear {
                        // Reload active share code after sheet closes (in case a new one was created or refreshed)
                        if let familyId = viewModel.family?.familyId {
                            Task {
                                await viewModel.loadActiveShareCode(familyId: familyId)
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showFamilyInvitesView) {
                FamilyInvitesView()
                    .environmentObject(authService)
                    .onDisappear {
                        // Reload data after responding to invites
                        viewModel.loadData()
                    }
            }
            .sheet(isPresented: $showPendingApprovalsView) {
                if let family = viewModel.family {
                    FamilyPendingApprovals(familyId: family.familyId)
                        .environmentObject(authService)
                        .onDisappear {
                            // Reload data after responding to approvals
                            viewModel.loadData()
                            // Device pass 2026-08-17: dismissing a sheet does NOT re-fire the
                            // dashboard's `.onAppear`, so the wave-3b identity refresh never
                            // ran on the post-approval path — the newly admitted child's row
                            // rendered from the cache-first `AppUser` the pending phase had
                            // already stored, and their avatar appeared only after navigating
                            // away and back. At this instant the dashboard's own
                            // `pendingRequests` has not been reloaded yet, so the union this
                            // refreshes still contains the just-approved child: one forced
                            // read covers exactly the member whose user doc only now became
                            // readable. Same call/ordering shape as `onAppear`.
                            viewModel.refreshMemberIdentitiesIfNeeded()
                        }
                }
            }
            .onAppear {
                // Update ViewModel with the correct authService from environment
                viewModel.setAuthService(authService)
                viewModel.setModelContext(modelContext)
                viewModel.onAppear()
                // Owner (2026-08-16): roster hydration only fetches a member's user doc
                // once per session and caches it — this forces a fresh read so avatar/
                // username edits made elsewhere stop being stuck on the old copy.
                viewModel.refreshMemberIdentitiesIfNeeded()
                DeferredProfileSetupStore.shared.markTouched(.family, source: "settings")
            }
       // }
    }
}

struct FamilyMemberRow: View {
    let member: FamilyMember
    let familyCreatorId: String?
    /// COPPA FR-20: read-only `members/{uid}.isChild` projection supplied by the view
    /// model. The dashboard shows the badge only — every manage control lives in
    /// Family Settings behind the creator/captain gate.
    var isChild: Bool = false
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

    /// FR-22: status reaches VoiceOver as text, never as a color-only cue.
    private var childAccessibilitySuffix: String {
        isChild
            ? ", \("family.child.a11y.badge".localized)"
            : isTeen ? ", \("family.teen.a11y.badge".localized)" : ""
    }

    var body: some View {
        if let user = member.user {
            let isSelf = UserDetailNavigation.isSelfProfile(
                user: user,
                currentUserId: currentUserId
            )
            let decoratedName = ParticipantDisplayName.decorated(
                user.displayName,
                isCurrentUser: isSelf
            )
            UserDetailNavigationLink(
                user: user,
                isSelfProfile: isSelf
            ) {
                HStack(spacing: 8) {
                    UserIdentityRowView(
                        user: user,
                        subtitle: rolePresentation.roleText,
                        avatarSize: 50,
                        isCurrentUser: isSelf
                    )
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
            .accessibilityLabel(
                "\(decoratedName), @\(user.userName), \(rolePresentation.accessibilityText)\(childAccessibilitySuffix)"
            )
        } else {
            HStack {
                AvatarImageView(avatarId: nil, size: 50)
                    .accessibleDecorative()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Member".localized)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    Text(rolePresentation.roleText)
                        .font(.system(.caption2, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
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
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "\("Member".localized), \(rolePresentation.accessibilityText)\(childAccessibilitySuffix)"
            )
        }
    }
}

private struct FamilyOutgoingInviteRow: View {
    let invite: Invite
    /// FR-86 stamp for the INVITEE, read off the invite doc itself (server-stamped at
    /// creation) — the only identity source that can succeed for a child invitee, since
    /// FR-12 rightly denies this device the `users/{uid}` read `resolveUserIfNeeded`
    /// attempts below. `nil` keeps the "Pending User" + placeholder fallback.
    var stamp: PendingIdentityStamp?
    @State private var resolvedUser: AppUser?

    private var displayUser: AppUser? {
        resolvedUser
    }

    private var stampedDisplayName: String? { stamp?.userName }

    private var stampedAvatarId: String? { stamp?.avatarId }

    private var inviteeUserId: String? {
        invite.toUserId
    }

    var body: some View {
        Group {
            if let user = displayUser {
                UserDetailNavigationLink(user: user) {
                    UserIdentityRowView(
                        user: user,
                        subtitle: "Waiting for response".localized,
                        avatarSize: 50
                    )
                }
                .accessibilityLabel(outgoingInviteAccessibilityLabel)
            } else {
                HStack {
                    // Unknown/absent id falls back to the standard placeholder icon —
                    // same catalog lookup roster rows use (AvatarImageView(avatarId:)).
                    AvatarImageView(avatarId: stampedAvatarId, size: 50)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stampedDisplayName ?? "Pending User".localized)
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.Theme.primaryBlue)

                        Text("Waiting for response".localized)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                    Spacer()
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(outgoingInviteAccessibilityLabel)
            }
        }
        .task(id: inviteeUserId) {
            await resolveUserIfNeeded()
        }
    }

    private var outgoingInviteAccessibilityLabel: String {
        if let user = displayUser {
            return "family.a11y.outgoing_invite".localized(user.displayName, user.userName)
        }
        // Stamped child invitee (FR-86): name the invitee even though their user doc is
        // unreadable. A real format key, not concatenation, so VoiceOver keeps the
        // "outgoing family invite" framing its sibling branches announce, per locale.
        if let name = stampedDisplayName {
            return "family.a11y.outgoing_invite_stamped".localized(name)
        }
        return "family.a11y.outgoing_invite_unknown".localized
    }

    private func resolveUserIfNeeded() async {
        guard let inviteeUserId else { return }
        do {
            if let fetched = try await UserRepository.shared.getUser(userId: inviteeUserId) {
                await MainActor.run {
                    self.resolvedUser = fetched
                }
            }
        } catch {
            #if DEBUG
            print("⚠️ FamilyOutgoingInviteRow failed to resolve user \(inviteeUserId): \(error.localizedDescription)")
            #endif
        }
    }
}

struct PendingRequestRow: View {
    let request: PendingJoinRequest
    /// FR-86: identity stamped onto the pending doc at creation (server agent), so two
    /// pending children are distinguishable before — or even without — a live user-doc
    /// resolve (FR-12 denies a peer read of a non-family child's doc, so `displayUser`
    /// can stay nil forever for a flagged child). Supplied by the view model from the
    /// repository's parsed projection; `nil` on unstamped rows, which keeps the generic
    /// placeholder fallback below.
    ///
    /// Device pass 2026-08-17: this used to be read off the request itself, where it lived
    /// as a `@Transient` — and a transient is nil on every row that comes back out of
    /// SwiftData, which is every row the list renders. A captain who reinstalled saw
    /// "Pending User" for a child whose name the server had stamped.
    var stamp: PendingIdentityStamp?
    @State private var resolvedUser: AppUser?

    private var displayUser: AppUser? {
        request.user ?? resolvedUser
    }

    private var stampedDisplayName: String? { stamp?.userName }

    private var stampedAvatarId: String? { stamp?.avatarId }

    var body: some View {
        Group {
            if let user = displayUser {
                UserDetailNavigationLink(user: user) {
                    UserIdentityRowView(
                        user: user,
                        subtitle: "Pending".localized,
                        avatarSize: 50
                    )
                }
                .accessibilityLabel(pendingRequestAccessibilityLabel)
            } else {
                HStack {
                    // Unknown/absent id falls back to the standard placeholder icon —
                    // same catalog lookup roster rows use (AvatarImageView(avatarId:)).
                    AvatarImageView(avatarId: stampedAvatarId, size: 50)
                    VStack(alignment: .leading) {
                        Text(stampedDisplayName ?? "Pending User".localized)
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.Theme.primaryBlue)

                        Text("Waiting for approval".localized)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                    Spacer()
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(pendingRequestAccessibilityLabel)
            }
        }
        .task(id: request.userId) {
            await resolveUserIfNeeded()
        }
    }

    private var pendingRequestAccessibilityLabel: String {
        if let user = displayUser {
            return "\(user.displayName), @\(user.userName), \("Pending".localized)"
        }
        if let name = stampedDisplayName {
            return "\(name), \("Pending".localized)"
        }
        return "Pending User".localized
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
            print("⚠️ PendingRequestRow failed to resolve user \(request.userId): \(error.localizedDescription)")
            #endif
        }
    }
}

/// SRS L126 (2026-12-23): the "No active family" state is a centred stack that did not
/// scroll, so at the largest text sizes its sentence ended in "…". The same pattern as
/// `OnboardingWelcomeView`: the stack keeps at least the screen's height, so it stays
/// centred, and it scrolls only when it is taller than the screen.
private struct ScrollsWhenTallerThanScreen: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

#Preview {
    FamilyDashboard()
        .environmentObject(FirebaseAuthService())
        .modelContainer(for: [Family.self, FamilyMember.self], inMemory: true)
}

#Preview("No family — largest text size") {
    FamilyDashboard()
        .environmentObject(FirebaseAuthService())
        .modelContainer(for: [Family.self, FamilyMember.self], inMemory: true)
        .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Member rows — child and teen badges") {
    List {
        FamilyMemberRow(member: FamilyMember(familyId: "f", userId: "c", role: .scout), familyCreatorId: nil, isChild: true)
        FamilyMemberRow(member: FamilyMember(familyId: "f", userId: "t", role: .scout), familyCreatorId: nil, isTeen: true)
        FamilyMemberRow(member: FamilyMember(familyId: "f", userId: "a", role: .creator), familyCreatorId: "a")
    }
    .environmentObject(FirebaseAuthService())
}

#Preview("Member rows — dark, accessibility size") {
    List {
        FamilyMemberRow(member: FamilyMember(familyId: "f", userId: "t", role: .scout), familyCreatorId: nil, isTeen: true)
    }
    .environmentObject(FirebaseAuthService())
    .preferredColorScheme(.dark)
    .environment(\.dynamicTypeSize, .accessibility2)
}

