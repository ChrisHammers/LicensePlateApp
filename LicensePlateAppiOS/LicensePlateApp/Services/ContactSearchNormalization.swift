//
//  ContactSearchNormalization.swift
//  LicensePlateApp
//
//  Client-side email normalization for private/contact + userNameLower.
//  N3 (owner 2026-11-18, "Delete it"): there is no phone path — nothing here normalizes or
//  writes a phone number.
//

import Foundation

enum ContactSearchNormalization {
    static func emailLower(_ email: String?) -> String? {
        guard let email = email?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty else {
            return nil
        }
        return email.lowercased()
    }

    static func userNameLower(_ userName: String) -> String {
        userName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Non-destructive `private/contact` merge fields.
    /// Omits a missing email (never writes null). Returns `nil` when there is nothing to write.
    static func privateContactMergeFields(email: String?) -> [String: String]? {
        var fields: [String: String] = [:]

        let trimmedEmail = email?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedEmail, !trimmedEmail.isEmpty {
            fields["email"] = trimmedEmail
            fields["emailLower"] = emailLower(trimmedEmail) ?? trimmedEmail.lowercased()
        }

        return fields.isEmpty ? nil : fields
    }
}
