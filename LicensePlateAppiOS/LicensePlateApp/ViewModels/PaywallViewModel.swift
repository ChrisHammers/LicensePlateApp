//
//  PaywallViewModel.swift
//  LicensePlateApp
//
//  Paywall state and actions; uses RevenueCat bridge for offerings/purchase/restore.
//  Unlock-context messaging for locked-avatar upsell. No store logic in views.
//  SRS L37: which button a locked item offers comes from `LockedItemOfferPolicy`.
//

import Foundation
import Combine

enum PaywallContext {
    case general
    case avatar(AvatarUnlockSource?)
    /// A locked explorers license style that needs sign up, Gold or Royale.
    case licenseStyle(AvatarUnlockSource)
    case tripLimit
    case savedTripLimit
    case signUpToSaveTrips
}

@MainActor
final class PaywallViewModel: ObservableObject {

    @Published private(set) var packages: [PaywallPackage] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false

    /// When set (e.g. from locked avatar tap), view can show contextual upsell copy.
    private var context: PaywallContext = .general

    var unlockContext: AvatarUnlockSource? {
        if case .avatar(let source) = context {
            return source
        }
        return nil
    }

    private let bridge: RevenueCatEntitlementProviding
    private let analytics: AnalyticsLogging
    private let purchasesSuppressed: @MainActor () -> Bool
    private let isAnonymousOrLocalGuest: @MainActor () -> Bool
    private let isCredentialed: @MainActor () -> Bool
    private let posture: @MainActor () -> ChildSessionPosture
    private var postureCancellable: AnyCancellable?

    init(
        bridge: RevenueCatEntitlementProviding = RevenueCatEntitlementBridge.shared,
        analytics: AnalyticsLogging = AnalyticsService.shared,
        purchasesSuppressed: @escaping @MainActor () -> Bool = {
            ChildSessionPostureCoordinator.shared.arePurchasesSuppressed
        },
        isAnonymousOrLocalGuest: @escaping @MainActor () -> Bool = {
            FirebaseAccountStateProvider.shared.isAnonymousOrLocalGuest()
        },
        isCredentialed: @escaping @MainActor () -> Bool = {
            FirebaseAccountStateProvider.shared.currentAccountState(for: nil) == .signedIn
        },
        posture: @escaping @MainActor () -> ChildSessionPosture = {
            ChildSessionPostureCoordinator.shared.currentPosture
        },
        postureChanges: AnyPublisher<ChildSessionPosture, Never>? = nil
    ) {
        self.bridge = bridge
        self.analytics = analytics
        self.purchasesSuppressed = purchasesSuppressed
        self.isAnonymousOrLocalGuest = isAnonymousOrLocalGuest
        self.isCredentialed = isCredentialed
        self.posture = posture
        // A posture change re-renders the host, so an open locked-item popup shows the new offer.
        let changes = postureChanges
            ?? ChildSessionPostureCoordinator.shared.$currentPosture.eraseToAnyPublisher()
        postureCancellable = changes.dropFirst().sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// SRS L37: the button a locked item with this source offers this session.
    func lockedItemOffer(for source: AvatarUnlockSource) -> LockedItemOffer {
        LockedItemOfferPolicy.offer(
            source: source,
            isAnonymousOrLocalGuest: isAnonymousOrLocalGuest(),
            isCredentialed: isCredentialed(),
            posture: posture()
        )
    }

    /// SRS L37: the guest's line on a Gold or Royale item (a text key); nil otherwise.
    func lockedItemGuestNoteKey(for source: AvatarUnlockSource) -> String? {
        LockedItemOfferPolicy.guestNoteKey(source: source, offer: lockedItemOffer(for: source))
    }

    /// Unlock reason title for sheet/paywall header when presented from a locked avatar.
    var unlockReasonTitle: String {
        if case .tripLimit = context {
            return "Active trip limit reached".localized
        }
        if case .savedTripLimit = context {
            return "Saved trip limit reached".localized
        }
        if case .signUpToSaveTrips = context {
            return "Sign up to keep more saved trips".localized
        }
        if case .licenseStyle(let source) = context {
            switch source {
            case .gold: return "Gold member style".localized
            case .royale: return "Royale member style".localized
            default: return "Sign up to unlock".localized
            }
        }
        guard let source = unlockContext else { return "Upgrade to Premium".localized }
        switch source {
        case .guest: return "Available to everyone".localized
        case .signedUp: return "Sign up to unlock".localized
        case .gold: return "Gold member avatar".localized
        case .royale: return "Royale member avatar".localized
        case .family: return "Join a family to unlock".localized
        case .familyPass: return "Family Pass avatar".localized
        case .founder: return "Founder exclusive".localized
        case .lifetime: return "Lifetime entitlement".localized
        case .achievement: return "Achievement unlock".localized
        case .seasonal: return "Seasonal unlock".localized
        case .specialPromotion: return "Special promotion".localized
        // Not for sale (`LockedItemOfferPolicy` only explains it), so the paywall never opens for it.
        case .progression: return "Upgrade to Premium".localized
        }
    }

    /// Unlock reason message for paywall body when presented from locked avatar.
    var unlockReasonMessage: String {
        if case .tripLimit = context {
            return "Upgrade to keep more road trips active at once.".localized
        }
        if case .savedTripLimit = context {
            return "Upgrade to view older saved trips.".localized
        }
        if case .signUpToSaveTrips = context {
            return "Create an account to keep more saved trips visible across devices.".localized
        }
        if case .licenseStyle(let source) = context {
            switch source {
            case .gold: return "Upgrade to Gold to unlock this style and more.".localized
            case .royale: return "Upgrade to Royale for access to this style.".localized
            default: return "Create an account to use this style and keep your progress on every device.".localized
            }
        }
        guard let source = unlockContext else { return "Get more from RoadTrip Royale with premium features.".localized }
        switch source {
        case .signedUp: return "Create an account to use this avatar and keep your progress on every device.".localized
        case .gold: return "Upgrade to Gold to unlock this avatar and more.".localized
        case .royale: return "Upgrade to Royale for access to this avatar.".localized
        case .family: return "Join or create a family to unlock family avatars.".localized
        case .familyPass: return "Your family's organizer has Gold or Royale—you get Family Pass avatars!".localized
        case .founder: return "This avatar is for our founding members.".localized
        case .lifetime: return "This avatar unlocks with an eligible Lifetime entitlement.".localized
        case .achievement: return "This avatar unlocks by completing an achievement.".localized
        case .seasonal, .specialPromotion: return "This avatar is available through a limited-time offer.".localized
        case .guest: return "This avatar is available to everyone.".localized
        case .progression: return "Get more from RoadTrip Royale with premium features.".localized
        }
    }

    func setUnlockContext(_ source: AvatarUnlockSource?) {
        context = source.map { .avatar($0) } ?? .general
        objectWillChange.send()
    }

    func setLicenseStyleUnlockContext(_ source: AvatarUnlockSource) {
        context = .licenseStyle(source)
        objectWillChange.send()
    }

    func setTripLimitContext() {
        context = .tripLimit
        objectWillChange.send()
    }

    func setSavedTripLimitContext(isAnonymous: Bool) {
        context = isAnonymous ? .signUpToSaveTrips : .savedTripLimit
        objectWillChange.send()
    }

    func loadOfferings(source: String? = nil) async {
        isLoading = true
        errorMessage = nil
        analytics.log(.paywallViewed(source: source))
        defer { isLoading = false }
        await bridge.loadOfferings()
        packages = bridge.offerings
    }

    func purchase(packageId: String) async {
        // COPPA F-7 (FR-34) belt-and-braces beneath surface suppression: a child
        // session never initiates a purchase even if a paywall slipped through.
        guard !purchasesSuppressed() else { return }
        guard !isPurchasing else { return }
        isPurchasing = true
        errorMessage = nil
        analytics.log(.purchaseStarted(packageId: packageId))
        let success = await bridge.purchase(packageId: packageId)
        isPurchasing = false
        if success {
            analytics.log(.purchaseCompleted(packageId: packageId))
            packages = bridge.offerings
        } else {
            analytics.log(.purchaseFailed(packageId: packageId, error: "Purchase failed".localized))
            errorMessage = "Purchase failed. Please try again.".localized
        }
    }

    func restore() async {
        guard !isRestoring else { return }
        isRestoring = true
        errorMessage = nil
        analytics.log(.restoreStarted)
        let success = await bridge.restore()
        isRestoring = false
        if success {
            analytics.log(.restoreCompleted)
            packages = bridge.offerings
        } else {
            analytics.log(.restoreFailed(error: "Restore failed".localized))
            errorMessage = "No purchases to restore.".localized
        }
    }

    func dismiss() {
        analytics.log(.paywallDismissed)
    }

    func clearError() {
        errorMessage = nil
    }
}
