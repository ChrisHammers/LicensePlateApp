//
//  QuickSoloStartFlowViewModel.swift
//  LicensePlateApp
//
//  SRS L40 (option A): which stage the quick-start screen shows, and which of its button
//  actions may run. Every acting button asks the age first when no answer is stored, with
//  the same age screen, store and child screen as the normal onboarding
//  (`OnboardingAgeStepPolicy`). UI state only; no analytics here (the age screen logs its
//  own events, the child screen logs none by design).
//

import Foundation
import Combine

@MainActor
final class QuickSoloStartFlowViewModel: ObservableObject {
    enum Action: Equatable {
        case continueAsRestored
        case startTrip
        case createAccount
        case signIn
    }

    enum Stage: Equatable {
        case intro
        case age
        /// The answer is stored and the guest step is running; the age screen is gone, so
        /// a second Continue tap cannot start a second guest sign-in.
        case working
        case child
    }

    @Published private(set) var stage: Stage
    private var pendingAction: Action?

    /// Age-gate reads, injected for tests (as in `OnboardingCoordinator`).
    var isAgeGateResolved: () -> Bool = { AgeGateStore.shared.isResolved }
    var ageCategory: () -> AgeGateCategory? = { AgeGateStore.shared.category }

    init(stage: Stage = .intro) {
        self.stage = stage
    }

    /// A button was tapped. Returns the action to run now, or nil when the age question
    /// (or the child screen) comes first.
    func request(_ action: Action) -> Action? {
        if OnboardingAgeStepPolicy.asksAgeFirst(isAgeGateResolved: isAgeGateResolved()) {
            pendingAction = action
            stage = .age
            return nil
        }
        return afterAnswer(action)
    }

    /// The age screen's Continue stored an answer. Leaves the age stage BEFORE the await,
    /// runs the guest step (`afterAnswerStep`), then returns the action that asked, or nil
    /// when the child screen shows. A second call while one runs changes nothing.
    func ageAnswered(afterAnswerStep: () async -> Void) async -> Action? {
        guard stage == .age else { return nil }
        stage = .working
        await afterAnswerStep()
        let action = pendingAction
        pendingAction = nil
        guard let action else {
            stage = .intro
            return nil
        }
        return afterAnswer(action)
    }

    private func afterAnswer(_ action: Action) -> Action? {
        if OnboardingAgeStepPolicy.showsChildScreen(category: ageCategory()) {
            stage = .child
            return nil
        }
        stage = .intro
        return action
    }
}
