//
//  OnboardingContainerView.swift
//  LicensePlateApp
//
//  Created for Onboarding flow
//

import SwiftUI
import SwiftData

struct OnboardingContainerView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject var authService: FirebaseAuthService
    @ObservedObject var coordinator: OnboardingCoordinator
    let appCoordinator: AppCoordinator
    /// SRS L71 / R5 (item 15): the age answer's drop of a Keychain-restored account is
    /// running. A second tap is ignored and Back is hidden until the step has changed.
    @State private var isFinishingAgeStep = false
    
    private var stepTransition: AnyTransition {
        if coordinator.isGoingForward {
            .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            )
        } else {
            .asymmetric(
                insertion: .move(edge: .leading).combined(with: .opacity),
                removal: .move(edge: .trailing).combined(with: .opacity)
            )
        }
    }
    
    init(coordinator: OnboardingCoordinator, appCoordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.appCoordinator = appCoordinator
        coordinator.setAppCoordinator(appCoordinator)
    }
    
    var body: some View {
        OnboardingBackgroundView {
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    // Content area
                    Group {
                    switch coordinator.currentStep {
                    case .welcome:
                        OnboardingWelcomeView(onNext: { coordinator.nextStep() })
                    case .disclaimer:
                        OnboardingDisclaimerView(onAgree: { coordinator.nextStep() })
                    case .ageVerification:
                        // F-6 (FR-27, owner placement): after the intro, before account
                        // creation. The deferred guest provisions once answered.
                        // SRS L71 (owner 2026-12-14): the next step waits only for the DROP
                        // of a Keychain-restored account, which is local and quick, so the
                        // account step never offers its buttons on top of that account. The
                        // new guest is then minted in the background, as before (that needs
                        // the network and must not hold the screen).
                        // Note 2026-12-17 (SRS L101): the step can now also wait for the
                        // push-token release of the sign-out an under-13 answer makes over a
                        // signed-up sign-in (bounded; no wait when the phone holds no token).
                        AgeGateView(source: .onboarding) {
                            guard !isFinishingAgeStep else { return }
                            isFinishingAgeStep = true
                            Task { @MainActor in
                                await authService.applyRecordedAgeAnswerToRestoredIdentity()
                                coordinator.nextStep()
                                await authService.completeDeferredGuestProvisioningIfNeeded()
                            }
                        }
                    case .accountCreation:
                        OnboardingAccountCreationView(
                            coordinator: coordinator,
                            onNext: { coordinator.nextStep() }
                        )
                    case .avatarPicker:
                        OnboardingAvatarPickerView(
                            coordinator: coordinator,
                            onNext: { coordinator.nextStep() }
                        )
                    case .joinFamily:
                        OnboardingJoinFamilyView(
                            coordinator: coordinator,
                            onNext: { coordinator.nextStep() }
                        )
                    case .createFamily:
                        OnboardingCreateFamilyView(
                            coordinator: coordinator,
                            onNext: { coordinator.nextStep() }
                        )
                    case .premiumUpsell:
                        OnboardingPremiumUpsellView(
                            coordinator: coordinator,
                            onNext: { coordinator.nextStep() },
                            onSkip: { coordinator.skipPremiumUpsell() }
                        )
                    case .permissions:
                        OnboardingPermissionsView(
                            coordinator: coordinator,
                            onNext: { coordinator.nextStep() }
                        )
                    case .getStarted:
                        OnboardingGetStartedView(onComplete: {
                            coordinator.nextStep()
                        })
                    }
                }
                .transition(stepTransition)
                
                Spacer(minLength: 0)
                }
            
            
            // Back button overlay (visible on all screens except Welcome and Get Started)
            if !coordinator.isFirstStep && !coordinator.isLastStep && !isFinishingAgeStep {
                Button {
                    coordinator.previousStep()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .accessibleDecorative()
                        Text("Back".localized)
                    }
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .accessibleButton(label: "Back".localized, hint: "Goes to previous screen".localized)
                .padding(.top, 8)
                .padding(.leading, 8)
            }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: "\(coordinator.currentStep.rawValue)-\(coordinator.isGoingForward)")
        .onAppear {
            coordinator.setAuthService(authService)
        }
        // Cleared only once the step has really changed (`nextStep()` changes it on a later
        // main-queue turn), so the age screen works again after Back.
        .onChange(of: coordinator.currentStep) { _, _ in
            isFinishingAgeStep = false
        }
    }
}
