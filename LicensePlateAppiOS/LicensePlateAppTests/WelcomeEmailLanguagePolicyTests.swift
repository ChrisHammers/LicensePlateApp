//
//  WelcomeEmailLanguagePolicyTests.swift
//  LicensePlateAppTests
//
//  L59 (pc01): the language saved with users/{uid}/private/contact for the welcome
//  e-mail. The values must match what functions/src/welcomeEmailCore.ts reads: "en", "es"
//  or "fr" under the field "language".
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct WelcomeEmailLanguagePolicyTests {

    @Test func theFieldIsTheOneTheWelcomeTriggerReads() {
        #expect(WelcomeEmailLanguagePolicy.languageField == "language")
    }

    @Test func anAdultWithAnEmailWritesTheAppLanguageInItsTwoLetterForm() {
        let cases: [(String?, String)] = [
            ("en", "en"),
            ("es-419", "es"),
            ("es", "es"),
            ("fr-CA", "fr"),
            ("fr", "fr"),
            ("de", "en"),
            (nil, "en")
        ]
        for (localization, expected) in cases {
            #expect(
                WelcomeEmailLanguagePolicy.decision(
                    writeCarriesEmail: true,
                    isChildSession: false,
                    appLocalization: localization
                ) == .write(expected)
            )
        }
    }

    @Test func aChildSessionRemovesTheLanguageWhateverTheWriteCarries() {
        for carriesEmail in [true, false] {
            for localization in ["en", "es-419", "fr-CA", nil] as [String?] {
                #expect(
                    WelcomeEmailLanguagePolicy.decision(
                        writeCarriesEmail: carriesEmail,
                        isChildSession: true,
                        appLocalization: localization
                    ) == .remove
                )
            }
        }
    }

    @Test func aWriteWithoutAnEmailLeavesTheLanguageAlone() {
        for localization in ["en", "es-419", "fr-CA", nil] as [String?] {
            #expect(
                WelcomeEmailLanguagePolicy.decision(
                    writeCarriesEmail: false,
                    isChildSession: false,
                    appLocalization: localization
                ) == .leaveAlone
            )
        }
    }
}
