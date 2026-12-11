//
//  QuickSoloStartFlowViewModelTests.swift
//  LicensePlateAppTests
//
//  SRS L40 (option A): every acting quick-start button asks the age first when no
//  answer is stored; an under-13 answer shows the child screen, as the normal onboarding.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct QuickSoloStartFlowViewModelTests {
    typealias Action = QuickSoloStartFlowViewModel.Action

    static let allActions: [Action] = [.continueAsRestored, .startTrip, .createAccount, .signIn]

    /// A fake store: `answer` is what the age screen stores.
    final class FakeAge {
        var resolved = false
        var category: AgeGateCategory?
        func answer(_ value: AgeGateCategory) {
            resolved = true
            category = value
        }
    }

    private func makeFlow(_ age: FakeAge) -> QuickSoloStartFlowViewModel {
        let flow = QuickSoloStartFlowViewModel()
        flow.isAgeGateResolved = { age.resolved }
        flow.ageCategory = { age.category }
        return flow
    }

    @Test(arguments: allActions)
    func noStoredAnswerAsksFirst(action: Action) {
        let flow = makeFlow(FakeAge())
        #expect(flow.request(action) == nil)
        #expect(flow.stage == .age)
    }

    @Test(arguments: allActions)
    func anAdultAnswerRunsThePendingActionOnce(action: Action) async {
        let age = FakeAge()
        let flow = makeFlow(age)
        _ = flow.request(action)
        age.answer(.teenAdult)
        var steps = 0
        let result = await flow.ageAnswered { steps += 1 }
        #expect(result == action)
        #expect(steps == 1)
        #expect(flow.stage == .intro)
        // The pending action is used up: a later answer runs nothing.
        #expect(await flow.ageAnswered {} == nil)
    }

    @Test(arguments: allActions)
    func anUnder13AnswerShowsTheChildScreen(action: Action) async {
        let age = FakeAge()
        let flow = makeFlow(age)
        _ = flow.request(action)
        age.answer(.under13)
        #expect(await flow.ageAnswered {} == nil)
        #expect(flow.stage == .child)
    }

    @Test(arguments: allActions)
    func aStoredAdultAnswerActsDirectly(action: Action) {
        let age = FakeAge()
        age.answer(.teenAdult)
        let flow = makeFlow(age)
        #expect(flow.request(action) == action)
        #expect(flow.stage == .intro)
    }

    @Test(arguments: allActions)
    func aStoredUnder13AnswerShowsTheChildScreen(action: Action) {
        let age = FakeAge()
        age.answer(.under13)
        let flow = makeFlow(age)
        #expect(flow.request(action) == nil)
        #expect(flow.stage == .child)
    }

    @Test func anAnswerWithNoPendingActionReturnsToTheIntro() async {
        let age = FakeAge()
        let flow = QuickSoloStartFlowViewModel(stage: .age)
        flow.isAgeGateResolved = { age.resolved }
        flow.ageCategory = { age.category }
        age.answer(.teenAdult)
        #expect(await flow.ageAnswered {} == nil)
        #expect(flow.stage == .intro)
    }

    /// Check correction 1: a second Continue tap while the guest step runs changes nothing.
    @Test func aSecondAnswerWhileTheFirstIsPendingChangesNothing() async {
        let age = FakeAge()
        let flow = makeFlow(age)
        _ = flow.request(.startTrip)
        age.answer(.teenAdult)

        var release: CheckedContinuation<Void, Never>?
        var steps = 0
        let first = Task { @MainActor in
            await flow.ageAnswered {
                steps += 1
                await withCheckedContinuation { release = $0 }
            }
        }
        while release == nil { await Task.yield() }
        #expect(flow.stage == .working)

        let second = await flow.ageAnswered { steps += 1 }
        #expect(second == nil)
        #expect(flow.stage == .working)
        #expect(steps == 1)

        release?.resume()
        #expect(await first.value == .startTrip)
        #expect(flow.stage == .intro)
        #expect(steps == 1)
    }
}
