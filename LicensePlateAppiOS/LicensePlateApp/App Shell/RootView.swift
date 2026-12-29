//
//  RootView.swift
//  LicensePlateApp
//
//  Created for Onboarding flow
//

import SwiftUI
import SwiftData

/// Root view that orchestrates Splash → Force Update / Quick Start / Legacy Onboarding → Main App flow
struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject var authService: FirebaseAuthService
    @ObservedObject private var deepLinkHandler = DeepLinkHandler.shared
    @StateObject private var appCoordinator = AppCoordinator()
    @StateObject private var onboardingCoordinator = OnboardingCoordinator()
    @ObservedObject private var remoteConfig = RemoteConfigService.shared
    @ObservedObject private var appUpdateGate = AppUpdateGateService.shared

    @AppStorage("boundariesLoaded") private var boundariesLoaded = false
    @State private var showSoftUpdateSheet = false
    /// COPPA F-30 (FR-74(b′) / OD-9(ii)): the session-start age ask, LATCHED.
    ///
    /// Decided exactly once, in `leaveSplashWhenReady`, and never re-derived — that is
    /// what keeps D-17's no-mid-session-prompt rule intact. A hard sign-out or account
    /// deletion mid-session ends the epoch answer, but the reborn guest stays a restricted
    /// local guest for the rest of that session (option B) rather than having the age
    /// screen appear under their hands; the next launch is where the ask happens.
    @State private var requiresSessionStartAgeAsk = false

    private var deepLinkSheetBinding: Binding<DeepLinkDestination?> {
        Binding(
            get: {
                guard appCoordinator.rootView == .main,
                      // FR-74(b′): nothing interactive may render over an unanswered age
                      // screen — a deep-linked family surface least of all.
                      !requiresSessionStartAgeAsk,
                      authService.currentUser != nil else {
                    return nil
                }
                // Trip session opens via MainCoordinator and start-trip opens ContentView's
                // Create Trip sheet — neither is a RootView sheet.
                guard let destination = deepLinkHandler.destination,
                      destination.presentsAsRootSheet else {
                    return nil
                }
                return destination
            },
            set: { deepLinkHandler.destination = $0 }
        )
    }

    var body: some View {
        Group {
            switch appCoordinator.rootView {
            case .splash:
                SplashScreenView()
                    .transition(.opacity)
            case .forceUpdate:
                ForceUpdateView(mode: .hard, gate: appUpdateGate)
                    .transition(.opacity)
            case .quickStart:
                OnboardingContainerBackground {
                    QuickSoloStartView(appCoordinator: appCoordinator)
                }
                .transition(.opacity)
            case .legacyOnboarding:
                OnboardingContainerView(
                    coordinator: onboardingCoordinator,
                    appCoordinator: appCoordinator
                )
                .transition(.opacity)
            case .main:
                if requiresSessionStartAgeAsk {
                    // COPPA F-30 (FR-74(b′) / OD-9(ii)): a post-sign-out rebirth with
                    // genuinely no information is asked BEFORE the first interactive
                    // frame — "a session must never reach gameplay UI age-unasked".
                    // Rendering only; the decision was made by
                    // `AgeGateSessionStartPolicy` at the splash transition.
                    OnboardingContainerBackground {
                        AgeGateView(source: .launch) {
                            requiresSessionStartAgeAsk = false
                            Task { @MainActor in
                                // Same post-answer step the quick-start gate runs: an
                                // adult answer provisions the deferred guest; an under-13
                                // answer provisions nothing (FR-60 local-first).
                                await authService.completeDeferredGuestProvisioningIfNeeded()
                            }
                        }
                    }
                    .transition(.opacity)
                } else {
                    ContentView(appCoordinator: appCoordinator)
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: appCoordinator.rootView)
        // A start-trip link pending while quick start / onboarding is on screen is dropped
        // (`DeepLinkHandler.dropsPendingStartTrip`); otherwise it waits for ContentView.
        .onChange(of: appCoordinator.rootView) { _, newRootView in
            deepLinkHandler.dropPendingStartTripIfNeeded(rootView: newRootView)
        }
        .onChange(of: deepLinkHandler.destination) { _, _ in
            deepLinkHandler.dropPendingStartTripIfNeeded(rootView: appCoordinator.rootView)
        }
        .onChange(of: authService.currentUser?.firebaseUID ?? authService.currentUser?.id) { _, newUserId in
            // 2026-12-10: the launch pass below named the current player to the entitlement
            // rule only once. A guest who became an Anonymous Account later in the same run
            // (first run, or after a delete or sign-out) was then read as "somebody else with
            // a server id" and got the sign-up avatars and licence styles until a restart.
            EntitlementService.shared.setCurrentUserId(newUserId)
            AppBackgroundStore.shared.setActiveUser(newUserId)
            ReturnStreakService.shared.setActiveUserId(newUserId)
            ReturnStreakReminderService.shared.cancelReminder(reason: "user_changed")
            TripActivityEventRecordingService.shared.setProgressionAppendObserver(nil)
            UserProgressionRepository.shared.stopListening()
            XpGrantRemoteRepository.shared.stopListening()
            UserProgressionService.shared.resetForSignOut()
            XpGrantReconcileService.shared.resetForSignOut()
            AchievementUnlockCelebrationService.shared.resetForSignOut()
            XpGainToastService.shared.resetForSignOut()
            // §3.1.1 item 7 (2026-08-28): `firebaseUID ?? id` re-derives a RETIRED uid on
            // every launch after a detach (the teardown leaves it on `id` so local rows
            // resolve). Local-scoped services above may keep it; cloud channels never.
            let cloudUserId = DetachedIdentityDetectionPolicy.cloudChannelUserId(newUserId) {
                AgeGateStore.shared.isIdentityDetached($0)
            }
            if let cloudUserId, !cloudUserId.isEmpty {
                FriendshipRepository.shared.startListening(userId: cloudUserId)
                InviteRepository.shared.startListening(userId: cloudUserId)
                SocialInboxBadgeService.shared.bind(
                    userId: cloudUserId,
                    activeFamilyId: authService.currentUser?.activeFamilyId
                )
                UserProgressionRepository.shared.startListening(userId: cloudUserId)
                XpGrantRemoteRepository.shared.startListening(userId: cloudUserId)
                TripActivityEventRecordingService.shared.setProgressionAppendObserver(ProgressionAppendObserverChain.shared)
                Task {
                    await FirebaseMessagingService.shared.refreshAndPersistTokenIfPossible()
                }
                if authService.isOnline {
                    Task {
                        _ = await XpGrantReconcileService.shared.reconcileIfNeeded(
                            userId: cloudUserId,
                            isOnline: authService.isOnline
                        )
                    }
                }
            } else {
                FriendshipRepository.shared.stopListening()
                InviteRepository.shared.stopListening()
                SocialInboxBadgeService.shared.bind(userId: nil, activeFamilyId: nil)
            }
            // SRS L99: play queued before this uid existed (a guest whose account was just made)
            // goes up now when the device reads online, not at the next foreground or find.
            // Offline, the reachability-edge flush sends it when the connection returns.
            let firebaseUid = authService.currentUser?.firebaseUID
            if GameplaySyncOnSignInPolicy.flushesQueueWhenIdentityChanges(
                firebaseUid: firebaseUid,
                isOnline: authService.isOnline,
                isIdentityDetached: firebaseUid.map { AgeGateStore.shared.isIdentityDetached($0) } ?? false
            ) {
                Task { await SyncCoordinator.shared.processPendingSyncItems() }
            }
            if let user = authService.currentUser {
                AchievementUnlockCelebrationService.shared.configure(user: user)
            }
            XpGainToastService.shared.configure(userId: newUserId)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background, !appCoordinator.hasSeenOnboarding {
                let variant = FirstSessionState.shared.activeFlowVariant ?? .quickSolo
                FirstSessionAnalyticsService.shared.recordOnboardingAbandoned(flowVariant: variant)
            }
            guard newPhase == .active else { return }
            // §3.1.2 step-4 follow-up (owner device pass 2026-08-27): admission can
            // complete out-of-band (guardian confirms from a mail client on this same
            // phone), so a foreground return re-arms the family listeners and recounts —
            // the repository listener may have been torn down while the pending row's
            // status changed underneath a stale surface.
            SocialInboxBadgeService.shared.reassertBoundFamilyListening()
            // Item 39 (R3): notifications may have been turned on in iOS Settings meanwhile.
            Task { await FirebaseMessagingService.shared.registerAgainIfNotificationsAllowed(after: .returnedToForeground) }
            if authService.isOnline {
                Task { await SyncCoordinator.shared.processPendingSyncItems() }
            } else {
                GameplaySyncDiagnostics.log("flush.skip reason=offline trigger=foreground")
            }
            if let user = authService.currentUser {
                let entitlement = EntitlementService.shared.entitlementState(for: user)
                let userId = user.firebaseUID ?? user.id
                Task {
                    await AchievementUnlockSyncService.shared.retryPendingIfNeeded(
                        user: user,
                        entitlement: entitlement
                    )
                    if !userId.isEmpty {
                        await ReturnStreakDailyXpClaimService.shared.sendPending(userId: userId)
                        await TripRecapShareService.shared.sendPending(userId: userId)
                    }
                }
            }
        }
        .task {
            let splashStartedAt = Date()
            await remoteConfig.fetchAndActivate()
            appUpdateGate.refresh(remoteConfig: remoteConfig)

            // SRS §3.1.1 item 5 (2026-08-27): this wiring MUST precede `initializeAuthState`,
            // and the order is load-bearing. The bootstrap's restore path ends in
            // `updateLoginTracking()`, whose unconsented-child hold asks
            // `ChildRestrictedModeService` — and an unconfigured service answers through
            // default providers that know no uid and no server flag, i.e. "not a child".
            // On a reinstall every device-local child marker (age answer, ratchet,
            // ChildSignalCache) is gone while the Keychain still restores the child's uid,
            // so that blind first answer was the WHOLE hold — and the launch's
            // login-timestamp write landed on an unconsented child's users/{uid}.
            // `configure` only stores closures (evaluated at call time, so `currentUser`
            // being nil HERE is fine), and the hydrate inside `initializeAuthState` ingests
            // the server child flag before the tracking write runs — wired first, the hold
            // sees it.
            ChildRestrictedModeService.shared.configure(
                currentUserIdProvider: { authService.currentUser?.firebaseUID },
                activeFamilyIdProvider: { authService.currentUser?.activeFamilyId },
                // Server-resolved child truth: keeps the restriction classified from
                // `users/{uid}` even after a manager correction wiped the device's
                // age-gate markers (correct → re-grant → remove) or on a device that
                // never ran the gate for this account.
                resolvedIsChildAccountProvider: { UserRepository.shared.isChildAccount(for: $0) },
                // FR-88: server truth for "a family is deciding about me". Tri-state, and
                // the nil case matters — an unanswered projection keeps the device's
                // optimistic redemption flag in charge instead of retiring it.
                serverPendingFamilyRequestProvider: {
                    UserRepository.shared.hasPendingFamilyRequest(for: $0)
                }
            )

            await authService.initializeAuthState(modelContext: modelContext)
            FriendshipRepository.shared.setModelContext(modelContext)
            InviteRepository.shared.setModelContext(modelContext)
            FamilyRepository.shared.setModelContext(modelContext)
            UserRepository.shared.setModelContext(modelContext)
            TripSessionRepository.shared.setModelContext(modelContext)
            GameInstanceRepository.shared.setModelContext(modelContext)
            TravelLogRepository.shared.setModelContext(modelContext)
            TripActivityEventRepository.shared.setModelContext(modelContext)
            XpLedgerRepository.shared.setModelContext(modelContext)
            DiscoveryResolutionRepository.shared.setModelContext(modelContext)
            SyncQueueRepository.shared.setModelContext(modelContext)
            try? SyncQueueRepository.shared.resetStuckInProgressSyncItemsToPending()
            TripInviteRepository.shared.setModelContext(modelContext)
            PendingTripLeaveRepository.shared.setModelContext(modelContext)
            UserLifetimeStatsRepository.shared.setModelContext(modelContext)
            UserAchievementRepository.shared.setModelContext(modelContext)
            TripRoutePointRepository.shared.setModelContext(modelContext)
            PublicLifetimeStatsRepository.shared.setModelContext(modelContext)
            FamilyMemberUserIdsRepository.shared.setModelContext(modelContext)
            FriendUserIdsRepository.shared.setModelContext(modelContext)
            LocalPlayIdentityRepository.shared.setModelContext(modelContext)
            EntitlementService.shared.setModelContext(modelContext)
            // FR-105 (F-65): local route-point retention, once per launch, after the trip and
            // route repositories are bound. Enqueued rather than run inline so it never holds
            // up the rest of launch; a fixed two lookups when nothing is past the window.
            Task { @MainActor in LocalRouteRetentionService.shared.pruneExpiredRoutePoints() }
            LifetimeStatsCoordinator.shared.authService = authService
            let syncCoordinator = SyncCoordinator.shared
            syncCoordinator.setUserSyncExecutor(UserSyncExecutor(authService: authService, userRepository: UserRepository.shared))
            syncCoordinator.setGameplaySyncOnlineProvider { authService.isOnline }
            // F-6 (FR-28): unconsented-child restriction — gameplay uploads hold until
            // family admission; the restriction is keyed to the declared identity.
            // F-18 (FR-60(a)): the uid provider above is deliberately `firebaseUID` ONLY —
            // not the `?? id` fallback used elsewhere for the play identity. An under-13
            // player has no uid for the whole time they play locally, and feeding the local
            // UUID in would send `childSessionState` down its signed-in branch, where the
            // UUID matches no declared/pending uid and no server flag, and the session
            // classifies `.notChild`. That would take away the FR-28 banner — the child's
            // only route to share-code entry — from exactly the population it exists for.
            // A nil uid instead reaches the pre-uid provisional branch, which reads the
            // epoch's under-13 answer and correctly returns `.unconsentedChild`.
            //
            // The `ChildRestrictedModeService.configure(...)` call itself moved ABOVE
            // `initializeAuthState` (SRS §3.1.1 item 5) — see the comment there.
            syncCoordinator.setGameplayCloudSyncHoldProvider {
                ChildRestrictedModeService.shared.isGameplayCloudSyncPaused
            }
            // F-8 fix: the consent edge (activeFamilyId nil ⇄ set) drives the queue
            // resume and the awaiting-approval invite bookkeeping.
            FamilyMembershipTransitionService.shared.configure(
                dependencies: .live(
                    currentUserIdProvider: {
                        authService.currentUser?.firebaseUID ?? authService.currentUser?.id
                    }
                )
            )
            // FR-28 consent resume + durable recovery need the signed-in identity, which
            // lives here. Identity only — the repository reads stay in the service layer.
            ConsentRecoverySupport.contextProvider = {
                guard let user = authService.currentUser else { return nil }
                return ConsentRecoverySupport.Context(
                    user: user,
                    userId: user.firebaseUID ?? user.id,
                    isOnline: authService.isOnline
                )
            }
            // SRS L121, point 2 B: the full profile a child's phone held back until a parent
            // confirmed. Only a row still marked as owing it is sent. Started, not awaited:
            // the save waits for the server, and the recovery that calls this must not.
            ConsentRecoverySupport.resendHeldProfile = {
                guard let user = authService.currentUser, user.needsSync else { return }
                Task { try? await authService.saveUserDataToFirestore(user) }
            }
            authService.setSyncCoordinator(syncCoordinator)
            let userId = authService.currentUser?.firebaseUID ?? authService.currentUser?.id
            let activeFamilyId = authService.currentUser?.activeFamilyId
            if let userId = userId {
                FriendshipRepository.shared.startListening(userId: userId)
                InviteRepository.shared.startListening(userId: userId)
                SocialInboxBadgeService.shared.bind(userId: userId, activeFamilyId: activeFamilyId)
                PublicLifetimeStatsRepository.shared.setProfileUserId(userId)
                PublicLifetimeStatsRepository.shared.ensureObservingProfileUser(userId)
                UserProgressionRepository.shared.startListening(userId: userId)
                XpGrantRemoteRepository.shared.startListening(userId: userId)
                TripActivityEventRecordingService.shared.setProgressionAppendObserver(ProgressionAppendObserverChain.shared)
                if authService.isOnline {
                    Task {
                        _ = await XpGrantReconcileService.shared.reconcileIfNeeded(
                            userId: userId,
                            isOnline: authService.isOnline
                        )
                    }
                }
            } else {
                SocialInboxBadgeService.shared.bind(userId: nil, activeFamilyId: nil)
            }
            EntitlementService.shared.setCurrentUserId(userId)
            AppBackgroundStore.shared.setActiveUser(userId)
            if let user = authService.currentUser {
                AchievementUnlockCelebrationService.shared.configure(user: user)
            }
            XpGainToastService.shared.configure(userId: userId)
            // COPPA F-9 (FR-46): RevenueCat identification is owned by
            // `DeferredSDKStartupService`, driven from the posture routine that
            // `initializeAuthState` above already ran. Identifying here would start the
            // SDK for age-unresolved sessions, which is exactly what FR-46 forbids.
            if authService.isOnline {
                Task { await SyncCoordinator.shared.processPendingSyncItems() }
                // FR-28 safety net: a consent edge only fires while the app is running, so
                // data dropped before a restriction lifted has no other second chance.
                // Idempotent, once per launch, and skipped entirely while restricted.
                Task { await ChildRestrictedDataRecoveryService.shared.runLaunchRecoveryIfEligible() }
            } else {
                GameplaySyncDiagnostics.log("flush.skip reason=offline trigger=launch")
            }
            TripParticipationService.shared.bindAuthService(authService)

            await leaveSplashWhenReady(startedAt: splashStartedAt)
        }
        .sheet(isPresented: $showSoftUpdateSheet, onDismiss: {
            // Swipe-dismiss still records soft dismiss for this fingerprint.
            if appUpdateGate.shouldPresentSoftPrompt {
                appUpdateGate.dismissSoft()
            }
        }) {
            ForceUpdateView(mode: .soft, gate: appUpdateGate) {
                showSoftUpdateSheet = false
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: deepLinkSheetBinding) { destination in
            switch destination {
            case .friendInvite(let inviteId):
                if FriendsFamilyAccessPolicy.shared.canUseFriendsAndFamily(for: authService.currentUser) {
                    FriendInviteDetail(inviteId: inviteId)
                        .environmentObject(authService)
                } else {
                    NavigationStack {
                        FriendsFamilySignUpGateView(feature: .friends)
                            .environmentObject(authService)
                    }
                }
            case .familyInvite(let inviteId, let familyId):
                if FriendsFamilyAccessPolicy.shared.canUseFriendsAndFamily(for: authService.currentUser) {
                    FamilyInviteDetail(inviteId: inviteId, familyId: familyId, family: nil)
                        .environmentObject(authService)
                } else {
                    NavigationStack {
                        FriendsFamilySignUpGateView(feature: .family)
                            .environmentObject(authService)
                    }
                }
            case .tripInvite(_):
                PendingTripsView()
                    .environmentObject(authService)
            case .familyPendingApprovals(let familyId):
                if FriendsFamilyAccessPolicy.shared.canUseFriendsAndFamily(for: authService.currentUser) {
                    FamilyPendingApprovals(familyId: familyId)
                        .environmentObject(authService)
                } else {
                    NavigationStack {
                        FriendsFamilySignUpGateView(feature: .family)
                            .environmentObject(authService)
                    }
                }
            case .familyHome:
                if FriendsFamilyAccessPolicy.shared.canUseFriendsAndFamily(for: authService.currentUser) {
                    NavigationStack {
                        FamilyDashboard()
                            .environmentObject(authService)
                    }
                } else {
                    NavigationStack {
                        FriendsFamilySignUpGateView(feature: .family)
                            .environmentObject(authService)
                    }
                }
            case .tripSession, .startTrip:
                EmptyView()
            }
        }
    }

    /// Honors splash minimum delay after RC fetch + update-policy refresh, then gates or continues.
    private func leaveSplashWhenReady(startedAt: Date) async {
        let minimumDelay = Double(remoteConfig.quickSoloSplashDelayMs) / 1000.0
        let elapsed = Date().timeIntervalSince(startedAt)
        let remaining = max(0, minimumDelay - elapsed)
        if remaining > 0 {
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
        }

        boundariesLoaded = true

        if appUpdateGate.decision.isHard {
            appCoordinator.showForceUpdate()
            return
        }

        // COPPA F-30 (FR-74(d′), owner device find 2026-08-15): an UNBOUND age answer does
        // not survive a return to onboarding start. An abandoned onboarding never
        // provisions an identity, so no epoch ever ends and `clearAnswer()` never fires —
        // an adult answer floats forever and `stepAfterDisclaimer` skips `.ageVerification`
        // on the next run, silently handing adult treatment to whoever resumes the flow.
        // Cleared HERE, before `transitionFromSplash` chooses an onboarding entry point, so
        // quick-start's ask (before any of its buttons acts) and legacy onboarding's `.ageVerification` both see
        // the cleared state. Asymmetric on purpose: an `under13` answer PERSISTS, because
        // clearing the protective answer is the answer-shopping escape FR-74 exists to
        // close. The gate on `hasSeenOnboarding` is what keeps a completed user, replaying
        // a screen, out of scope.
        authService.clearUnboundAgeAnswerAtOnboardingStartIfNeeded(
            hasCompletedOnboarding: appCoordinator.hasSeenOnboarding
        )
        // SRS L101 (2026-12-17): a stored under-13 answer over a signed-up sign-in, with
        // onboarding not finished, leaves that sign-in before an onboarding screen is chosen.
        await authService.leaveCredentialedSessionForStoredUnder13AnswerAtStartIfNeeded(
            hasCompletedOnboarding: appCoordinator.hasSeenOnboarding
        )

        // COPPA F-30 (FR-74(b′) / OD-9(ii)): decided HERE and only here — after
        // `initializeAuthState` has settled the identity, and before the first
        // interactive frame renders. Evaluating it anywhere reactive would turn a
        // mid-session rebirth into the mid-session prompt D-17 forbids.
        // Mutually exclusive with (d′) above by construction: (b′) requires
        // `hasCompletedOnboarding == true`, (d′) requires false.
        requiresSessionStartAgeAsk = authService.requiresSessionStartAgeAsk(
            hasCompletedOnboarding: appCoordinator.hasSeenOnboarding
        )

        appCoordinator.transitionFromSplash(quickSoloEnabled: remoteConfig.quickSoloFirstSessionEnabled)
        if appUpdateGate.shouldPresentSoftPrompt {
            showSoftUpdateSheet = true
        }
    }
}

/// Shared onboarding background wrapper for quick start screen.
private struct OnboardingContainerBackground<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            if let imageName = AppPreferences.backgroundImageName(style: .paths, colorScheme: colorScheme) {
                // Decorative: VoiceOver skips the background picture (owner 2026-12-05).
                Image(decorative: imageName)
                    .resizable()
                    .ignoresSafeArea()
            } else {
                Color.Theme.background
                    .ignoresSafeArea()
            }
            content()
        }
    }
}

#Preview {
    RootView()
        .environmentObject(FirebaseAuthService())
}
