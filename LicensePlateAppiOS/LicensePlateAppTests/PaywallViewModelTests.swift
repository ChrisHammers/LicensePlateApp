//
//  PaywallViewModelTests.swift
//  LicensePlateAppTests
//
//  Step 09 — PaywallViewModel with mock bridge; unlock-context messaging and state.
//

import Combine
import Foundation
import Testing
@testable import LicensePlateApp

// MARK: - Tests

struct PaywallViewModelTests {

    @Test @MainActor func unlockReasonTitleForGoldReturnsExpectedString() async throws {
        let bridge = MockRevenueCatBridge(tier: .guest)
        let spy = AnalyticsLoggingSpy()
        let vm = PaywallViewModel(bridge: bridge, analytics: spy, postureChanges: Empty().eraseToAnyPublisher())
        vm.setUnlockContext(.gold)

        let title = vm.unlockReasonTitle

        #expect(title.contains("Gold") || title == "Gold member avatar".localized)
    }

    @Test @MainActor func unlockReasonMessageForRoyaleReturnsExpectedString() async throws {
        let bridge = MockRevenueCatBridge(tier: .guest)
        let spy = AnalyticsLoggingSpy()
        let vm = PaywallViewModel(bridge: bridge, analytics: spy, postureChanges: Empty().eraseToAnyPublisher())
        vm.setUnlockContext(.royale)

        let message = vm.unlockReasonMessage

        #expect(message.contains("Royale") || message == "Upgrade to Royale for access to this avatar.".localized)
    }

    /// A locked explorers license style opens the paywall with style wording, not avatar wording.
    @Test @MainActor func licenseStyleContextUsesStyleWording() async throws {
        let vm = PaywallViewModel(bridge: MockRevenueCatBridge(tier: .guest), analytics: AnalyticsLoggingSpy(), postureChanges: Empty().eraseToAnyPublisher())

        vm.setLicenseStyleUnlockContext(.gold)
        #expect(vm.unlockReasonTitle == "Gold member style".localized)
        #expect(vm.unlockReasonMessage == "Upgrade to Gold to unlock this style and more.".localized)

        vm.setLicenseStyleUnlockContext(.royale)
        #expect(vm.unlockReasonTitle == "Royale member style".localized)
        #expect(vm.unlockReasonMessage == "Upgrade to Royale for access to this style.".localized)

        vm.setLicenseStyleUnlockContext(.signedUp)
        #expect(vm.unlockReasonTitle == "Sign up to unlock".localized)
        #expect(vm.unlockReasonMessage == "Create an account to use this style and keep your progress on every device.".localized)
        #expect(vm.unlockContext == nil)   // avatar-only context stays empty
    }

    /// SRS L37: a view model with fixed session readers and no live posture publisher.
    @MainActor private func offerViewModel(
        isAnonymousOrLocalGuest: Bool,
        isCredentialed: Bool,
        posture: ChildSessionPosture,
        postureChanges: AnyPublisher<ChildSessionPosture, Never> = Empty().eraseToAnyPublisher()
    ) -> PaywallViewModel {
        PaywallViewModel(
            bridge: MockRevenueCatBridge(tier: .guest),
            analytics: AnalyticsLoggingSpy(),
            isAnonymousOrLocalGuest: { isAnonymousOrLocalGuest },
            isCredentialed: { isCredentialed },
            posture: { posture },
            postureChanges: postureChanges
        )
    }

    /// SRS L37: a guest is offered "Create Account" on a locked item for sale, never the paywall,
    /// and reads the guest note on a Gold or Royale item.
    @Test @MainActor func lockedItemOfferForGuestIsCreateAccount() async throws {
        let vm = offerViewModel(isAnonymousOrLocalGuest: true, isCredentialed: false, posture: .confirmedNonChild)

        #expect(vm.lockedItemOffer(for: .signedUp) == .createAccount)
        #expect(vm.lockedItemOffer(for: .gold) == .createAccount)
        #expect(vm.lockedItemOffer(for: .royale) == .createAccount)
        #expect(vm.lockedItemGuestNoteKey(for: .gold) == "Create an account to access paid items.")
        #expect(vm.lockedItemGuestNoteKey(for: .signedUp) == nil)
        #expect(vm.lockedItemOffer(for: .founder) == .explainOnly)
    }

    /// SRS L37: only a registered adult confirmed this session is offered the paywall.
    @Test @MainActor func lockedItemOfferForConfirmedAdultIsPaywall() async throws {
        let vm = offerViewModel(isAnonymousOrLocalGuest: false, isCredentialed: true, posture: .confirmedNonChild)

        #expect(vm.lockedItemOffer(for: .gold) == .paywall)
        #expect(vm.lockedItemOffer(for: .royale) == .paywall)
        #expect(vm.lockedItemGuestNoteKey(for: .gold) == nil)
        #expect(vm.lockedItemOffer(for: .founder) == .explainOnly)
        #expect(vm.lockedItemOffer(for: .familyPass) == .explainOnly)
    }

    /// SRS L37 + check M3: a child and a transferred child (custom-token session) get the notice.
    @Test @MainActor func lockedItemOfferForChildIsChildNotice() async throws {
        let child = offerViewModel(isAnonymousOrLocalGuest: false, isCredentialed: true, posture: .childDirected)
        #expect(child.lockedItemOffer(for: .gold) == .childNotice)

        let transferred = offerViewModel(isAnonymousOrLocalGuest: false, isCredentialed: false, posture: .unresolved)
        #expect(transferred.lockedItemOffer(for: .signedUp) == .childNotice)
        #expect(transferred.lockedItemGuestNoteKey(for: .gold) == nil)
    }

    /// A posture change re-renders the host (so an open popup shows the new offer); the value
    /// the publisher gives on subscription does not.
    @Test @MainActor func postureChangeSendsObjectWillChange() async throws {
        let subject = CurrentValueSubject<ChildSessionPosture, Never>(.unresolved)
        let vm = offerViewModel(isAnonymousOrLocalGuest: true, isCredentialed: false, posture: .unresolved,
                                postureChanges: subject.eraseToAnyPublisher())
        var changes = 0
        let watcher = vm.objectWillChange.sink { changes += 1 }
        #expect(changes == 0)
        subject.send(.childDirected)
        #expect(changes == 1)
        watcher.cancel()
    }

    @Test @MainActor func loadOfferingsUpdatesPackagesFromBridge() async throws {
        let packages = [
            PaywallPackage(id: "monthly", displayName: "Monthly", displayPrice: "$4.99", packageType: "monthly")
        ]
        let bridge = MockRevenueCatBridge(offerings: packages)
        let spy = AnalyticsLoggingSpy()
        let vm = PaywallViewModel(bridge: bridge, analytics: spy, postureChanges: Empty().eraseToAnyPublisher())

        await vm.loadOfferings(source: "test")

        #expect(vm.packages.count == 1)
        #expect(vm.packages[0].id == "monthly")
        #expect(vm.packages[0].displayName == "Monthly")
        #expect(spy.loggedEvents.contains { $0.name == "paywall_viewed" })
        #expect(spy.loggedEvents.first { $0.name == "paywall_viewed" }?.parameters?["source"] as? String == "test")
    }

    @Test @MainActor func savedTripContextUsesAnonymousSignUpCopy() async throws {
        let vm = PaywallViewModel(bridge: MockRevenueCatBridge(tier: .guest), analytics: AnalyticsLoggingSpy(), postureChanges: Empty().eraseToAnyPublisher())

        vm.setSavedTripLimitContext(isAnonymous: true)

        #expect(vm.unlockReasonTitle == "Sign up to keep more saved trips".localized)
    }

    // MARK: - COPPA F-7 (FR-34): child sessions never initiate purchases

    @Test @MainActor func purchaseIsRefusedWhileSuppressedForChildSession() async throws {
        let spy = AnalyticsLoggingSpy()
        let vm = PaywallViewModel(
            bridge: MockRevenueCatBridge(tier: .guest),
            analytics: spy,
            purchasesSuppressed: { true },
            postureChanges: Empty().eraseToAnyPublisher()
        )

        await vm.purchase(packageId: "monthly")

        // Short-circuits before any purchase flow or analytics event.
        #expect(spy.loggedEvents.isEmpty)
        #expect(vm.errorMessage == nil)
        #expect(vm.isPurchasing == false)
    }

    @Test @MainActor func purchaseProceedsWhenNotSuppressed() async throws {
        let spy = AnalyticsLoggingSpy()
        let vm = PaywallViewModel(
            bridge: MockRevenueCatBridge(tier: .guest),
            analytics: spy,
            purchasesSuppressed: { false },
            postureChanges: Empty().eraseToAnyPublisher()
        )

        await vm.purchase(packageId: "monthly")

        #expect(spy.loggedEvents.contains { $0.name == "purchase_started" })
    }
}
