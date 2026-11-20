//
//  EgressPlanMatrixTests.swift
//  LicensePlateAppTests
//
//  COPPA F-62 slice S2 (v4 FR-102(b)): every channel's plan, pinned twice.
//
//  1. A HAND-TYPED literal table, channel × context. It never calls an existing policy, so a
//     wrong change to either a channel or the table fails here. Review each cell against the
//     code, not against the channel.
//  2. A live cross-check: for every context a real session can reach, each channel that has
//     a live gate today must agree with that gate (DeferredSDKStartupPolicy.plan,
//     PushTokenEligibilityPolicy, MapProviderPolicy, the ChildSessionPosture predicates and
//     ChildLocationTrustPolicy.isLocationRestricted, the predicate the live location gate
//     reads). This keeps the registry from drifting from what ships while nothing calls it
//     yet. Two live terms exist only inside DeferredSDKStartupService and are retyped here,
//     each source-pinned below: messaging's childDirected half and the unwired analytics
//     scope seam.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct EgressPlanMatrixTests {

    // MARK: - Columns

    /// One context column. `isReachable` = a real session can be in this context today
    /// (the live cross-check runs only on these).
    struct Column {
        let key: String
        let context: EgressContext
        let isReachable: Bool
    }

    static let columns: [Column] = [
        // A — fresh-confirmed adult.
        Column(key: "A", context: .init(posture: .confirmedNonChild, scopes: .notAChild, isLocationTrusted: true), isReachable: true),
        // Cc — consented child.
        Column(key: "Cc", context: .init(posture: .childDirected, scopes: .child([.core]), isLocationTrusted: false), isReachable: true),
        // Cu at every posture.
        Column(key: "Cu.cd", context: .init(posture: .childDirected, scopes: .child([]), isLocationTrusted: false), isReachable: true),
        // A pre-uid under-13 guest on a ratcheted device.
        Column(key: "Cu.r", context: .init(posture: .ratchetedAnonymous, scopes: .child([]), isLocationTrusted: false), isReachable: true),
        // The pre-uid under-13 guest (ChildRestrictedModeService.childSessionState).
        Column(key: "Cu.u", context: .init(posture: .unresolved, scopes: .child([]), isLocationTrusted: false), isReachable: true),
        // Not reachable: a confirmed adult posture needs a fresh not-child read, and every
        // source of the unconsented-child state makes the posture `.childDirected` first.
        // Pinned so the registry is fail-closed even there.
        Column(key: "Cu.a", context: .init(posture: .confirmedNonChild, scopes: .child([]), isLocationTrusted: true), isReachable: false),
        Column(key: "R", context: .init(posture: .ratchetedAnonymous, scopes: .notAChild, isLocationTrusted: false), isReachable: true),
        Column(key: "Re", context: .init(posture: .ratchetedAnonymous, scopes: .notAChild, isLocationTrusted: true), isReachable: true),
        Column(key: "U", context: .init(posture: .unresolved, scopes: .notAChild, isLocationTrusted: false), isReachable: true),
        Column(key: "Ue", context: .init(posture: .unresolved, scopes: .notAChild, isLocationTrusted: true), isReachable: true),
        // Cd? — `.childDirected` while the child service is not configured yet (reads not-a-child).
        Column(key: "Cd?", context: .init(posture: .childDirected, scopes: .notAChild, isLocationTrusted: false), isReachable: true),
        // Au13 — a confirmed adult account on a device whose current epoch answered under-13.
        // Reachability is an inference (no repro); cross-checked anyway so the location
        // predicate cannot drift from the live gate, which withholds location here.
        Column(key: "Au13", context: .init(posture: .confirmedNonChild, scopes: .notAChild, isLocationTrusted: false), isReachable: true),
    ]

    // MARK: - The literal table

    private static let P = EgressPlan.permitted
    private static let B = EgressPlan.blocked
    /// Location withheld.
    private static let L = EgressPlan.redacted([.preciseLocation])

    /// Column order:          A   Cc  Cu.cd Cu.r Cu.u Cu.a R   Re  U   Ue  Cd? Au13
    static let expected: [String: [EgressPlan]] = [
        "firebase_installations":         [P, P, P, P, P, P, P, P, P, P, P, P],
        "crashlytics":                    [P, P, P, P, P, P, P, P, P, P, P, P],
        "app_check":                      [P, P, P, P, P, P, P, P, P, P, P, P],
        "remote_config":                  [P, P, P, P, P, P, P, P, P, P, P, P],
        "firebase_analytics":             [P, B, B, B, B, B, B, B, B, B, B, P],
        "admob":                          [P, B, B, B, B, B, B, B, B, B, B, P],
        "revenuecat_client":              [P, B, B, B, B, B, B, B, B, B, B, P],
        "firebase_messaging":             [P, P, B, B, B, B, P, P, P, P, B, P],
        "firestore_profile_writes":       [P, P, P, P, P, P, P, P, P, P, P, P],
        "gameplay_sync":                  [P, L, B, B, B, B, L, P, L, P, L, L],
        "cloud_functions_callables":      [P, P, P, P, P, P, P, P, P, P, P, P],
        "user_search":                    [P, B, B, B, B, B, B, B, B, B, B, P],
        "firebase_auth_sign_in":          [P, P, P, P, P, P, P, P, P, P, P, P],
        "google_maps":                    [P, B, B, B, B, B, B, B, B, B, B, P],
        "apple_mapkit":                   [P, P, P, P, P, P, P, P, P, P, P, P],
        "on_device_speech":               [P, P, P, P, P, P, P, P, P, P, P, P],
        "trip_summary_share_sheet":       [P, B, B, B, B, B, B, B, B, B, B, P],
        "trip_summary_photo_save":        [P, P, P, P, P, P, P, P, P, P, P, P],
        "family_share_code_export":       [P, P, P, P, P, P, P, P, P, P, P, P],
        "device_transfer_code_clipboard": [P, P, P, P, P, P, P, P, P, P, P, P],
        "child_inventory_export":         [P, P, P, P, P, P, P, P, P, P, P, P],
        "unmanaged_exits":                [P, B, B, B, B, B, B, B, B, B, B, P],
        "consent_policy_links":           [P, P, P, P, P, P, P, P, P, P, P, P],
        "app_update_store_link":          [P, P, P, P, P, P, P, P, P, P, P, P],
        "debug_xp_export":                [P, P, P, P, P, P, P, P, P, P, P, P],
        "os_settings_link":               [P, P, P, P, P, P, P, P, P, P, P, P],
    ]

    @Test func theTableCoversExactlyTheRegistry() {
        #expect(Set(Self.expected.keys) == Set(EgressRegistry.channels.map { $0.channelId }))
        #expect(EgressRegistry.channels.count == Self.expected.count, "duplicate channel id")
        for (id, row) in Self.expected {
            #expect(row.count == Self.columns.count, "row \(id)")
        }
    }

    @Test func everyChannelPlanMatchesTheLiteralTable() throws {
        for channel in EgressRegistry.channels {
            let row = try #require(Self.expected[channel.channelId], "no row for \(channel.channelId)")
            for (index, column) in Self.columns.enumerated() {
                #expect(
                    channel.plan(for: column.context) == row[index],
                    "\(channel.channelId) at \(column.key)"
                )
            }
        }
    }

    /// The fixture's named contexts are the same contexts as these columns.
    @Test func snapshotContextsAreTableColumns() {
        let byKey = Dictionary(uniqueKeysWithValues: Self.columns.map { ($0.key, $0.context) })
        let mapping: [String: String] = [
            "adult": "A",
            "consented_child": "Cc",
            "unconsented_child": "Cu.cd",
            "ratcheted": "R",
            "ratcheted_adult_evidence": "Re",
            "unresolved": "U",
            "unresolved_adult_evidence": "Ue",
            "unresolved_unconsented_child_answer": "Cu.u",
        ]
        #expect(Set(EgressRegistry.snapshotContexts.map(\.key)) == Set(mapping.keys))
        for (key, context) in EgressRegistry.snapshotContexts {
            #expect(byKey[mapping[key] ?? ""] == context, "\(key)")
        }
    }

    // MARK: - No representable scope set opens a child

    /// Every subset of scope ids, built both through the filtering constructor and directly
    /// (frozen ids included): no child context opens analytics, ads, purchases, the Google
    /// map, cross-family search or the share sheet, and gameplay sync never carries location
    /// without location trust.
    @Test func noRepresentableScopeSetOpensAChildContext() {
        let ids = ConsentScopeId.allCases
        let postures: [ChildSessionPosture] = [.childDirected, .ratchetedAnonymous, .unresolved, .confirmedNonChild]
        for mask in 0..<(1 << ids.count) {
            let subset = Set(ids.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
            for scopes in [ConsentScopeSet.child(subset), .child(granted: subset)] {
                for posture in postures {
                    for trusted in [false, true] {
                        let context = EgressContext(posture: posture, scopes: scopes, isLocationTrusted: trusted)
                        #expect(FirebaseAnalyticsChannel.plan(for: context) == .blocked, "analytics \(subset) \(posture)")
                        #expect(AdMobChannel.plan(for: context) == .blocked, "ads \(subset) \(posture)")
                        #expect(RevenueCatClientChannel.plan(for: context) == .blocked, "purchases \(subset) \(posture)")
                        #expect(GoogleMapsChannel.plan(for: context) == .blocked, "maps \(subset) \(posture)")
                        #expect(UserSearchChannel.plan(for: context) == .blocked, "search \(subset) \(posture)")
                        #expect(TripSummaryShareSheetChannel.plan(for: context) == .blocked, "share \(subset) \(posture)")
                        #expect(UnmanagedExitsChannel.plan(for: context) == .blocked, "exits \(subset) \(posture)")
                        if !trusted {
                            #expect(!GameplaySyncChannel.plan(for: context).allows([.preciseLocation]), "location \(subset) \(posture)")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Live cross-check

    /// What the live gates read for each reachable column.
    struct LiveInputs {
        let sessionState: ChildRestrictedModeService.ChildSessionState
        let locationTrust: ChildLocationTrustPolicy.Inputs
        var isUnconsentedChild: Bool {
            if case .unconsentedChild = sessionState { return true }
            return false
        }
        var isConsentedChild: Bool {
            if case .consentedChild = sessionState { return true }
            return false
        }
    }

    static let liveInputs: [String: LiveInputs] = [
        "A": LiveInputs(sessionState: .notChild, locationTrust: .init(posture: .confirmedNonChild)),
        "Cc": LiveInputs(sessionState: .consentedChild, locationTrust: .init(posture: .childDirected, cachedIsChildAccount: true)),
        "Cu.cd": LiveInputs(sessionState: .unconsentedChild, locationTrust: .init(posture: .childDirected, cachedIsChildAccount: true)),
        "Cu.r": LiveInputs(sessionState: .unconsentedChild, locationTrust: .init(posture: .ratchetedAnonymous, isDeviceRatcheted: true, isUnder13FlowAnswer: true)),
        "Cu.u": LiveInputs(sessionState: .unconsentedChild, locationTrust: .init(posture: .unresolved, isUnder13FlowAnswer: true)),
        "R": LiveInputs(sessionState: .notChild, locationTrust: .init(posture: .ratchetedAnonymous, isDeviceRatcheted: true)),
        "Re": LiveInputs(sessionState: .notChild, locationTrust: .init(posture: .ratchetedAnonymous, isDeviceRatcheted: true, isAdultDeviceAnswer: true)),
        "U": LiveInputs(sessionState: .notChild, locationTrust: .init(posture: .unresolved)),
        "Ue": LiveInputs(sessionState: .notChild, locationTrust: .init(posture: .unresolved, isAdultDeviceAnswer: true)),
        "Cd?": LiveInputs(sessionState: .notChild, locationTrust: .init(posture: .childDirected, cachedIsChildAccount: true)),
        "Au13": LiveInputs(sessionState: .notChild, locationTrust: .init(posture: .confirmedNonChild, isUnder13FlowAnswer: true)),
    ]

    @Test func everyReachableColumnHasLiveInputs() {
        #expect(Set(Self.columns.filter(\.isReachable).map(\.key)) == Set(Self.liveInputs.keys))
    }

    /// The column's scopes and location trust are what the live sources produce.
    @Test func columnInputsAreWhatTheLiveSourcesProduce() throws {
        for column in Self.columns where column.isReachable {
            let live = try #require(Self.liveInputs[column.key])
            #expect(live.locationTrust.posture == column.context.posture, "\(column.key)")
            #expect(
                !ChildLocationTrustPolicy.isLocationRestricted(live.locationTrust) == column.context.isLocationTrusted,
                "location trust \(column.key)"
            )
            // Cd? is the one column whose scopes are NOT the session-state mapping of a child:
            // the service reads `.notChild` while the posture already says child.
            #expect(ConsentScopeSet.fromSessionState(live.sessionState) == column.context.scopes, "scopes \(column.key)")
        }
    }

    @Test func registryAgreesWithEveryLiveGate() throws {
        for column in Self.columns where column.isReachable {
            let live = try #require(Self.liveInputs[column.key])
            let context = column.context
            let posture = context.posture
            // Timing terms (age gate, provenance, cooldown, Firebase/RevenueCat configured)
            // are set to "released": they stay outside the registry.
            let startup = DeferredSDKStartupPolicy.plan(
                isAgeGateResolved: true,
                hasAccountProvenance: true,
                posture: posture,
                isFirebaseConfigured: true,
                hasPurchasesAPIKey: true,
                isUnconsentedChild: live.isUnconsentedChild,
                isConsentedChildAnalyticsScopeGranted: false
            )
            let messaging = PushTokenEligibilityPolicy.allowsTokenRegistration(
                startsMessaging: true,
                isUnconsentedChild: live.isUnconsentedChild
            ) && (posture != .childDirected || live.isConsentedChild)
            let googleMap = MapProviderPolicy.effectiveProvider(
                storedRaw: AppMapProvider.google.rawValue,
                posture: posture,
                isDebugBuild: true
            ) == .google

            #expect(!FirebaseAnalyticsChannel.plan(for: context).isBlocked == startup.startsAnalyticsCollection, "analytics \(column.key)")
            #expect(!AdMobChannel.plan(for: context).isBlocked == startup.startsAds, "ads \(column.key)")
            #expect(!AdMobChannel.plan(for: context).isBlocked == posture.isAdDisplayEligible, "ad display \(column.key)")
            #expect(!RevenueCatClientChannel.plan(for: context).isBlocked == startup.startsPurchases, "purchases \(column.key)")
            #expect(!RevenueCatClientChannel.plan(for: context).isBlocked == !posture.suppressesPurchases, "purchase surfaces \(column.key)")
            #expect(!FirebaseMessagingChannel.plan(for: context).isBlocked == messaging, "messaging \(column.key)")
            #expect(!GoogleMapsChannel.plan(for: context).isBlocked == googleMap, "google maps \(column.key)")
            #expect(!UserSearchChannel.plan(for: context).isBlocked == !posture.suppressesUserSearch, "search \(column.key)")
            #expect(!UnmanagedExitsChannel.plan(for: context).isBlocked == !posture.suppressesUnmanagedExits, "exits \(column.key)")
            #expect(!TripSummaryShareSheetChannel.plan(for: context).isBlocked == !posture.suppressesUnmanagedExits, "share \(column.key)")
            // isGameplayCloudSyncPaused == isRestrictedUnconsentedChild (source-pinned below).
            #expect(GameplaySyncChannel.plan(for: context).isBlocked == live.isUnconsentedChild, "sync hold \(column.key)")
            if !live.isUnconsentedChild {
                #expect(
                    GameplaySyncChannel.plan(for: context).allows([.preciseLocation])
                        == !ChildLocationTrustPolicy.isLocationRestricted(live.locationTrust),
                    "sync location \(column.key)"
                )
            }
        }
    }

    /// The sync hold the cross-check mirrors is still exactly the unconsented-child state.
    @Test func gameplaySyncHoldIsStillTheUnconsentedChildState() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LicensePlateApp/Services/ChildRestrictedModeService.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let start = try #require(source.range(of: "var isGameplayCloudSyncPaused: Bool {"))
        let rest = source[start.upperBound...]
        let body = rest[..<(rest.range(of: "}")?.lowerBound ?? rest.endIndex)]
        #expect(body.trimmingCharacters(in: .whitespacesAndNewlines) == "isRestrictedUnconsentedChild")
    }

    /// The messaging and analytics terms the cross-check retypes are still the live code:
    /// messaging's childDirected half follows the eligibility call, and `live()` leaves the
    /// analytics scope seam at its `false` default.
    @Test func startupTermsTheCrossCheckRetypesAreStillLive() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LicensePlateApp/Services/DeferredSDKStartupService.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let collapsed = source.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(collapsed.contains(
            "let allowsMessaging = PushTokenEligibilityPolicy.allowsTokenRegistration( startsMessaging: plan.startsMessaging, isUnconsentedChild: deps.isUnconsentedChild() ) && (posture != .childDirected || deps.isConsentedChild())"
        ))
        #expect(collapsed.contains("var isConsentedChildAnalyticsScopeGranted: () -> Bool = { false }"))
        let liveStart = try #require(source.range(of: "static func live() -> Dependencies {"))
        let liveRest = source[liveStart.upperBound...]
        let liveBody = liveRest[..<(liveRest.range(of: "private var deps: Dependencies")?.lowerBound ?? liveRest.endIndex)]
        #expect(!liveBody.contains("isConsentedChildAnalyticsScopeGranted"))
    }

    // MARK: - Plan values

    @Test func planAllowsAndFixtureSpelling() {
        #expect(!EgressPlan.blocked.allows())
        #expect(EgressPlan.permitted.allows([.preciseLocation, .userHandle]))
        #expect(Self.L.allows([.gameplayContent]))
        #expect(!Self.L.allows([.gameplayContent, .preciseLocation]))
        #expect(EgressPlan.blocked.fixtureValue == "blocked")
        #expect(EgressPlan.permitted.fixtureValue == "permitted")
        #expect(EgressPlan.redacted([.userHandle, .preciseLocation]).fixtureValue == "redacted:precise_location,user_handle")
    }

    /// The location-free overload is fail-closed on location.
    @Test func locationFreeOverloadTreatsLocationAsUntrusted() {
        #expect(GameplaySyncChannel.plan(for: .confirmedNonChild, scopes: .notAChild) == Self.L)
        #expect(GoogleMapsChannel.plan(for: .confirmedNonChild, scopes: .notAChild) == .permitted)
    }
}
