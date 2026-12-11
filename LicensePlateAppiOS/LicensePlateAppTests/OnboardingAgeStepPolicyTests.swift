//
//  OnboardingAgeStepPolicyTests.swift
//  LicensePlateAppTests
//
//  SRS L40 (option A): one age-step rule for both onboarding paths.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct OnboardingAgeStepPolicyTests {

    @Test func noStoredAnswerAsksTheAgeFirst() {
        #expect(OnboardingAgeStepPolicy.asksAgeFirst(isAgeGateResolved: false))
        #expect(OnboardingAgeStepPolicy.showsChildScreen(category: nil) == false)
    }

    @Test func anAdultAnswerGoesStraightOn() {
        #expect(OnboardingAgeStepPolicy.asksAgeFirst(isAgeGateResolved: true) == false)
        #expect(OnboardingAgeStepPolicy.showsChildScreen(category: .teenAdult) == false)
    }

    @Test func anUnder13AnswerShowsTheChildScreen() {
        #expect(OnboardingAgeStepPolicy.asksAgeFirst(isAgeGateResolved: true) == false)
        #expect(OnboardingAgeStepPolicy.showsChildScreen(category: .under13))
    }

    /// The normal onboarding's routing calls the same rule.
    @Test func theNormalOnboardingStepAgreesWithThePolicy() {
        for resolved in [false, true] {
            let expected: OnboardingCoordinator.Step = OnboardingAgeStepPolicy.asksAgeFirst(
                isAgeGateResolved: resolved
            ) ? .ageVerification : .accountCreation
            #expect(OnboardingCoordinator.stepAfterDisclaimer(isAgeGateResolved: resolved) == expected)
        }
        #expect(OnboardingCoordinator.stepAfterDisclaimer(isAgeGateResolved: false) == .ageVerification)
        #expect(OnboardingCoordinator.stepAfterDisclaimer(isAgeGateResolved: true) == .accountCreation)
    }
}
