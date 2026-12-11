//
//  OnboardingAgeStepPolicy.swift
//  LicensePlateApp
//
//  SRS L40 (owner 2026-12-05, option A): "both onboarding paths operate the same, just one
//  is minimal". The one age-step rule both paths call — the normal onboarding through
//  `OnboardingCoordinator.stepAfterDisclaimer` and `OnboardingAccountCreationView`, the
//  quick-start screen through `QuickSoloStartFlowViewModel`. Which path runs stays the
//  remote config flag and the launch argument (`AppCoordinator.transitionFromSplash`).
//

import Foundation

enum OnboardingAgeStepPolicy {
    /// No answer stored for this identity epoch → the age question comes before any
    /// account action, guest creation or play.
    static func asksAgeFirst(isAgeGateResolved: Bool) -> Bool {
        !isAgeGateResolved
    }

    /// An under-13 answer (given now or stored) → the child screen, never an account button.
    static func showsChildScreen(category: AgeGateCategory?) -> Bool {
        category == .under13
    }
}
