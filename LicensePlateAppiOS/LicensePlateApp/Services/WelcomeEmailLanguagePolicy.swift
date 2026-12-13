//
//  WelcomeEmailLanguagePolicy.swift
//  LicensePlateApp
//
//  L59 (pc01, owner 2026-12-12: "I want the app to send the language it finds"): the
//  welcome e-mail trigger (functions/src/welcomeEmail.ts) writes the e-mail in the language
//  stored as `language` on users/{uid}/private/contact — "en", "es" or "fr", anything else
//  is English. The app saves it with the e-mail address in the same merge write, never for
//  a child session (a value stored earlier is removed, but only by a write that happens
//  anyway).
//

import Foundation

enum WelcomeEmailLanguagePolicy {

    /// The field on users/{uid}/private/contact the welcome trigger reads.
    static let languageField = "language"

    enum Decision: Equatable {
        /// Write this value ("en", "es" or "fr").
        case write(String)
        /// Remove a value stored earlier (child session).
        case remove
        /// Neither write nor remove the field.
        case leaveAlone
    }

    /// - Parameters:
    ///   - writeCarriesEmail: the contact write already holds an e-mail address.
    ///   - isChildSession: `ChildRestrictedModeService.isChildAccountSession`.
    ///   - appLocalization: the localization the app is showing
    ///     (`FamilyChildStatusPayload.appLocalization`).
    static func decision(
        writeCarriesEmail: Bool,
        isChildSession: Bool,
        appLocalization: String?
    ) -> Decision {
        if isChildSession { return .remove }
        guard writeCarriesEmail else { return .leaveAlone }
        return .write(FamilyChildStatusPayload.noticeLanguage(forLocalization: appLocalization))
    }
}
