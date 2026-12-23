//
//  AdEligibilityService.swift
//  LicensePlateApp
//
//  Step 18 — Free-tier ad eligibility. No SDK or UI work lives here.
//

import Foundation

enum AdSurface: String, CaseIterable {
    case combinedTripSetup = "combined_trip_setup"
    case tripSetup = "trip_setup"
    case travelLog = "travel_log"
    case tripSummary = "trip_summary"
}

@MainActor
final class AdEligibilityService {
    static let shared = AdEligibilityService(
        remoteConfig: RemoteConfigService.shared,
        effectiveTierProvider: { EntitlementService.shared.entitlementState(for: $0).effectiveTier },
        childPostureProvider: { ChildSessionPostureCoordinator.shared.currentPosture }
    )

    private let remoteConfig: RemoteConfigValueProviding
    private let effectiveTierProvider: (AppUser) -> UserTier
    private let childPostureProvider: @MainActor () -> ChildSessionPosture
    private let teenRulesProvider: @MainActor () -> TeenRules?
    private var loggedSignatures: Set<String> = []

    init(
        remoteConfig: RemoteConfigValueProviding,
        effectiveTierProvider: @escaping (AppUser) -> UserTier,
        childPostureProvider: @escaping @MainActor () -> ChildSessionPosture = {
            ChildSessionPostureCoordinator.shared.currentPosture
        },
        teenRulesProvider: @escaping @MainActor () -> TeenRules? = {
            ChildSessionPostureCoordinator.shared.currentTeenRules
        }
    ) {
        self.remoteConfig = remoteConfig
        self.effectiveTierProvider = effectiveTierProvider
        self.childPostureProvider = childPostureProvider
        self.teenRulesProvider = teenRulesProvider
    }

    func shouldShowAd(for surface: AdSurface, user: AppUser?) -> Bool {
        guard remoteConfig.bool(for: .adsEnabledFreeTier) else {
            logEligibility(surface: surface, eligible: false, reason: "remote_config_disabled")
            return false
        }
        // COPPA FR-19 (amended, D-6), fail-closed: ineligible whenever the session is
        // child-true, cached-true, ratcheted-anonymous, or unresolved. One generic
        // reason for all held states — never a child-identifying one (SRS §12).
        guard childPostureProvider().isAdDisplayEligible else {
            logEligibility(surface: surface, eligible: false, reason: "ads_policy_hold")
            return false
        }
        // SRS L125: a teen whose place says no ads (New York) is held the same way, with the
        // same generic reason (no new analytics value).
        guard TeenSwitchReads.adsAllowed(teenRulesProvider()) else {
            logEligibility(surface: surface, eligible: false, reason: "ads_policy_hold")
            return false
        }
        guard let user else {
            // Posture is fresh-confirmed non-child; a missing AppUser row is only a
            // UI-hydration gap, so keep the historical free-tier treatment.
            logEligibility(surface: surface, eligible: true, reason: "no_user_free_tier")
            return true
        }
        let eligible = effectiveTierProvider(user) < .gold
        logEligibility(surface: surface, eligible: eligible, reason: eligible ? "free_tier" : "premium_tier")
        return eligible
    }

    private func logEligibility(surface: AdSurface, eligible: Bool, reason: String) {
        let signature = "\(surface.rawValue)-\(eligible)-\(reason)"
        guard !loggedSignatures.contains(signature) else { return }
        loggedSignatures.insert(signature)
        AnalyticsService.shared.log(.adEligibilityEvaluated(surface: surface.rawValue, eligible: eligible, reason: reason))
    }
}
