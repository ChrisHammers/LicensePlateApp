//
//  MonthNameLocalizationTests.swift
//  LicensePlateAppTests
//
//  Owner report 2026-12-03: "the months of the year are in English" on Spanish and French
//  screens. Month names used to come from a language stored ONCE at first launch
//  (UserDefaults "appLanguage") instead of the language the app is showing its other text in.
//  These tests pin the month name to the running localization and prove the stale stored
//  value has no say, without changing the simulator's language.
//

import Foundation
import Testing
@testable import LicensePlateApp

@Suite(.serialized)
struct MonthNameLocalizationTests {

    /// The key the removed first-launch mechanism wrote. Set here only to prove it is ignored.
    private static let staleStoredLanguageKey = "appLanguage"

    private static func expectedMonthName(_ month: Int, localization: String?) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: localization ?? "en")
        let symbols = formatter.standaloneMonthSymbols ?? formatter.monthSymbols ?? []
        return symbols[month - 1]
    }

    /// A stored language that differs from the running one must not change the month name:
    /// the name follows `Bundle.main.preferredLocalizations.first`, like every other string.
    @Test func monthNameFollowsTheRunningLocalizationNotAStoredLanguage() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: Self.staleStoredLanguageKey)
        defer {
            if let saved { defaults.set(saved, forKey: Self.staleStoredLanguageKey) }
            else { defaults.removeObject(forKey: Self.staleStoredLanguageKey) }
        }

        let running = Bundle.main.preferredLocalizations.first
        let base = running?.lowercased().prefix(2) ?? "en"
        // Store a language the app is NOT running in.
        defaults.set(base == "es" ? "French" : "Spanish", forKey: Self.staleStoredLanguageKey)

        for month in [1, 6, 12] {
            #expect(LocalizationHelper.monthName(month) == Self.expectedMonthName(month, localization: running))
        }
    }

    /// The injectable seam: each shipped language gets its own month names.
    @Test(arguments: [
        ("en", 1, "January"), ("en", 12, "December"),
        ("es", 1, "enero"), ("es", 8, "agosto"),
        ("fr", 1, "janvier"), ("fr", 8, "août")
    ])
    func monthNameUsesTheGivenLocalization(localization: String, month: Int, expected: String) {
        #expect(LocalizationHelper.monthName(month, localization: localization) == expected)
    }

    @Test func outOfRangeMonthFallsBackToTheNumber() {
        #expect(LocalizationHelper.monthName(0, localization: "es") == "0")
        #expect(LocalizationHelper.monthName(13, localization: "fr") == "13")
    }
}
