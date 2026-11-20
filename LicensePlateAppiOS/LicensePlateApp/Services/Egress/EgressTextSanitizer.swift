//
//  EgressTextSanitizer.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S1 (v4 FR-102): the text scrub at the two diagnostic egress
//  chokepoints, `AnalyticsService.log` and `CrashReportingService.record`.
//
//  Call sites pass `error.localizedDescription` / `String(describing: error)` into analytics
//  parameters and Crashlytics records, and a Firestore error can embed a document path such
//  as `…/documents/users/<uid>`. The scrub is applied at the chokepoints, never at the call
//  sites, and it is the SAME for every session posture: nothing here knows or asks whether
//  the session is a child's.
//
//  Two strengths:
//   - `scrubStructure` — document roots, `collection/<segment>` forms and email addresses.
//     Applied to every String value analytics sends. It is structural only, so adult-facing
//     ids (trip / game / discovery UUIDs), error domains, screen names and package ids pass
//     through byte-identical.
//   - `scrubFreeText` — `scrubStructure` plus the uid-shaped token rule (exactly 28 ASCII
//     alphanumerics with no alphanumeric neighbour, the Firebase Auth uid shape) and truncation. Applied only
//     to the free-text analytics keys in `freeTextParameterKeys` and to the Crashlytics
//     description and context, because a bare-token rule would eat legitimate ids elsewhere.
//

import Foundation

nonisolated enum EgressTextSanitizer {

    /// The analytics parameter keys whose values are free text built from an error
    /// description. Enumerated by hand from `AnalyticsService.Event.parameters`; a new
    /// free-text key must be added here, or it gets the structural scrub only.
    static let freeTextParameterKeys: Set<String> = ["error", "error_summary"]

    /// Free-text cap. Also the Firebase Analytics limit on a parameter value's length.
    static let freeTextMaxLength = 100

    /// Cap on the scrubbed description of an error sent to Crashlytics.
    static let errorDescriptionMaxLength = 1024

    // MARK: - Scrubs

    /// Replaces Firestore document roots (`projects/<p>/databases/<d>/documents/` →
    /// `<doc>/`), `collection/<segment>` forms for the app's collections
    /// (`users/abc` → `users/<id>`) and email addresses (→ `<email>`). Idempotent.
    static func scrubStructure(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var result = replacing(documentRoot, in: text, with: "<doc>/")
        result = replacing(collectionSegment, in: result, with: "$1/<id>")
        result = replacing(emailAddress, in: result, with: "<email>")
        return result
    }

    /// `scrubStructure`, then uid-shaped tokens (→ `<id>`), then truncation to `maxLength`
    /// characters. The token rule runs again after truncation, so a cut can never leave a
    /// fresh uid-shaped token at the end; the result is idempotent.
    static func scrubFreeText(_ text: String, maxLength: Int = freeTextMaxLength) -> String {
        guard !text.isEmpty else { return text }
        let scrubbed = replacing(uidShapedToken, in: scrubStructure(text), with: "<id>")
        guard scrubbed.count > maxLength else { return scrubbed }
        return replacing(uidShapedToken, in: String(scrubbed.prefix(maxLength)), with: "<id>")
    }

    /// The error as Crashlytics receives it: domain and code kept, the description
    /// free-text scrubbed, every other `userInfo` entry dropped (an underlying error or a
    /// Firestore path can ride in `userInfo`).
    static func sanitizedError(_ error: Error) -> NSError {
        let nsError = error as NSError
        return NSError(
            domain: nsError.domain,
            code: nsError.code,
            userInfo: [
                NSLocalizedDescriptionKey: scrubFreeText(
                    nsError.localizedDescription,
                    maxLength: errorDescriptionMaxLength
                )
            ]
        )
    }

    // MARK: - Patterns

    private static let documentRoot = pattern(#"projects/[^\s/]+/databases/[^\s/]+/documents/"#)

    /// The design's collections plus the app's uid-keyed and uid-derived ones. The segment
    /// never starts with `<` (so a placeholder is not re-matched), never ends with `.` (so a
    /// sentence's closing period survives) and stops at `:?#=&|` (so trailing text survives).
    private static let collectionSegment = pattern(
        #"(?<![A-Za-z0-9_])(users|families|trips|invites|share_codes|consent_requests|trip_sessions|pending|members|private|user_progression|public_lifetime_stats|user_achievements|participant_prefs|fairness_ack_watermarks|friends|activity_events|trip_invites)/(?:[^\s/"'`,;()\[\]{}<>:?#=&|]*[^\s/"'`,;()\[\]{}<>:?#=&|.])"#
    )

    private static let emailAddress = pattern(#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#)

    /// Only an alphanumeric neighbour disqualifies a run: ids glued to a uid with `_` or `-`
    /// (`kick_<uid>`, `coppa-left-x-<uid>`, `<sessionId>__<uid>`) still lose the uid. UUID
    /// groups are at most 12 characters, so they never match.
    private static let uidShapedToken = pattern(#"(?<![A-Za-z0-9])[A-Za-z0-9]{28}(?![A-Za-z0-9])"#)

    private static func pattern(_ source: String) -> NSRegularExpression {
        // The sources are literals; a malformed one is a programmer error caught by the tests.
        try! NSRegularExpression(pattern: source)
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: template
        )
    }
}
