//
//  EgressTextSanitizerTests.swift
//  LicensePlateAppTests
//
//  COPPA F-62 slice S1 (v4 FR-102): the structural / free-text scrub, the adult-parity
//  pass-through pins, and the Crashlytics record as it leaves the device.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct EgressTextSanitizerTests {

    /// A Firebase Auth uid shape: exactly 28 ASCII alphanumerics.
    static let uid = "Xk3mP9qR2sT7vW1yZ4bC6dF8gH0j"
    static let firestoreRoot = "projects/roadtrip-royale-dev/databases/(default)/documents/"

    @Test func sentinelIsUidShaped() {
        #expect(Self.uid.count == 28)
        #expect(Self.uid.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }

    // MARK: - Path forms

    @Test func usersPathIsScrubbed() {
        let input = "No document to update: users/\(Self.uid)"
        #expect(EgressTextSanitizer.scrubStructure(input) == "No document to update: users/<id>")
        #expect(EgressTextSanitizer.scrubFreeText(input) == "No document to update: users/<id>")
    }

    @Test func fullFirestoreDocumentPathIsScrubbed() {
        let input = "No document to update: \(Self.firestoreRoot)users/\(Self.uid)"
        #expect(EgressTextSanitizer.scrubStructure(input) == "No document to update: <doc>/users/<id>")
    }

    @Test func nestedSubcollectionsAreScrubbedSegmentBySegment() {
        let input = "\(Self.firestoreRoot)families/fam_42/members/\(Self.uid)/private/guardianship"
        #expect(EgressTextSanitizer.scrubStructure(input) == "<doc>/families/<id>/members/<id>/private/<id>")
        let trip = "trip_sessions/3F2504E0-4F89-11D3-9A0C-0305E82C3301/pending/\(Self.uid)"
        #expect(EgressTextSanitizer.scrubStructure(trip) == "trip_sessions/<id>/pending/<id>")
    }

    @Test func everyListedCollectionIsScrubbed() {
        for collection in ["users", "families", "trips", "invites", "share_codes", "consent_requests",
                           "trip_sessions", "pending", "members", "private", "user_progression",
                           "public_lifetime_stats", "user_achievements", "participant_prefs",
                           "fairness_ack_watermarks", "friends", "activity_events", "trip_invites"] {
            #expect(EgressTextSanitizer.scrubStructure("at \(collection)/abc123 now") == "at \(collection)/<id> now")
        }
    }

    @Test func collectionRuleKeepsSentencePunctuationAndWordBoundaries() {
        #expect(EgressTextSanitizer.scrubStructure("Missing users/\(Self.uid).") == "Missing users/<id>.")
        #expect(EgressTextSanitizer.scrubStructure("path 'users/\(Self.uid)', retry") == "path 'users/<id>', retry")
        // A longer word ending in a collection name is not a collection.
        #expect(EgressTextSanitizer.scrubStructure("superusers/abc") == "superusers/abc")
        #expect(EgressTextSanitizer.scrubStructure("users/") == "users/")
        // A segment stops at `:?#=&|`, so the text after it survives.
        #expect(EgressTextSanitizer.scrubStructure("Document users/\(Self.uid): x") == "Document users/<id>: x")
        #expect(EgressTextSanitizer.scrubStructure("users/\(Self.uid)?a=b&c|d#e") == "users/<id>?a=b&c|d#e")
    }

    // MARK: - Emails

    @Test func emailsAreScrubbed() {
        #expect(EgressTextSanitizer.scrubStructure("sent to a.b+c@example.co.uk today") == "sent to <email> today")
        #expect(EgressTextSanitizer.scrubFreeText("parent@example.com, kid@example.org") == "<email>, <email>")
    }

    // MARK: - Uid-shaped token (free text only)

    @Test func bareUidInFreeTextIsScrubbed() {
        let input = "Permission denied for \(Self.uid) on write"
        #expect(EgressTextSanitizer.scrubFreeText(input) == "Permission denied for <id> on write")
        // Structural scrub alone leaves a bare token: the token rule is free-text only.
        #expect(EgressTextSanitizer.scrubStructure(input) == input)
    }

    @Test func tokenRuleIsExactlyTwentyEightAlphanumerics() {
        let twentyNine = Self.uid + "Q"
        let twentySeven = String(Self.uid.dropLast())
        #expect(EgressTextSanitizer.scrubFreeText("x \(twentyNine) y") == "x \(twentyNine) y")
        #expect(EgressTextSanitizer.scrubFreeText("x \(twentySeven) y") == "x \(twentySeven) y")
        #expect(EgressTextSanitizer.scrubFreeText("(\(Self.uid))") == "(<id>)")
        // Server-built ids glue the uid with `_` or `-`; the uid is still scrubbed.
        #expect(EgressTextSanitizer.scrubFreeText("kick_\(Self.uid)") == "kick_<id>")
        #expect(EgressTextSanitizer.scrubFreeText("coppa-left-x-\(Self.uid)") == "coppa-left-x-<id>")
        #expect(EgressTextSanitizer.scrubFreeText("x__\(Self.uid)") == "x__<id>")
        #expect(EgressTextSanitizer.scrubFreeText("collision: activity_events/kick_\(Self.uid)") == "collision: activity_events/<id>")
    }

    // MARK: - Adult-parity pass-through pins

    static let passThrough: [String] = [
        "3F2504E0-4F89-11D3-9A0C-0305E82C3301",          // trip_session_id
        "9C1B7E44-2D3A-4F6B-8E21-77A0C5D3B9F2",          // game_instance_id
        "E7D1A2B3-C4D5-4E6F-8A9B-0C1D2E3F4A5B",          // server_rejection_event_id / discovery id
        UUID().uuidString,
        "FIRFirestoreErrorDomain",
        "NSURLErrorDomain",
        "family_child_privacy_review",
        "travel_log",
        "$rc_annual",
        "$rc_monthly",
        "$rc_lifetime",
        "legacy",                                         // first_session_flow_variant (FirstSessionFlowVariant.legacy)
        "CA",
        "accepted",
        "42",
        "true",
        "trip_tracker_discovery",
        "fcm_token_register",
    ]

    @Test func adultValuesPassThroughByteIdentical() {
        for value in Self.passThrough {
            #expect(EgressTextSanitizer.scrubStructure(value) == value, "\(value)")
            #expect(EgressTextSanitizer.scrubFreeText(value) == value, "\(value)")
        }
    }

    // MARK: - Idempotence

    @Test func scrubbingTwiceEqualsOnce() {
        let inputs = Self.passThrough + [
            "No document to update: \(Self.firestoreRoot)users/\(Self.uid)",
            "families/f/members/\(Self.uid) mail a@b.co \(Self.uid).",
            String(repeating: "users/\(Self.uid) ", count: 20),
            String(repeating: " ", count: 72) + String(repeating: "A1", count: 20),
            "",
        ]
        for input in inputs {
            let structural = EgressTextSanitizer.scrubStructure(input)
            #expect(EgressTextSanitizer.scrubStructure(structural) == structural, "\(input)")
            let freeText = EgressTextSanitizer.scrubFreeText(input)
            #expect(EgressTextSanitizer.scrubFreeText(freeText) == freeText, "\(input)")
        }
    }

    // MARK: - Empty, long, non-ASCII

    @Test func emptyStringStaysEmpty() {
        #expect(EgressTextSanitizer.scrubStructure("") == "")
        #expect(EgressTextSanitizer.scrubFreeText("") == "")
    }

    @Test func freeTextIsCappedStructuralIsNot() {
        let long = String(repeating: "a ", count: 500)
        #expect(EgressTextSanitizer.scrubFreeText(long).count == EgressTextSanitizer.freeTextMaxLength)
        #expect(EgressTextSanitizer.freeTextMaxLength == 100)
        #expect(EgressTextSanitizer.scrubStructure(long) == long)
        #expect(EgressTextSanitizer.scrubFreeText(long, maxLength: 10) == "a a a a a ")
        // Scrubbed BEFORE the cut: a uid straddling the cap never leaks a prefix.
        let straddling = String(repeating: "x", count: 90) + " " + Self.uid
        let capped = EgressTextSanitizer.scrubFreeText(straddling)
        #expect(capped == String(repeating: "x", count: 90) + " <id>")
    }

    @Test func truncationNeverLeavesAFreshUidShapedTokenAtTheEnd() {
        // A 40-character run is not uid-shaped; cutting it to 28 at the cap would make one.
        let input = String(repeating: " ", count: 72) + String(repeating: "A1", count: 20)
        #expect(EgressTextSanitizer.scrubFreeText(input) == String(repeating: " ", count: 72) + "<id>")
    }

    @Test func nonASCIITextIsPreservedAroundScrubs() {
        let input = "Échec de l’écriture : users/\(Self.uid) — réessayez 🚗"
        #expect(EgressTextSanitizer.scrubStructure(input) == "Échec de l’écriture : users/<id> — réessayez 🚗")
        #expect(EgressTextSanitizer.scrubFreeText("ü\(Self.uid)ü") == "ü<id>ü")
        let accents = String(repeating: "é🚗", count: 80)
        let capped = EgressTextSanitizer.scrubFreeText(accents)
        #expect(capped.count == 100)
        #expect(accents.hasPrefix(capped))
    }

    // MARK: - sanitizedError

    @Test func sanitizedErrorKeepsDomainAndCodeAndDropsUserInfo() {
        let underlying = NSError(domain: "Inner", code: 1, userInfo: ["uid": Self.uid])
        let error = NSError(
            domain: "FIRFirestoreErrorDomain",
            code: 7,
            userInfo: [
                NSLocalizedDescriptionKey: "Missing permissions for \(Self.firestoreRoot)users/\(Self.uid) (\(Self.uid), a@b.com)",
                NSUnderlyingErrorKey: underlying,
                "path": "users/\(Self.uid)",
                "owner": Self.uid,
            ]
        )
        let sanitized = EgressTextSanitizer.sanitizedError(error)
        #expect(sanitized.domain == "FIRFirestoreErrorDomain")
        #expect(sanitized.code == 7)
        #expect(Set(sanitized.userInfo.keys) == [NSLocalizedDescriptionKey])
        #expect(sanitized.localizedDescription == "Missing permissions for <doc>/users/<id> (<id>, <email>)")
        #expect(!String(describing: sanitized).contains(Self.uid))
        #expect(!String(describing: sanitized.userInfo).contains(Self.uid))
    }

    @Test func sanitizedErrorKeepsASwiftErrorsBridgedDomainAndCode() {
        enum Boom: Error { case first, second }
        let bridged = Boom.second as NSError
        let sanitized = EgressTextSanitizer.sanitizedError(Boom.second)
        #expect(sanitized.domain == bridged.domain)
        #expect(sanitized.code == bridged.code)
    }

    @Test func sanitizedErrorDescriptionIsCappedAt1024() {
        let error = NSError(domain: "D", code: 0, userInfo: [NSLocalizedDescriptionKey: String(repeating: "z ", count: 2000)])
        #expect(EgressTextSanitizer.sanitizedError(error).localizedDescription.count == 1024)
    }

    // MARK: - CrashReportingService chokepoint

    @Test func crashRecordLeavesTheDeviceSanitized() {
        let error = NSError(
            domain: "FIRFirestoreErrorDomain",
            code: 5,
            userInfo: [NSLocalizedDescriptionKey: "No document: users/\(Self.uid)", "uid": Self.uid]
        )
        let outgoing = CrashReportingService.outgoingRecord(error: error, context: "fcm_token_register \(Self.uid)")
        #expect(outgoing.error.domain == "FIRFirestoreErrorDomain")
        #expect(outgoing.error.code == 5)
        #expect(outgoing.error.localizedDescription == "No document: users/<id>")
        #expect(Set(outgoing.error.userInfo.keys) == [NSLocalizedDescriptionKey])
        #expect(outgoing.context == "fcm_token_register <id>")
        #expect(CrashReportingService.outgoingRecord(error: error, context: "fcm_token_register").context == "fcm_token_register")
    }

    /// The live `record` sends `outgoingRecord`'s values, to Crashlytics and to the
    /// `crash_reporting_non_fatal_recorded` event alike.
    @Test func crashRecordUsesTheOutgoingRecord() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LicensePlateApp/Services/CrashReportingService.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let start = try #require(source.range(of: "func record(error: Error, context: String) {"))
        let rest = source[start.upperBound...]
        let body = rest[..<(rest.range(of: "\n    }\n")?.lowerBound ?? rest.endIndex)]
        let outgoing = try #require(body.range(of: "let outgoing = Self.outgoingRecord(error: error, context: context)"))
        let crashlytics = try #require(body.range(of: ".record(error: outgoing.error, userInfo: [\"context\": outgoing.context])"))
        let analytics = try #require(body.range(of: ".crashReportingNonFatalRecorded(context: outgoing.context)"))
        #expect(outgoing.upperBound < crashlytics.lowerBound)
        #expect(outgoing.upperBound < analytics.lowerBound)
    }
}
