//
//  ConsentScopeSet.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S2 (v4 FR-102(b)): the consent-scope input to every egress plan.
//
//  The scope ids and their availability are `ConsentScopeId` / `ConsentScopeCatalog`
//  (F-21); this type only says which of them a session holds.
//
//  HONEST DEFERRAL: `fromSessionState` does not read the server's per-scope record
//  (`getParentalConsentStatus` `currentScopes`). A consented child is assumed to hold
//  exactly `ConsentScopeCatalog.launchSelection`, which is correct only while every
//  optional scope is frozen. `ConsentScopeSetDeferralTests` fails the day a scope other
//  than core stops being frozen while this is still hard-coded.
//

import Foundation

nonisolated enum ConsentScopeSet: Equatable, Sendable {
    /// The session is not a child's (or the child service is not configured yet).
    case notAChild
    /// A child session and the scopes its consent holds. Empty = unconsented.
    case child(granted: Set<ConsentScopeId>)

    /// The constructor to use: drops frozen scopes, so a frozen scope can never be granted.
    static func child(_ scopes: Set<ConsentScopeId>) -> ConsentScopeSet {
        .child(granted: scopes.filter { $0.availability != .frozen })
    }

    /// A child whose consent does not hold `core`, which covers "no consent at all".
    var isUnconsentedChild: Bool {
        guard case .child = self else { return false }
        return !contains(.core)
    }

    /// Whether the session holds `scope`. A frozen scope is never held, even when the case
    /// was built directly with it.
    func contains(_ scope: ConsentScopeId) -> Bool {
        guard case .child(let granted) = self, scope.availability != .frozen else { return false }
        return granted.contains(scope)
    }

    /// The live mapping from `ChildRestrictedModeService.childSessionState`. See the
    /// deferral note above: the consented case is the launch selection, not the server
    /// record.
    @MainActor
    static func fromSessionState(_ state: ChildRestrictedModeService.ChildSessionState) -> ConsentScopeSet {
        switch state {
        case .notChild: return .notAChild
        case .unconsentedChild: return .child([])
        case .consentedChild: return .child(Set(ConsentScopeCatalog.launchSelection))
        }
    }
}
