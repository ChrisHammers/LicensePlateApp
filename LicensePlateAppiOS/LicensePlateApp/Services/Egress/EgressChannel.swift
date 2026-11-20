//
//  EgressChannel.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S2 (v4 FR-102(a)(b), FR-107): one way personal information can leave
//  the device, declared once.
//
//  A channel states who receives the data, which classes it can carry, which SPM products
//  and modules implement it, which source files open a user-chosen exit for it, and a PURE
//  plan as a function of `EgressContext`. The plan never reads live state; slice S3's gate
//  supplies the context.
//

import Foundation

nonisolated enum EgressCategory: String, Codable, CaseIterable, Sendable {
    case thirdPartySDK
    case internalOperations
    case firstPartyCloud
    case export
    case osMediated
    case platform
    case localOnly
}

nonisolated enum EgressRecipient: String, Codable, CaseIterable, Sendable {
    case google
    case apple
    case revenueCat
    case resend
    case ownProject
    case userChosenDestination
    case none
}

protocol EgressChannel {
    /// Stable snake_case id. Also the suffix of the inventory string keys (slice S10).
    static var channelId: String { get }
    static var declaredClasses: Set<PIClass> { get }
    static var category: EgressCategory { get }
    static var recipient: EgressRecipient { get }
    /// Localization key of the parent-facing purpose line. The strings land with slice S10;
    /// nothing resolves this key yet.
    static var purposeKey: String { get }
    /// SPM product names (as `project.pbxproj` spells them) that implement this channel.
    static var sdkProducts: Set<String> { get }
    /// Swift module names whose `import` belongs to this channel.
    static var modules: Set<String> { get }
    /// Source files, relative to the `LicensePlateApp` folder, that open a share sheet,
    /// clipboard, photo library, URL or review prompt for this channel.
    static var exportSourceFiles: Set<String> { get }
    static func plan(for context: EgressContext) -> EgressPlan
}

extension EgressChannel {
    static var purposeKey: String { "family.child_privacy.egress.\(channelId).purpose" }
    static var sdkProducts: Set<String> { [] }
    static var modules: Set<String> { [] }
    static var exportSourceFiles: Set<String> { [] }

    /// For channels that ignore location. Fail-closed: location is untrusted here.
    static func plan(for posture: ChildSessionPosture, scopes: ConsentScopeSet) -> EgressPlan {
        plan(for: EgressContext(posture: posture, scopes: scopes, isLocationTrusted: false))
    }
}

/// Shared plan shapes, so each channel states which rule it follows instead of restating it.
enum EgressPlanRule {
    /// Not blocked by egress policy in any context.
    static func always(_ context: EgressContext) -> EgressPlan { .permitted }

    /// FR-19 strict asymmetric trust: a fresh-confirmed adult only. A child scope set
    /// blocks first, whatever the posture says.
    static func confirmedAdultOnly(_ context: EgressContext) -> EgressPlan {
        guard context.scopes == .notAChild else { return .blocked }
        return context.posture == .confirmedNonChild ? .permitted : .blocked
    }
}
