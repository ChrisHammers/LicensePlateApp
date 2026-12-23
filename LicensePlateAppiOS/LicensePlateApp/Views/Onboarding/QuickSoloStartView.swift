//
//  QuickSoloStartView.swift
//  LicensePlateApp
//
//  Minimal first-session screen: safety/legal + quick solo trip CTA.
//

import SwiftUI

struct QuickSoloStartView: View {
    @EnvironmentObject private var authService: FirebaseAuthService
    let appCoordinator: AppCoordinator

    @State private var hasAgreedToSafeDriving = false
    @State private var showTerms = false
    @State private var showPrivacy = false
    @State private var showSignInSheet = false
    @State private var signInInitialMode: SignInInitialMode = .signIn
    @State private var isCreatingTrip = false
    @State private var errorMessage: String?
    @State private var showError = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// SRS L40 (option A): the user first sees what the game is (intro + safety card);
    /// every acting button then asks the age first when this identity epoch has no
    /// answer — the same age screen, store and child screen as the normal onboarding.
    /// The stage rule lives in the view model (`OnboardingAgeStepPolicy`).
    @StateObject private var flow: QuickSoloStartFlowViewModel

    init(
        appCoordinator: AppCoordinator,
        flow: QuickSoloStartFlowViewModel? = nil
    ) {
        self.appCoordinator = appCoordinator
        _flow = StateObject(wrappedValue: flow ?? QuickSoloStartFlowViewModel())
    }

    var body: some View {
        // SRS L55: the account sheet below was the only reader of `signInInitialMode`.
        // SwiftUI does not rebuild this screen for a state that only a sheet closure
        // reads, so the first sheet of a run was built with the old value: "Create
        // Account" opened the Sign In form. Naming the mode here makes the screen depend
        // on it, so the sheet is built with the mode that was just set.
        let authSheetMode = signInInitialMode
        Group {
            switch flow.stage {
            case .intro:
                quickStartContent
                    .transition(.opacity)
            case .age:
                AgeGateView(source: .launch) { ageAnswered() }
                    .transition(.opacity)
            case .working:
                ProgressView()
                    .accessibilityLabel("Loading…".localized)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            case .child:
                childStage
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: flow.stage)
        .sheet(isPresented: $showSignInSheet) {
            SignInView(
                authService: authService,
                initialMode: authSheetMode,
                deferredSetupTouchSource: "quick_solo",
                onAuthSuccess: {
                    showSignInSheet = false
                    FirstSessionAnalyticsService.shared.recordOnboardingCompleted(
                        flowVariant: .quickSolo,
                        offline: !authService.isOnline
                    )
                    appCoordinator.completeOnboarding()
                }
            )
        }
        .sheet(isPresented: $showTerms) {
            NavigationStack { TermsView() }
        }
        .sheet(isPresented: $showPrivacy) {
            NavigationStack { PrivacyView() }
        }
        .alert("Error".localized, isPresented: $showError) {
            Button("OK".localized, role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    /// The same child screen, with the same arguments, as the normal onboarding's Account
    /// step (`OnboardingAccountCreationView.childAccountBranch`); "Start Playing" starts the
    /// quick solo trip, and an adopted transfer goes to main like "Continue as <name>".
    private var childStage: some View {
        ChildAccountCreationGuidanceView(
            authService: authService,
            onKeepPlaying: { startQuickSoloTrip() },
            onSwitchToSignIn: {},
            showsSignInSwitch: false,
            onAdopted: { continueAsRestoredUser() },
            primaryActionTitleKey: "child_gate.signup.start_playing",
            primaryActionHintKey: "child_gate.signup.start_playing_hint"
        )
        .onAppear {
            DeferredProfileSetupStore.shared.markTouched(.account, source: "quick_solo")
        }
    }

    private var quickStartContent: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "car.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .accessibleDecorative()

                    Text("RoadTrip Royale".localized)
                        .font(.system(.largeTitle, design: .rounded))
                        .fontWeight(.bold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .accessibleHeader("RoadTrip Royale".localized)

                    Text("quick_solo.subtitle".localized)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    safetyCard
                }
                .padding(.vertical, 48)
                .padding(.bottom, 24)
            }

            VStack(spacing: 16) {
                if let restored = authService.restoredUserInfo {
                    VStack(spacing: 12) {
                        Text(String(format: "We have found the following user, %@-%@, on this device.".localized, restored.userName, restored.email))
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                            .multilineTextAlignment(.center)

                        Button {
                            requestAction(.continueAsRestored)
                        } label: {
                            Text(String(format: "Continue as %@".localized, restored.userName))
                                .font(.system(.body, design: .rounded))
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(Capsule().fill(Color.Theme.primaryBlue))
                                .foregroundStyle(.white)
                        }
                        .accessibleButton(
                            label: String(format: "Continue as %@".localized, restored.userName),
                            hint: "Continues to next screen".localized
                        )
                        .disabled(!hasAgreedToSafeDriving)
                        .opacity(hasAgreedToSafeDriving ? 1 : 0.6)
                    }
                }

                Button {
                    requestAction(.startTrip)
                } label: {
                    Group {
                        if isCreatingTrip {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text("Start Quick Solo Trip".localized)
                        }
                    }
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Capsule().fill(Color.Theme.primaryBlue))
                    .foregroundStyle(.white)
                }
                .accessibleButton(
                    label: "Start Quick Solo Trip".localized,
                    hint: "quick_solo.primary_button.hint".localized
                )
                .disabled(!hasAgreedToSafeDriving || isCreatingTrip)
                .opacity(hasAgreedToSafeDriving && !isCreatingTrip ? 1 : 0.6)

                HStack(spacing: 16) {
                    Button {
                        requestAction(.createAccount)
                    } label: {
                        Text("Create Account".localized)
                            .font(.system(.subheadline, design: .rounded))
                            .fontWeight(.medium)
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .accessibleButton(label: "Create Account".localized, hint: "Opens create account".localized)
                    .disabled(!hasAgreedToSafeDriving)
                    .opacity(hasAgreedToSafeDriving ? 1 : 0.6)

                    Text("·")
                        .foregroundStyle(Color.Theme.softBrown)

                    Button {
                        requestAction(.signIn)
                    } label: {
                        Text((authService.restoredUserInfo != nil ? "Sign In Using Different Account" : "Sign In").localized)
                            .font(.system(.subheadline, design: .rounded))
                            .fontWeight(.medium)
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .accessibleButton(
                        label: (authService.restoredUserInfo != nil ? "Sign In Using Different Account" : "Sign In").localized,
                        hint: "Opens sign in".localized
                    )
                    .disabled(!hasAgreedToSafeDriving)
                    .opacity(hasAgreedToSafeDriving ? 1 : 0.6)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .ignoresSafeArea(edges: .bottom)
        .onAppear {
            FirstSessionAnalyticsService.shared.recordOnboardingStarted(
                flowVariant: .quickSolo,
                offline: !authService.isOnline
            )
            FirstSessionAnalyticsService.shared.recordOnboardingStepViewed(
                stepId: "quick_start",
                stepIndex: 0,
                flowVariant: .quickSolo
            )
            AnalyticsService.shared.logScreenView(screenName: "quick_solo_start")
        }
    }

    private var safetyCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            SafeDrivingPolicyBody(
                onShowTerms: { showTerms = true },
                onShowPrivacy: { showPrivacy = true }
            )

            Button {
                hasAgreedToSafeDriving.toggle()
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: hasAgreedToSafeDriving ? "checkmark.square.fill" : "square")
                        .font(.system(size: 24))
                        .foregroundStyle(hasAgreedToSafeDriving ? Color.Theme.primaryBlue : Color.Theme.softBrown)
                        .accessibleDecorative()
                    Text("I understand the Terms of Service, Privacy Policy, and safe driving mandate. I agree to use RoadTrip Royale responsibly.".localized)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibleButton(
                label: "I understand the Terms of Service, Privacy Policy, and safe driving mandate. I agree to use RoadTrip Royale responsibly.".localized,
                hint: "Double tap to toggle".localized
            )
            .accessibilityValue(hasAgreedToSafeDriving ? "Selected".localized : "")
        }
        .padding()
        .background(Color.Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private func openAuthSheet(mode: SignInInitialMode) {
        guard hasAgreedToSafeDriving else { return }
        Task {
            if authService.restoredUserInfo != nil {
                // SRS L56: `signOut()` ends the age answer. Here the answer was given a
                // moment ago, on this screen, by the person who now opens the account
                // form, not by the saved account being left. Without this the create
                // form asked the age a second time. Same carry as
                // `FirebaseAuthService.signOutAndCreateAnonymous()`.
                let ageAnswer = await MainActor.run {
                    (
                        category: AgeGateStore.shared.category,
                        ageOutYearMonth: AgeGateStore.shared.ageOutYearMonth,
                        homeRegionId: AgeGateStore.shared.homeRegionId,
                        adultYearMonth: AgeGateStore.shared.adultYearMonth,
                        adultYearMonthSource: AgeGateStore.shared.adultYearMonthSource
                    )
                }
                try? await authService.signOut()
                try? authService.resetLocalUserToGuest()
                await MainActor.run {
                    if let category = ageAnswer.category, !AgeGateStore.shared.isResolved {
                        AgeGateStore.shared.recordAnswer(
                            category,
                            ageOutYearMonth: ageAnswer.ageOutYearMonth,
                            homeRegionId: ageAnswer.homeRegionId,
                            adultYearMonth: ageAnswer.adultYearMonth,
                            adultYearMonthSource: ageAnswer.adultYearMonthSource
                        )
                    }
                }
            }
            await MainActor.run {
                signInInitialMode = mode
                showSignInSheet = true
            }
        }
    }

    private func continueAsRestoredUser() {
        guard hasAgreedToSafeDriving else { return }
        FeedbackService.shared.buttonTap()
        FirstSessionAnalyticsService.shared.recordOnboardingCompleted(
            flowVariant: .quickSolo,
            offline: !authService.isOnline
        )
        appCoordinator.completeOnboarding()
    }

    /// Every acting button goes through here: the view model says whether the age
    /// question (or the child screen) comes first.
    private func requestAction(_ action: QuickSoloStartFlowViewModel.Action) {
        guard hasAgreedToSafeDriving else { return }
        if let action = flow.request(action) {
            perform(action)
        }
    }

    private func ageAnswered() {
        Task { @MainActor in
            // FR-27 ordering: provision the guest (anonymous uid + first users/{uid}
            // write) BEFORE the action that asked runs. The view model leaves the age
            // stage before this await, so a second Continue tap does nothing.
            let action = await flow.ageAnswered {
                await authService.completeDeferredGuestProvisioningIfNeeded()
            }
            if let action {
                perform(action)
            }
        }
    }

    private func perform(_ action: QuickSoloStartFlowViewModel.Action) {
        switch action {
        case .continueAsRestored:
            guard authService.restoredUserInfo != nil else { return }
            continueAsRestoredUser()
        case .startTrip:
            startQuickSoloTrip()
        case .createAccount:
            openAuthSheet(mode: .createAccount)
        case .signIn:
            openAuthSheet(mode: .signIn)
        }
    }

    private func startQuickSoloTrip() {
        guard hasAgreedToSafeDriving, !isCreatingTrip else { return }
        isCreatingTrip = true
        errorMessage = nil
        FeedbackService.shared.buttonTap()

        Task { @MainActor in
            defer { isCreatingTrip = false }
            do {
                // Item 11 of SRS 3.1.1: a restored registered or custom-token session (a
                // transferred child) is left for a fresh guest, exactly as the normal
                // "Continue as Guest" does — and the age answer just given is kept.
                try await authService.signOutAndCreateAnonymous()
                let intent = try QuickSoloTripService.shared.createAndStartQuickSoloTrip(authService: authService)
                FirstSessionAnalyticsService.shared.recordOnboardingCompleted(
                    flowVariant: .quickSolo,
                    offline: !authService.isOnline
                )
                FirstSessionAnalyticsService.shared.recordQuickSoloTripStarted(
                    intent: intent,
                    offline: !authService.isOnline
                )
                Task {
                    await QuickSoloTripService.shared.publishCanonicalToRemote(sessionId: intent.sessionId)
                }
                FeedbackService.shared.actionSuccess()
                appCoordinator.completeQuickStart(launchIntent: intent)
            } catch {
                FeedbackService.shared.actionError()
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}

#Preview {
    QuickSoloStartView(appCoordinator: AppCoordinator())
        .environmentObject(FirebaseAuthService())
}

#Preview("Quick start — intro, dark, large text") {
    QuickSoloStartView(appCoordinator: AppCoordinator())
        .environmentObject(FirebaseAuthService())
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}

#Preview("Quick start — age step") {
    QuickSoloStartView(appCoordinator: AppCoordinator(), flow: QuickSoloStartFlowViewModel(stage: .age))
        .environmentObject(FirebaseAuthService())
}

#Preview("Quick start — age step, dark, large text") {
    QuickSoloStartView(appCoordinator: AppCoordinator(), flow: QuickSoloStartFlowViewModel(stage: .age))
        .environmentObject(FirebaseAuthService())
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}

#Preview("Quick start — working step") {
    QuickSoloStartView(appCoordinator: AppCoordinator(), flow: QuickSoloStartFlowViewModel(stage: .working))
        .environmentObject(FirebaseAuthService())
}

#Preview("Quick start — working step, dark, large text") {
    QuickSoloStartView(appCoordinator: AppCoordinator(), flow: QuickSoloStartFlowViewModel(stage: .working))
        .environmentObject(FirebaseAuthService())
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}

#Preview("Quick start — child step") {
    QuickSoloStartView(appCoordinator: AppCoordinator(), flow: QuickSoloStartFlowViewModel(stage: .child))
        .environmentObject(FirebaseAuthService())
}

#Preview("Quick start — child step, dark, large text") {
    QuickSoloStartView(appCoordinator: AppCoordinator(), flow: QuickSoloStartFlowViewModel(stage: .child))
        .environmentObject(FirebaseAuthService())
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}
