//
//  EgressPlan.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S2 (v4 FR-102(b)): what one egress channel may do in one session
//  context.
//
//  `permitted` means "not blocked by egress policy" and nothing more.
//  `DeferredSDKStartupPolicy`'s age-gate and FR-74 cooldown timing terms are applied before
//  and outside the registry: a channel whose plan is `permitted` can still be held by them.
//

import Foundation

nonisolated enum EgressPlan: Equatable, Sendable {
    case blocked
    /// The channel may run, but never carrying any of these classes.
    case redacted(Set<PIClass>)
    case permitted

    var isBlocked: Bool { self == .blocked }

    /// Whether a send carrying `classes` is allowed under this plan.
    func allows(_ classes: Set<PIClass> = []) -> Bool {
        switch self {
        case .blocked: return false
        case .permitted: return true
        case .redacted(let withheld): return classes.isDisjoint(with: withheld)
        }
    }

    /// The fixture spelling: `blocked`, `permitted`, or `redacted:` followed by the
    /// withheld classes' raw values, sorted and comma-joined.
    var fixtureValue: String {
        switch self {
        case .blocked: return "blocked"
        case .permitted: return "permitted"
        case .redacted(let withheld):
            return "redacted:" + withheld.map(\.rawValue).sorted().joined(separator: ",")
        }
    }
}
