//
//  ConsentScopeSetDeferralTests.swift
//  LicensePlateAppTests
//
//  COPPA F-62 slice S2 (v4 FR-102(b)): `ConsentScopeSet.fromSessionState` hard-codes a
//  consented child's scopes to `ConsentScopeCatalog.launchSelection` instead of reading the
//  server's per-scope record. That is honest only while every scope other than core is
//  frozen. The deferral test below FAILS the day a scope un-freezes while the mapping is
//  still hard-coded: wire the server record (getParentalConsentStatus `currentScopes`)
//  into the scope set, then change this test.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct ConsentScopeSetDeferralTests {

    static let sourceURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("LicensePlateApp/Services/Egress/ConsentScopeSet.swift")

    /// The body of `fromSessionState`, read from the source.
    static func fromSessionStateBody() throws -> Substring {
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let start = try #require(source.range(of: "static func fromSessionState("))
        let rest = source[start.upperBound...]
        return rest[..<(rest.range(of: "\n    }\n")?.lowerBound ?? rest.endIndex)]
    }

    @Test func aScopeCannotUnfreezeWhileTheScopeSetIsHardCoded() throws {
        let body = try Self.fromSessionStateBody()
        #expect(body.contains("ConsentScopeCatalog.launchSelection"), "the source scan no longer finds the mapping")
        if body.contains("ConsentScopeCatalog.launchSelection") {
            for scope in ConsentScopeId.allCases where scope != .core {
                #expect(
                    scope.availability == .frozen,
                    "\(scope.rawValue) is no longer frozen but fromSessionState still ignores the server scope record"
                )
            }
        }
    }

    @Test func sessionStatesMapAsDocumented() {
        #expect(ConsentScopeSet.fromSessionState(.notChild) == .notAChild)
        #expect(ConsentScopeSet.fromSessionState(.unconsentedChild) == .child(granted: []))
        #expect(ConsentScopeSet.fromSessionState(.consentedChild) == .child(Set(ConsentScopeCatalog.launchSelection)))
        #expect(ConsentScopeSet.fromSessionState(.consentedChild) == .child(granted: [.core]))
    }

    @Test func frozenScopesAreNeverHeld() {
        let everything = Set(ConsentScopeId.allCases)
        #expect(ConsentScopeSet.child(everything) == .child(granted: [.core]))
        let direct = ConsentScopeSet.child(granted: everything)
        for scope in ConsentScopeId.allCases {
            #expect(direct.contains(scope) == (scope.availability != .frozen), "\(scope.rawValue)")
        }
        #expect(!ConsentScopeSet.notAChild.contains(.core))
    }

    @Test func unconsentedMeansAChildWithoutCore() {
        #expect(!ConsentScopeSet.notAChild.isUnconsentedChild)
        #expect(ConsentScopeSet.child([]).isUnconsentedChild)
        #expect(ConsentScopeSet.child(granted: [.analyticsInternal]).isUnconsentedChild)
        #expect(!ConsentScopeSet.child([.core]).isUnconsentedChild)
    }
}
