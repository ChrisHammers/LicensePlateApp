//
//  EgressChannels.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S2 (v4 FR-102(a)(b)): every client egress channel, one caseless enum
//  each, numbered as in the F-62 design's channel registry.
//
//  Context columns used in the comments: A = confirmed adult; Cc = consented child;
//  Cu = unconsented child (any posture); R / U = ratcheted / unresolved with untrusted
//  location; Re / Ue = the same with OD-14b / OD-14 adult evidence (location trusted);
//  Cd? = `.childDirected` while the child service still reads not-a-child.
//
//  Scope terms are evaluated first and do not depend on posture. Every optional consent
//  scope is frozen, so no plan below can be opened by a scope today.
//
//  Nothing calls these plans at runtime in this slice; the live gates still decide.
//  `EgressPlanMatrixTests` pins each plan to a hand-typed table and cross-checks it against
//  those live gates.
//

import Foundation

// MARK: - Internal operations (FR-46 lets these start immediately)

/// 1. Firebase core and the installation id every Firebase SDK reports with. The id is
/// never deleted.
enum FirebaseInstallationsChannel: EgressChannel {
    static let channelId = "firebase_installations"
    static let declaredClasses: Set<PIClass> = [.persistentIdentifier, .deviceId]
    static let category = EgressCategory.internalOperations
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = ["FirebaseCore"]
    /// `Firebase` is the umbrella module the core product exposes. It re-exports every
    /// linked Firebase module, so a file importing only `Firebase` defeats the per-module
    /// attribution of the module tripwire.
    static let modules: Set<String> = ["FirebaseCore", "Firebase"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 2. Crash reports. The description and context are sanitized (`EgressTextSanitizer`,
/// slice S1) in every posture; that is a channel invariant, not a plan term.
enum CrashlyticsChannel: EgressChannel {
    static let channelId = "crashlytics"
    static let declaredClasses: Set<PIClass> = [.deviceId, .persistentIdentifier, .freeText]
    static let category = EgressCategory.internalOperations
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = ["FirebaseCrashlytics"]
    static let modules: Set<String> = ["FirebaseCrashlytics"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 3. App Check, backed by Apple App Attest / DeviceCheck.
enum AppCheckChannel: EgressChannel {
    static let channelId = "app_check"
    static let declaredClasses: Set<PIClass> = [.deviceId, .persistentIdentifier]
    static let category = EgressCategory.internalOperations
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = ["FirebaseAppCheck"]
    static let modules: Set<String> = ["FirebaseAppCheck"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 4. Remote Config fetches.
enum RemoteConfigChannel: EgressChannel {
    static let channelId = "remote_config"
    static let declaredClasses: Set<PIClass> = [.persistentIdentifier, .deviceId]
    static let category = EgressCategory.internalOperations
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = ["FirebaseRemoteConfig"]
    static let modules: Set<String> = ["FirebaseRemoteConfig"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

// MARK: - Third-party SDKs

/// 5. Firebase Analytics collection, events and user properties (FR-72(a)).
/// A permitted; a consented child only with the `analytics_internal` scope, which is
/// frozen, so Cc is blocked; everything else blocked.
enum FirebaseAnalyticsChannel: EgressChannel {
    static let channelId = "firebase_analytics"
    static let declaredClasses: Set<PIClass> = [
        .persistentIdentifier, .deviceId, .gameplayContent, .freeText, .purchaseHistory, .coarseLocation,
    ]
    static let category = EgressCategory.thirdPartySDK
    static let recipient = EgressRecipient.google
    /// The project links `FirebaseAnalyticsCore` (the design names it `FirebaseAnalytics`);
    /// the module it exposes is `FirebaseAnalytics`.
    static let sdkProducts: Set<String> = ["FirebaseAnalyticsCore"]
    static let modules: Set<String> = ["FirebaseAnalytics"]
    static func plan(for context: EgressContext) -> EgressPlan {
        switch context.scopes {
        case .notAChild:
            return context.posture == .confirmedNonChild ? .permitted : .blocked
        case .child:
            guard !context.scopes.isUnconsentedChild else { return .blocked }
            return context.posture == .childDirected && context.scopes.contains(.analyticsInternal)
                ? .permitted : .blocked
        }
    }
}

/// 6. Google Mobile Ads (FR-56, FR-19). A only. TFCD stays defense-in-depth.
enum AdMobChannel: EgressChannel {
    static let channelId = "admob"
    static let declaredClasses: Set<PIClass> = [.deviceId, .coarseLocation]
    static let category = EgressCategory.thirdPartySDK
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = ["GoogleMobileAds"]
    static let modules: Set<String> = ["GoogleMobileAds"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.confirmedAdultOnly(context) }
}

/// 7. RevenueCat `configure` / `identify` (FR-34, FR-57). A only.
enum RevenueCatClientChannel: EgressChannel {
    static let channelId = "revenuecat_client"
    static let declaredClasses: Set<PIClass> = [.persistentIdentifier, .purchaseHistory]
    static let category = EgressCategory.thirdPartySDK
    static let recipient = EgressRecipient.revenueCat
    static let sdkProducts: Set<String> = ["RevenueCat"]
    static let modules: Set<String> = ["RevenueCat"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.confirmedAdultOnly(context) }
}

/// 8. FCM token minting and APNs registration (FR-73). Reproduces today's
/// `startsMessaging && !isUnconsentedChild && (posture != .childDirected || isConsentedChild)`
/// term without its `startsMessaging` timing half, which stays in `DeferredSDKStartupPolicy`.
enum FirebaseMessagingChannel: EgressChannel {
    static let channelId = "firebase_messaging"
    static let declaredClasses: Set<PIClass> = [.persistentIdentifier, .deviceId]
    static let category = EgressCategory.thirdPartySDK
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = ["FirebaseMessaging"]
    static let modules: Set<String> = ["FirebaseMessaging"]
    static func plan(for context: EgressContext) -> EgressPlan {
        if context.scopes.isUnconsentedChild { return .blocked }
        // Positive consent evidence is required under `.childDirected`; this covers Cd?.
        if context.posture == .childDirected, !context.scopes.contains(.core) { return .blocked }
        return .permitted
    }
}

// MARK: - First-party cloud

/// 9. The session's own profile writes to Firestore (FR-27 keeps own-profile sync).
/// Declaration only: no gate reads this plan.
enum FirestoreProfileWritesChannel: EgressChannel {
    static let channelId = "firestore_profile_writes"
    static let declaredClasses: Set<PIClass> = [
        .userHandle, .onlineContact, .persistentIdentifier, .deviceId, .freeText,
    ]
    static let category = EgressCategory.firstPartyCloud
    static let recipient = EgressRecipient.ownProject
    static let sdkProducts: Set<String> = ["FirebaseFirestore", "FirebaseFirestoreCombine-Community"]
    static let modules: Set<String> = ["FirebaseFirestore"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 10. Gameplay event sync (FR-28, FR-76). An unconsented child is held in every posture
/// (queued, not dropped). Otherwise the location fields ride only with location trust.
enum GameplaySyncChannel: EgressChannel {
    static let channelId = "gameplay_sync"
    static let declaredClasses: Set<PIClass> = [
        .gameplayContent, .freeText, .persistentIdentifier, .deviceId, .preciseLocation,
    ]
    static let category = EgressCategory.firstPartyCloud
    static let recipient = EgressRecipient.ownProject
    static let sdkProducts: Set<String> = ["FirebaseFunctions", "FirebaseFirestore"]
    static let modules: Set<String> = ["FirebaseFunctions", "FirebaseFirestore"]
    static func plan(for context: EgressContext) -> EgressPlan {
        if context.scopes.isUnconsentedChild { return .blocked }
        return context.isLocationTrusted ? .permitted : .redacted([.preciseLocation])
    }
}

/// 11. Every other callable. Declaration only: the server guards decide.
enum CloudFunctionsCallablesChannel: EgressChannel {
    static let channelId = "cloud_functions_callables"
    static let declaredClasses: Set<PIClass> = [
        .persistentIdentifier, .deviceId, .gameplayContent, .freeText, .userHandle,
    ]
    static let category = EgressCategory.firstPartyCloud
    static let recipient = EgressRecipient.ownProject
    static let sdkProducts: Set<String> = ["FirebaseFunctions", "FirebaseFunctionsCombine-Community"]
    static let modules: Set<String> = ["FirebaseFunctions"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 12. The user-search query (FR-71). A only.
enum UserSearchChannel: EgressChannel {
    static let channelId = "user_search"
    static let declaredClasses: Set<PIClass> = [.freeText, .userHandle]
    static let category = EgressCategory.firstPartyCloud
    static let recipient = EgressRecipient.ownProject
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.confirmedAdultOnly(context) }
}

/// 13. Firebase Auth, Google Sign-In and Sign in with Apple. Declaration only. The recipient
/// is Google; Sign in with Apple (`AuthenticationServices`) also sends to Apple.
enum FirebaseAuthSignInChannel: EgressChannel {
    static let channelId = "firebase_auth_sign_in"
    static let declaredClasses: Set<PIClass> = [.onlineContact, .persistentIdentifier, .userHandle]
    static let category = EgressCategory.thirdPartySDK
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = [
        "FirebaseAuth", "FirebaseAuthCombine-Community", "GoogleSignIn", "GoogleSignInSwift",
    ]
    static let modules: Set<String> = ["FirebaseAuth", "GoogleSignIn", "GoogleSignInSwift", "AuthenticationServices"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 14. Google Maps (F-37, OD-6). A only; the DEBUG build and the provider switch stay in
/// `MapProviderPolicy`.
enum GoogleMapsChannel: EgressChannel {
    static let channelId = "google_maps"
    static let declaredClasses: Set<PIClass> = [.coarseLocation, .deviceId, .userHandle]
    static let category = EgressCategory.thirdPartySDK
    static let recipient = EgressRecipient.google
    static let sdkProducts: Set<String> = ["GoogleMaps", "GoogleMapsUtils"]
    static let modules: Set<String> = ["GoogleMaps", "GoogleMapsUtils"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.confirmedAdultOnly(context) }
}

// MARK: - Platform and on-device

/// 15. Apple MapKit tiles.
enum AppleMapKitChannel: EgressChannel {
    static let channelId = "apple_mapkit"
    static let declaredClasses: Set<PIClass> = [.coarseLocation]
    static let category = EgressCategory.platform
    static let recipient = EgressRecipient.apple
    static let modules: Set<String> = ["MapKit"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 16. Speech recognition, on device only (`requiresOnDeviceRecognition = true`,
/// source-pinned by `EgressTripwireTests`). Nothing leaves the device.
enum OnDeviceSpeechChannel: EgressChannel {
    static let channelId = "on_device_speech"
    static let declaredClasses: Set<PIClass> = []
    static let category = EgressCategory.localOnly
    static let recipient = EgressRecipient.none
    static let modules: Set<String> = ["Speech"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

// MARK: - Exports to a user-chosen destination

/// 17. The recap share sheet (FR-100). A only, the same answer as
/// `suppressesUnmanagedExits`.
enum TripSummaryShareSheetChannel: EgressChannel {
    static let channelId = "trip_summary_share_sheet"
    static let declaredClasses: Set<PIClass> = [.userHandle, .gameplayContent, .freeText]
    static let category = EgressCategory.export
    static let recipient = EgressRecipient.userChosenDestination
    static let modules: Set<String> = ["LinkPresentation"]
    static let exportSourceFiles: Set<String> = [
        "Views/Trips/TripSummaryView.swift",
        "Views/Trips/TripEndRecapHost.swift",
        "ViewModels/TravelLogViewModel.swift",
        "Views/Trips/TripSummaryShareCardView.swift",
        "Views/Trips/TripSummaryShareActivityItemSource.swift",
    ]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.confirmedAdultOnly(context) }
}

/// 17b. Saving the recap card to the photo library (F-35(d), owner-ruled 2026-09-01):
/// add-only, permitted in every context; it is what the button does when 17 is blocked.
/// Child names on the card are already `.export`-strict ("Player N").
enum TripSummaryPhotoSaveChannel: EgressChannel {
    static let channelId = "trip_summary_photo_save"
    static let declaredClasses: Set<PIClass> = [.gameplayContent, .freeText, .userHandle]
    static let category = EgressCategory.export
    static let recipient = EgressRecipient.userChosenDestination
    static let modules: Set<String> = ["Photos"]
    static let exportSourceFiles: Set<String> = ["Views/Trips/TripSummaryView.swift"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 18. The family share code: QR share sheet and clipboard copy (manager-only surface).
/// Declaration only.
enum FamilyShareCodeExportChannel: EgressChannel {
    static let channelId = "family_share_code_export"
    static let declaredClasses: Set<PIClass> = [.persistentIdentifier, .freeText]
    static let category = EgressCategory.export
    static let recipient = EgressRecipient.userChosenDestination
    static let exportSourceFiles: Set<String> = [
        "Views/Family/CreateFamilyShareCodeSheet.swift",
        "ViewModels/CreateFamilyShareCodeViewModel.swift",
    ]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 18b. The device-transfer code copied to the clipboard (guardian-operated). Declaration
/// only.
enum DeviceTransferCodeClipboardChannel: EgressChannel {
    static let channelId = "device_transfer_code_clipboard"
    static let declaredClasses: Set<PIClass> = [.persistentIdentifier]
    static let category = EgressCategory.export
    static let recipient = EgressRecipient.userChosenDestination
    static let exportSourceFiles: Set<String> = ["ViewModels/DeviceTransferViewModels.swift"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 19. The parent's child-data inventory export (FR-61).
enum ChildInventoryExportChannel: EgressChannel {
    static let channelId = "child_inventory_export"
    static let declaredClasses: Set<PIClass> = [.userHandle, .gameplayContent, .freeText]
    static let category = EgressCategory.export
    static let recipient = EgressRecipient.userChosenDestination
    static let exportSourceFiles: Set<String> = ["Views/Family/FamilyChildPrivacyView.swift"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

// MARK: - OS-mediated exits

/// 20. Help & About's support mail and App Store rows and the review prompt (FR-79). A only;
/// children keep the `childGateRow` replacements. The mail draft goes to a destination the
/// user's mail app sends; the App Store and review prompt go to Apple, the recipient
/// recorded here.
enum UnmanagedExitsChannel: EgressChannel {
    static let channelId = "unmanaged_exits"
    static let declaredClasses: Set<PIClass> = [.onlineContact]
    static let category = EgressCategory.osMediated
    static let recipient = EgressRecipient.apple
    static let modules: Set<String> = ["StoreKit"]
    static let exportSourceFiles: Set<String> = [
        "Views/App Settings/HelpAboutView.swift",
        "Services/ReviewPromptService.swift",
    ]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.confirmedAdultOnly(context) }
}

/// 20a. The consent block's policy citation links (guardian-facing). Our own links are
/// intercepted in-app; anything else goes to the system unchanged. Declaration only.
enum ConsentPolicyLinksChannel: EgressChannel {
    static let channelId = "consent_policy_links"
    static let declaredClasses: Set<PIClass> = []
    static let category = EgressCategory.osMediated
    static let recipient = EgressRecipient.userChosenDestination
    // `ConsentScopeCardList` opens the same in-app `rtr-legal://` policy anchors through
    // `openURL`; its hosts intercept them and present the in-app Privacy Policy.
    static let exportSourceFiles: Set<String> = [
        "Views/Family/FamilyChildConsentBlock.swift",
        "Views/Family/ConsentScopeCardList.swift",
    ]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 20b. The forced-update gate's App Store link.
enum AppUpdateStoreLinkChannel: EgressChannel {
    static let channelId = "app_update_store_link"
    static let declaredClasses: Set<PIClass> = []
    static let category = EgressCategory.osMediated
    static let recipient = EgressRecipient.apple
    static let exportSourceFiles: Set<String> = ["Services/AppUpdateGateService.swift"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 20c. The DEBUG-only XP progression export (share sheet and clipboard).
enum DebugXpExportChannel: EgressChannel {
    static let channelId = "debug_xp_export"
    static let declaredClasses: Set<PIClass> = [.gameplayContent, .persistentIdentifier]
    static let category = EgressCategory.export
    static let recipient = EgressRecipient.userChosenDestination
    static let exportSourceFiles: Set<String> = ["Views/Components/XpProgressionDebugExportButton.swift"]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}

/// 20d. Opening Settings.app (`UIApplication.openSettingsURLString` only; every `open(` in
/// these files is source-pinned to that URL by `EgressTripwireTests`).
enum OSSettingsLinkChannel: EgressChannel {
    static let channelId = "os_settings_link"
    static let declaredClasses: Set<PIClass> = []
    static let category = EgressCategory.localOnly
    static let recipient = EgressRecipient.apple
    static let exportSourceFiles: Set<String> = [
        "Views/App Settings/PrivacyPermissionsView.swift",
        "Views/Onboarding/OnboardingPermissionsView.swift",
        "Views/Trips/LicensePlateGameView.swift",
    ]
    static func plan(for context: EgressContext) -> EgressPlan { EgressPlanRule.always(context) }
}
