//
//  ConsentScopeCatalogParityTests.swift
//  LicensePlateAppTests
//
//  FR-65 / FR-103: the consent scope catalog is pinned in BOTH runtimes — lattice
//  discipline. This suite pins the Swift `ConsentScopeId` / `ConsentScopeCatalog`
//  against the canonical fixture; the functions suite (`consentScopeParity.test.ts`)
//  byte-compares the two trees' copies and pins the TS constants against the same bytes.
//  Drift anywhere fails a suite.
//
//  The fixture is test-only and is read from the source tree via #filePath (the
//  AchievementEvaluatorParityTests precedent): no runtime code loads it, so a missing
//  file fails parity here rather than passing silently.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct ConsentScopeCatalogParityTests {

    private struct Catalog: Decodable {
        let schema: Int
        let consentTextVersion: String
        let scopes: [Scope]
    }

    private struct Scope: Decodable {
        let id: String
        let availability: String
        let practiceVersion: Int
        let policyAnchor: String
    }

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("ConsentScopeCatalog.v1.json")

    private func loadCanonicalCatalog() throws -> Catalog {
        let data = try Data(contentsOf: Self.fixtureURL)
        return try JSONDecoder().decode(Catalog.self, from: data)
    }

    @Test func fixtureDecodesAsSchemaOne() throws {
        let catalog = try loadCanonicalCatalog()
        #expect(catalog.schema == 1)
        #expect(catalog.scopes.count == ConsentScopeId.allCases.count)
    }

    @Test func idsAndOrderMatchTheCanonicalCatalog() throws {
        let catalog = try loadCanonicalCatalog()
        #expect(ConsentScopeId.allCases.map(\.rawValue) == catalog.scopes.map(\.id))
    }

    @Test func availabilityMatchesTheCanonicalCatalog() throws {
        let catalog = try loadCanonicalCatalog()
        #expect(
            ConsentScopeId.allCases.map(\.availability.rawValue) == catalog.scopes.map(\.availability)
        )
    }

    @Test func policyAnchorsMatchTheCanonicalCatalog() throws {
        let catalog = try loadCanonicalCatalog()
        #expect(
            ConsentScopeId.allCases.map(\.policyAnchor.rawValue) == catalog.scopes.map(\.policyAnchor)
        )
        // Every anchor belongs to exactly one scope.
        #expect(ConsentScopePolicyAnchor.allCases.map(\.rawValue).sorted()
            == catalog.scopes.map(\.policyAnchor).sorted())
    }

    @Test func consentTextVersionMatchesTheCanonicalCatalog() throws {
        let catalog = try loadCanonicalCatalog()
        #expect(ConsentScopeCatalog.consentTextVersion == catalog.consentTextVersion)
        // F-21 slice 2 (landed 2026-11-17): the scope cards, consent_ack and Privacy
        // section 12 text; bumped 2026-11-19 with the policy date (phone wording removed);
        // the 2026-11-24 and 2026-12-01 NP-2 wording (§12.1, §12.5 and the cards' join-request
        // exception) kept this label on the owner's word of 2026-12-01: nothing is released.
        // 2026-12-20 (the owner's rule): that exception ended; the label is the plain date of
        // the day the text last changed (the policy wording pass of that day).
        // 2026-12-23 (SRS L126): Privacy Policy section 12 gained the sentence on naming a
        // Captain; section 12 is consent text, so the label moved to that day (owner: "No
        // production accounts exist, so this is fine. We don't need to re-consent today.").
        // A literal pin, so a fixture edit alone cannot move it.
        #expect(ConsentScopeCatalog.consentTextVersion == "2026-12-23")
    }

    @Test func launchSelectionIsExactlyTheRequiredScopes() {
        #expect(ConsentScopeCatalog.launchSelection == [.core])
        #expect(
            ConsentScopeCatalog.launchSelection
                == ConsentScopeId.allCases.filter { $0.availability == .required }
        )
    }
}
