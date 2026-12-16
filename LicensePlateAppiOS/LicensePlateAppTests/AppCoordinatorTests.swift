//
//  AppCoordinatorTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct AppCoordinatorTests {

    @Test func showForceUpdateSetsRoot() {
        let coordinator = AppCoordinator()
        coordinator.showForceUpdate()
        #expect(coordinator.rootView == .forceUpdate)
    }

    // F-6 (FR-27, owner placement): the root routes carry NO age gating — the age
    // question lives inside the flows (quick-start's step before any of its buttons acts, legacy
    // onboarding's `.ageVerification` before account creation, sign-up's in-form
    // ask). The invariant is held by the provisioning guard (`GuestProvisioningPolicy`
    // + `signInAnonymously`), not by routing.

    @Test func transitionFromSplashShowsMainWhenOnboardingComplete() {
        let coordinator = AppCoordinator()
        coordinator.hasSeenOnboarding = true
        coordinator.transitionFromSplash(quickSoloEnabled: true)
        #expect(coordinator.rootView == .main)
    }

    @Test func transitionFromSplashShowsQuickStartWhenEnabled() {
        let coordinator = AppCoordinator()
        coordinator.hasSeenOnboarding = false
        coordinator.transitionFromSplash(quickSoloEnabled: true)
        #expect(coordinator.rootView == .quickStart)
    }

    @Test func transitionFromSplashShowsLegacyWhenQuickSoloDisabled() {
        let coordinator = AppCoordinator()
        coordinator.hasSeenOnboarding = false
        coordinator.transitionFromSplash(quickSoloEnabled: false)
        #expect(coordinator.rootView == .legacyOnboarding)
    }

    @Test func completeQuickStartStoresLaunchIntent() {
        let coordinator = AppCoordinator()
        let intent = QuickSoloLaunchIntent(sessionId: UUID(), gameId: UUID())
        coordinator.completeQuickStart(launchIntent: intent)
        #expect(coordinator.hasSeenOnboarding == true)
        #expect(coordinator.rootView == .main)
        #expect(coordinator.consumePendingQuickSoloLaunch() == intent)
        #expect(coordinator.consumePendingQuickSoloLaunch() == nil)
    }

    /// SRS L71 (owner 2026-12-14): when the first-run flow finishes, an account the Keychain
    /// handed back is no longer treated as returned, so a later Create Account from Settings
    /// upgrades the guest and keeps its trips.
    @Test func finishingTheFirstRunEndsTheReturnedState() {
        let uid = "appcoordinator-test-restored-uid"
        defer { AgeGateStore.shared.clearKeychainRestoredSession() }

        AgeGateStore.shared.markKeychainRestoredSession(userId: uid)
        AppCoordinator().completeOnboarding()
        #expect(AgeGateStore.shared.isKeychainRestoredSession(uid) == false)

        AgeGateStore.shared.markKeychainRestoredSession(userId: uid)
        AppCoordinator().completeQuickStart(
            launchIntent: QuickSoloLaunchIntent(sessionId: UUID(), gameId: UUID())
        )
        #expect(AgeGateStore.shared.isKeychainRestoredSession(uid) == false)
    }
}
