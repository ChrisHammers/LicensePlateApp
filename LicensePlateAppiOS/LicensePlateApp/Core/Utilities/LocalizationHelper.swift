//
//  LocalizationHelper.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 12/04/25.
//

import Foundation

extension String {
    /// Localized string using iOS native localization system
    /// iOS automatically uses the device language or the language set in the app's .lproj folders
    var localized: String {
        return NSLocalizedString(self, comment: "")
    }
    
    /// Localized string with format arguments. Formats with the running language's locale so a
    /// Localizable.stringsdict plural entry picks that language's form (French "0 jeu", not
    /// "0 jeux") even when the device's region format is in another language.
    func localized(_ arguments: CVarArg...) -> String {
        return String(format: NSLocalizedString(self, comment: ""), locale: LocalizationHelper.runningLocale, arguments: arguments)
    }
}

struct LocalizationHelper {
    /// The localization the app is showing its text in right now — the one iOS picked from the
    /// bundle's en / es / fr folders for this launch. Month names and plural rules follow it.
    static var runningLocalization: String? {
        Bundle.main.preferredLocalizations.first
    }

    static var runningLocale: Locale {
        Locale(identifier: runningLocalization ?? "en")
    }

    /// Localized standalone month name — formatter symbols, so no per-month strings ship in the
    /// catalogs. Shared by the age gate, the guardian's turns-13 picker and the child privacy
    /// view. `localization` defaults to the running one (owner report 2026-12-03: month names
    /// used to come from a language stored once at first launch and stayed English).
    static func monthName(_ month: Int, localization: String? = runningLocalization) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: localization ?? "en")
        let symbols = formatter.standaloneMonthSymbols ?? formatter.monthSymbols ?? []
        guard month >= 1, month <= symbols.count else { return String(month) }
        return symbols[month - 1]
    }
}
