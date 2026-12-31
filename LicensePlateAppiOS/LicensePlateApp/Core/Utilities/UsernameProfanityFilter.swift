//
//  UsernameProfanityFilter.swift
//  LicensePlateApp
//

import Foundation

/// Local FCC-style profanity check for usernames across English, Spanish, and French.
enum UsernameProfanityFilter {
    /// Returns `true` when the username contains a blocked term in any supported language.
    static func containsProfanity(_ username: String) -> Bool {
        let normalized = normalizedForScan(username)
        guard !normalized.isEmpty else { return false }
        return blockedTerms.contains { normalized.contains($0) }
    }

  private static let blockedTerms: [String] = {
        let english = [
            "asshole", "bastard", "bitch", "bollocks", "cocksucker", "cunt",
            "fuck", "motherfucker", "piss", "pussy", "shit", "slut", "tits",
            "twat", "wanker", "whore"
        ]
        let spanish = [
            "cabron", "carajo", "cojones", "coño", "cono", "gilipollas", "joder",
            "maricon", "mierda", "pendejo", "polla", "puta", "puto", "verga", "zorra"
        ]
        let french = [
            "bite", "bordel", "chiasse", "connard", "connasse", "couille", "encule",
            "foutre", "merde", "nique", "putain", "pute", "salope"
        ]
        return (english + spanish + french).map { normalizedForScan($0) }
    }()

    private static func normalizedForScan(_ value: String) -> String {
        let folded = value.lowercased().folding(options: .diacriticInsensitive, locale: .current)
        let leet = applyLeetSubstitutions(folded)
        return leet.unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private static func applyLeetSubstitutions(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count)

        for character in value {
            switch character {
            case "@", "4":
                result.append("a")
            case "3":
                result.append("e")
            case "1", "!":
                result.append("i")
            case "0":
                result.append("o")
            case "5", "$":
                result.append("s")
            case "7":
                result.append("t")
            default:
                result.append(character)
            }
        }

        return result
    }
}

enum UsernameValidation {
    enum Failure {
        case empty
        case tooShort
        case tooLong
        case invalidCharacters
        case looksLikePhoneNumber
        case profanity
    }

    /// FR-80 (F-36): the client-side mirror of the `firestore.rules`
    /// `isValidUserNameFormat` charset and shape rules. The two must accept and
    /// reject the SAME set of names — the server rule was built to reject exactly
    /// what the client rejects, no stronger — so a change to either side must touch
    /// both (and `UsernameValidationTests` pins the parity fixtures). Owner-found
    /// 2026-09-07: without this mirror, a spaced username passed the client, the
    /// local-first UI kept it, and the server denied the mirror write silently.
    /// The longest user name, in characters: one number for the check below and for the name
    /// fields, which stop at it (`UsernameFieldLimit`). The Firestore rule says `{3,24}`, and
    /// the sentence `tooLongMessage` names the number in three languages.
    static let maxLength = 24

    /// The sentence a name field shows when it has refused a character past `maxLength`. The
    /// same sentence the submit check gives (`AuthError.usernameValidationFailure(.tooLong)`).
    static var tooLongMessage: String {
        "Usernames can have at most 24 characters.".localized
    }

    private static let allowedFormat = "^[A-Za-z0-9_.-]+$"
    private static let bareDigitRun = "^[0-9]{7,24}$"
    private static let phoneShape = "^[0-9]{3}[.-]?[0-9]{3}[.-]?[0-9]{4}$"

    static func trimmed(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func failure(for raw: String) -> Failure? {
        let trimmed = trimmed(raw)
        if trimmed.isEmpty { return .empty }
        if trimmed.count < 3 { return .tooShort }
        if trimmed.count > maxLength { return .tooLong }
        if trimmed.range(of: allowedFormat, options: .regularExpression) == nil {
            return .invalidCharacters
        }
        if trimmed.range(of: bareDigitRun, options: .regularExpression) != nil
            || trimmed.range(of: phoneShape, options: .regularExpression) != nil {
            return .looksLikePhoneNumber
        }
        if UsernameProfanityFilter.containsProfanity(trimmed) { return .profanity }
        return nil
    }
}

/// What a name field keeps of the text it is given, and whether it shows its red notice
/// (SRS L147, owner 2026-12-31: "stop it at 24 and do a little red helper label that goes away
/// when less"; his choice B: the red shows only after a character was refused).
///
/// The field never holds more than `maxLength` characters. The notice starts when a typed or
/// pasted text was cut, stays while the field is full, and ends as soon as the text is shorter
/// than `maxLength`. A name typed to exactly `maxLength` and left there shows no notice: it is a
/// valid name. Characters are counted as `UsernameValidation.failure(for:)` counts them.
struct UsernameFieldLimit: Equatable {
    let text: String
    let showsNotice: Bool

    static func apply(
        to raw: String,
        noticeShown: Bool,
        maxLength: Int = UsernameValidation.maxLength
    ) -> UsernameFieldLimit {
        if raw.count > maxLength {
            return UsernameFieldLimit(text: String(raw.prefix(maxLength)), showsNotice: true)
        }
        return UsernameFieldLimit(text: raw, showsNotice: noticeShown && raw.count == maxLength)
    }
}
