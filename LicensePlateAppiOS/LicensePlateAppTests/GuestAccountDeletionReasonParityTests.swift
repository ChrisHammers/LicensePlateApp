//
//  GuestAccountDeletionReasonParityTests.swift
//  LicensePlateAppTests
//
//  Guest account deletion (owner 2026-12-05): the `deleteGuestAccount` callable attaches a
//  `details.reason` to two of its refusals, and `GuestAccountDeletionPolicy.reasonErrors` maps
//  each to its own sentence. This suite reads functions/src/guestAccountDeletionCore.ts via
//  #filePath (the CallableRefusalReasonParityTests precedent), collects every string literal
//  that starts with "guest_deletion_", and fails when either side has a reason the other
//  lacks. A missing server file fails here rather than passing silently. The child refusal is
//  the shared FR-24 sentence with NO reason, so it has no entry on either side.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct GuestAccountDeletionReasonParityTests {

    private static let coreFile = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()              // LicensePlateAppTests
        .deletingLastPathComponent()              // LicensePlateAppiOS
        .appendingPathComponent("functions/src/guestAccountDeletionCore.ts")

    private static func serverReasons() throws -> Set<String> {
        let text = try String(contentsOf: coreFile, encoding: .utf8)
        let regex = try NSRegularExpression(pattern: #""(guest_deletion_[a-z0-9_]+)""#)
        let range = NSRange(text.startIndex..., in: text)
        return Set(regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        })
    }

    @Test func theServerFileAndTheAppTableHaveTheSameReasons() throws {
        let server = try Self.serverReasons()
        let app = Set(GuestAccountDeletionPolicy.reasonErrors.keys)
        #expect(!server.isEmpty)
        #expect(server.subtracting(app).isEmpty, "server reasons with no app sentence: \(server.subtracting(app).sorted())")
        #expect(app.subtracting(server).isEmpty, "app reasons the server never sends: \(app.subtracting(server).sorted())")
    }

    @Test func theContractHasExactlyTheTwoReasons() throws {
        #expect(try Self.serverReasons() == [
            "guest_deletion_confirmation_required",
            "guest_deletion_registered_account",
        ])
    }
}
