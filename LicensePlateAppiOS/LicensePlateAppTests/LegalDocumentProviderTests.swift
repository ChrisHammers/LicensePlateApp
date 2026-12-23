//
//  LegalDocumentProviderTests.swift
//  LicensePlateAppTests
//
//  SRS L133: a Privacy Policy, Terms of Service or Safe Driving text published in Remote
//  Config replaces the compiled text only when it is newer and complete in English,
//  Spanish and French; anything else keeps the compiled text. Also: the dates sent with a
//  parent's consent, and that the new-consent switch is read but changes nothing.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct LegalDocumentProviderTests {

    // MARK: - Fixtures

    private func sections(for kind: LegalDocumentKind, dropAnchor: String? = nil) -> [[String: Any]] {
        var sections: [[String: Any]] = [
            ["id": "1", "title": "1. First", "body": "First body."]
        ]
        for anchor in kind.requiredAnchors where anchor != dropAnchor {
            sections.append(["id": "a-\(anchor)", "anchor": anchor, "title": "T \(anchor)", "body": "B \(anchor)"])
        }
        sections.append(["id": "list", "title": "If you're the driver:", "bullets": ["One.", "Two."]])
        return sections
    }

    private func json(
        kind: LegalDocumentKind,
        version: String = "2027-01-15",
        languages: [String] = ["en", "es", "fr"],
        extra: [String: Any] = [:],
        mutateLanguage: ((String, inout [String: Any]) -> Void)? = nil
    ) -> String {
        var texts: [String: Any] = [:]
        for language in languages {
            var text: [String: Any] = [
                "lastUpdated": "Last updated (\(language)): January 15, 2027",
                "sections": sections(for: kind)
            ]
            mutateLanguage?(language, &text)
            texts[language] = text
        }
        var document: [String: Any] = ["version": version, "languages": texts]
        for (key, value) in extra { document[key] = value }
        let data = try! JSONSerialization.data(withJSONObject: document)
        return String(data: data, encoding: .utf8)!
    }

    // MARK: - What is accepted

    @Test func aNewerCompleteDocumentIsAcceptedForEveryKind() {
        for kind in LegalDocumentKind.allCases {
            let document = LegalDocumentPolicy.accepted(json: json(kind: kind), kind: kind)
            #expect(document?.version == "2027-01-15", "\(kind.rawValue)")
            #expect(document?.languages.count == 3, "\(kind.rawValue)")
        }
    }

    @Test func anEmptyOrBrokenValueKeepsTheCompiledText() {
        for kind in LegalDocumentKind.allCases {
            #expect(LegalDocumentPolicy.accepted(json: "", kind: kind) == nil)
            #expect(LegalDocumentPolicy.accepted(json: "not json", kind: kind) == nil)
            #expect(LegalDocumentPolicy.accepted(json: "{}", kind: kind) == nil)
            #expect(LegalDocumentPolicy.accepted(json: "{\"version\":\"2027-01-15\"}", kind: kind) == nil)
        }
    }

    /// A build that carries a newer policy is never set back by an older document, and a
    /// document of the compiled text's own day changes nothing.
    @Test func onlyADateNewerThanTheCompiledTextReplacesIt() {
        for kind in LegalDocumentKind.allCases {
            #expect(LegalDocumentPolicy.accepted(json: json(kind: kind, version: kind.compiledVersion), kind: kind) == nil)
            #expect(LegalDocumentPolicy.accepted(json: json(kind: kind, version: "2020-01-01"), kind: kind) == nil)
            for bad in ["2027-1-15", "2027-02-30", "tomorrow", "2027-01-15T00:00:00Z", ""] {
                #expect(LegalDocumentPolicy.accepted(json: json(kind: kind, version: bad), kind: kind) == nil, "\(bad)")
            }
        }
    }

    @Test func aMissingLanguageDropsTheWholeDocument() {
        for missing in LegalDocumentPolicy.requiredLanguages {
            let languages = LegalDocumentPolicy.requiredLanguages.filter { $0 != missing }
            let value = json(kind: .termsOfService, languages: languages)
            #expect(LegalDocumentPolicy.accepted(json: value, kind: .termsOfService) == nil, "\(missing)")
        }
    }

    /// The consent cards jump to section 12 and its five parts, and to Terms section 2. A
    /// document without one of those places, in any one language, is not used.
    @Test func aMissingJumpTargetInOneLanguageDropsTheWholeDocument() {
        for kind in LegalDocumentKind.allCases {
            for anchor in kind.requiredAnchors {
                let value = json(kind: kind) { language, text in
                    if language == "fr" { text["sections"] = self.sections(for: kind, dropAnchor: anchor) }
                }
                #expect(LegalDocumentPolicy.accepted(json: value, kind: kind) == nil, "\(kind.rawValue) \(anchor)")
            }
        }
        #expect(LegalDocumentKind.privacyPolicy.requiredAnchors.count == 1 + ConsentScopePolicyAnchor.allCases.count)
        #expect(LegalDocumentKind.safeDriving.requiredAnchors.isEmpty)
    }

    @Test func incompleteTextsAreRefused() {
        // No sections.
        var value = json(kind: .termsOfService) { language, text in
            if language == "es" { text["sections"] = [[String: Any]]() }
        }
        #expect(LegalDocumentPolicy.accepted(json: value, kind: .termsOfService) == nil)
        // A section with no text at all.
        value = json(kind: .safeDriving) { _, text in
            text["sections"] = [["id": "1", "title": " ", "body": ""]]
        }
        #expect(LegalDocumentPolicy.accepted(json: value, kind: .safeDriving) == nil)
        // An empty bullet.
        value = json(kind: .safeDriving) { _, text in
            text["sections"] = [["id": "1", "title": "T", "bullets": ["One.", " "]]]
        }
        #expect(LegalDocumentPolicy.accepted(json: value, kind: .safeDriving) == nil)
        // Two sections with one scroll id.
        value = json(kind: .safeDriving) { _, text in
            text["sections"] = [["id": "1", "title": "A"], ["id": "1", "title": "B"]]
        }
        #expect(LegalDocumentPolicy.accepted(json: value, kind: .safeDriving) == nil)
        // The two policies need their "Last updated" line; Safe Driving shows none.
        for kind in LegalDocumentKind.allCases {
            value = json(kind: kind) { language, text in
                if language == "en" { text["lastUpdated"] = nil }
            }
            #expect((LegalDocumentPolicy.accepted(json: value, kind: kind) == nil) == kind.showsLastUpdated, "\(kind.rawValue)")
        }
    }

    @Test func theLowestConsentVersionMustBeADateNotAfterTheVersion() {
        let kind = LegalDocumentKind.privacyPolicy
        #expect(LegalDocumentPolicy.accepted(json: json(kind: kind, extra: ["minimumConsentVersion": "2027-01-15"]), kind: kind) != nil)
        #expect(LegalDocumentPolicy.accepted(json: json(kind: kind, extra: ["minimumConsentVersion": "2026-12-23"]), kind: kind) != nil)
        #expect(LegalDocumentPolicy.accepted(json: json(kind: kind, extra: ["minimumConsentVersion": "2027-01-16"]), kind: kind) == nil)
        #expect(LegalDocumentPolicy.accepted(json: json(kind: kind, extra: ["minimumConsentVersion": "soon"]), kind: kind) == nil)
    }

    @Test func plainDates() {
        #expect(LegalDocumentPolicy.isPlainDate("2027-01-15"))
        #expect(LegalDocumentPolicy.isPlainDate("2028-02-29"))
        #expect(!LegalDocumentPolicy.isPlainDate("2027-02-29"))
        #expect(!LegalDocumentPolicy.isPlainDate("2027-13-01"))
        #expect(!LegalDocumentPolicy.isPlainDate("27-01-15"))
        #expect(!LegalDocumentPolicy.isPlainDate("2027/01/15"))
    }

    @Test func languageKeys() {
        #expect(LegalDocumentPolicy.languageKey(forLocalization: "es-419") == "es")
        #expect(LegalDocumentPolicy.languageKey(forLocalization: "fr-CA") == "fr")
        #expect(LegalDocumentPolicy.languageKey(forLocalization: "fr_CA") == "fr")
        #expect(LegalDocumentPolicy.languageKey(forLocalization: "en") == "en")
        #expect(LegalDocumentPolicy.languageKey(forLocalization: "de") == "en")
        #expect(LegalDocumentPolicy.languageKey(forLocalization: nil) == "en")
    }

    // MARK: - The provider

    @Test func withNothingPublishedTheCompiledTextAndItsDatesAreUsed() {
        let provider = LegalDocumentProvider()
        for kind in LegalDocumentKind.allCases {
            #expect(provider.text(for: kind, localization: "en") == nil)
            #expect(provider.shownVersion(for: kind) == kind.compiledVersion)
            #expect(!provider.reconsentRequired(for: kind))
            #expect(provider.minimumConsentVersion(for: kind) == nil)
        }
        #expect(provider.shownPolicyVersions == [
            "privacyPolicy": LegalDocumentKind.privacyPolicy.compiledVersion,
            "termsOfService": LegalDocumentKind.termsOfService.compiledVersion
        ])
    }

    @Test func aPublishedDocumentIsShownInTheAppLanguageAndItsDateIsSentAtConsent() {
        let provider = LegalDocumentProvider()
        provider.refresh(kind: .privacyPolicy, json: json(kind: .privacyPolicy))
        #expect(provider.text(for: .privacyPolicy, localization: "es-419")?.lastUpdated == "Last updated (es): January 15, 2027")
        #expect(provider.text(for: .privacyPolicy, localization: "fr-CA")?.lastUpdated == "Last updated (fr): January 15, 2027")
        #expect(provider.text(for: .privacyPolicy, localization: "de")?.lastUpdated == "Last updated (en): January 15, 2027")
        // Only the Privacy Policy was published: the Terms keep their compiled date.
        #expect(provider.shownPolicyVersions == [
            "privacyPolicy": "2027-01-15",
            "termsOfService": LegalDocumentKind.termsOfService.compiledVersion
        ])
        #expect(provider.text(for: .termsOfService, localization: "en") == nil)
    }

    /// A later value that is empty or refused puts the compiled text back: the owner can
    /// take a published text away again.
    @Test func aRefusedOrEmptyValueAfterAGoodOnePutsTheCompiledTextBack() {
        let provider = LegalDocumentProvider()
        provider.refresh(kind: .termsOfService, json: json(kind: .termsOfService))
        #expect(provider.shownVersion(for: .termsOfService) == "2027-01-15")
        provider.refresh(kind: .termsOfService, json: "{ broken")
        #expect(provider.shownVersion(for: .termsOfService) == LegalDocumentKind.termsOfService.compiledVersion)
        provider.refresh(kind: .termsOfService, json: json(kind: .termsOfService))
        provider.refresh(kind: .termsOfService, json: "")
        #expect(provider.text(for: .termsOfService, localization: "en") == nil)
    }

    /// The owner's word (2026-12-23): "add the flag, but don't make the app use it". The
    /// switch and the lowest version are read and kept; the shown text and the dates sent
    /// are the same with and without them.
    @Test func theNewConsentSwitchIsReadAndChangesNothing() {
        let plain = LegalDocumentProvider()
        plain.refresh(kind: .privacyPolicy, json: json(kind: .privacyPolicy))
        let flagged = LegalDocumentProvider()
        flagged.refresh(kind: .privacyPolicy, json: json(
            kind: .privacyPolicy,
            extra: ["reconsentRequired": true, "minimumConsentVersion": "2027-01-15"]
        ))
        #expect(flagged.reconsentRequired(for: .privacyPolicy))
        #expect(flagged.minimumConsentVersion(for: .privacyPolicy) == "2027-01-15")
        #expect(!plain.reconsentRequired(for: .privacyPolicy))
        #expect(flagged.text(for: .privacyPolicy, localization: "en") == plain.text(for: .privacyPolicy, localization: "en"))
        #expect(flagged.shownPolicyVersions == plain.shownPolicyVersions)
    }

    @Test func sectionsScrollByAnchorAndBulletsJoinTheBody() {
        let anchored = LegalDocumentSection(id: "12", anchor: LegalDocumentAnchor.privacyChildren, title: "12. Children", body: "Body.")
        #expect(anchored.scrollId == "children")
        #expect(LegalDocumentSection(id: "3", title: "T").scrollId == "3")
        #expect(LegalDocumentSection(id: "3", body: "Body.", bullets: ["One.", "Two."]).bodyWithBullets == "Body.\n• One.\n• Two.")
        #expect(LegalDocumentSection(id: "3", bullets: ["One."]).bodyWithBullets == "• One.")
        #expect(LegalDocumentSection(id: "3", body: "Body.").bodyWithBullets == "Body.")
    }

    // MARK: - Remote Config

    @Test func theThreeKeysDefaultToEmptySoTheCompiledTextIsShown() {
        let defaults = RemoteConfigDefaultsProvider()
        for kind in LegalDocumentKind.allCases {
            #expect(defaults.string(for: kind.remoteConfigKey).isEmpty)
        }
        #expect(Set(LegalDocumentKind.allCases.map(\.remoteConfigKey.rawValue)) == [
            "legal_privacy_policy_v1", "legal_terms_of_service_v1", "legal_safe_driving_v1"
        ])
    }

    // MARK: - The consent payload

    @Test func aChildConsentCarriesTheShownPolicyDatesAndNothingElseDoes() {
        let consent = ChildConsentDraft(consentAcknowledged: true, guardianAffirmed: true, expectedAgeOutYearMonth: 203_001)
        let set = FamilyChildStatusPayload.setChild(familyId: "fam", memberUserId: "kid", consent: consent)
        #expect(set["shownPolicyVersions"] as? [String: String] == LegalDocumentProvider.shared.shownPolicyVersions)
        #expect(Set((set["shownPolicyVersions"] as? [String: String] ?? [:]).keys) == ["privacyPolicy", "termsOfService"])

        let clear = FamilyChildStatusPayload.clearChild(familyId: "fam", memberUserId: "kid", correctionReason: ChildStatusCorrectionReason.allCases[0])
        #expect(clear["shownPolicyVersions"] == nil)
    }
}
