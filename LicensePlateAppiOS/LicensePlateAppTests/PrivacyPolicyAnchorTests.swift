//
//  PrivacyPolicyAnchorTests.swift
//  LicensePlateAppTests
//
//  FR-103(c) (F-21 slice 2): every consent card links to its own Privacy Policy section 12
//  subsection. These pin that every scope anchor is a scroll id the rendered PrivacyView
//  actually registers, and that each subsection's title and body resolve to real text in
//  the en, es and fr bundles (each loaded explicitly, see `ConsentTextBundles`).
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct PrivacyPolicyAnchorTests {

    @Test func everyScopeAnchorIsRegisteredInTheSectionList() {
        #expect(PrivacyView.sectionAnchors == ConsentScopePolicyAnchor.allCases)
        // And every scope's own anchor is among them.
        for scope in ConsentScopeId.allCases {
            #expect(PrivacyView.sectionAnchors.contains(scope.policyAnchor), "\(scope.rawValue)")
        }
    }

    /// The subsections are scroll targets by anchor; the other sections keep their titles
    /// as ids, so the existing "12. Children" deep link still lands.
    @Test func subsectionIdsAreTheAnchorsAndTheChildrenTitleStaysAnId() {
        let ids = PrivacyView.sections.map(\.id)
        for anchor in ConsentScopePolicyAnchor.allCases {
            #expect(ids.filter { $0 == anchor.rawValue }.count == 1, "\(anchor.rawValue)")
        }
        #expect(ids.contains(PrivacyView.childrenSectionTitle))
        #expect(Set(ids).count == ids.count)
    }

    /// 12.1–12.5 follow the section 12 title directly, in catalog order.
    @Test func subsectionsFollowTheChildrenSectionInCatalogOrder() throws {
        let sections = PrivacyView.sections
        let childrenIndex = try #require(
            sections.firstIndex { $0.title == PrivacyView.childrenSectionTitle }
        )
        let following = sections[(childrenIndex + 1)...].prefix(ConsentScopePolicyAnchor.allCases.count)
        #expect(following.map(\.anchor) == ConsentScopePolicyAnchor.allCases.map(Optional.some))
    }

    @Test func everySubsectionResolvesInEveryLanguage() throws {
        for subsection in PrivacyView.childrenSubsections {
            for language in ConsentTextBundles.languages {
                for key in [subsection.titleKey, subsection.bodyKey] {
                    let value = try ConsentTextBundles.value(for: key, language: language)
                    #expect(!value.isEmpty, "\(language) \(key)")
                    #expect(value != key, "\(language) \(key)")
                }
            }
        }
    }

    @Test func introAndHeaderDateResolveInEveryLanguage() throws {
        for language in ConsentTextBundles.languages {
            for key in [PrivacyView.childrenIntroBodyKey, PrivacyView.lastUpdatedKey] {
                let value = try ConsentTextBundles.value(for: key, language: language)
                #expect(!value.isEmpty, "\(language) \(key)")
                #expect(value != key, "\(language) \(key)")
            }
        }
        // 2026-12-11: section 9 gained the uses of crash reports and the install identifier
        // and how they are kept from other uses (SRS C13); the date moved with it.
        #expect(try ConsentTextBundles.value(for: PrivacyView.lastUpdatedKey, language: "en")
            == "Last updated: December 20, 2026")
        #expect(try ConsentTextBundles.value(for: PrivacyView.lastUpdatedKey, language: "es")
            == "Última actualización: 20 de diciembre de 2026")
        #expect(try ConsentTextBundles.value(for: PrivacyView.lastUpdatedKey, language: "fr")
            == "Dernière mise à jour : 20 décembre 2026")
    }

    /// The Terms print the same date as the website's Terms page: December 20, 2026.
    /// Owner rule of 2026-11-17: "update the date each time we update them but use today to
    /// start". Owner rule of 2026-12-03: website and app always say the same. Until 2026-12-03
    /// the app still printed August 8, 2026. A change of the Terms text moves this date on
    /// both sides in the same piece of work (2026-12-05: section 4's guest sentence moved it
    /// from November 17, 2026).
    @Test func termsDateMatchesTheWebsite() throws {
        #expect(try ConsentTextBundles.value(for: "Last updated: December 20, 2026", language: "en")
            == "Last updated: December 20, 2026")
        #expect(try ConsentTextBundles.value(for: "Last updated: December 20, 2026", language: "es")
            == "Última actualización: 20 de diciembre de 2026")
        #expect(try ConsentTextBundles.value(for: "Last updated: December 20, 2026", language: "fr")
            == "Dernière mise à jour : 20 décembre 2026")
    }
}
