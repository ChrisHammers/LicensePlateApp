//
//  CallableRefusalReasonParityTests.swift
//  LicensePlateAppTests
//
//  2026-12-03 (owner: "Why would we want to lose detail on our errors?"): the server attaches a
//  stable `details.reason` to some friend, family, share-code and trip-invite refusals, and
//  `CallableServerErrorText.reasonMessageKeys` maps each one to a translated sentence. This
//  suite reads the server's list straight from the source tree via #filePath (the
//  ConsentScopeCatalogParityTests precedent) and fails when either side has a reason the other
//  lacks. A missing server file fails here rather than passing silently.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct CallableRefusalReasonParityTests {

    private static let functionsSource = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()              // LicensePlateAppTests
        .deletingLastPathComponent()              // LicensePlateAppiOS
        .appendingPathComponent("functions/src")

    private static func source(_ file: String) throws -> String {
        try String(contentsOf: functionsSource.appendingPathComponent(file), encoding: .utf8)
    }

    /// `export const NAME = "value";` → [NAME: value].
    private static func stringConstants(in text: String) throws -> [String: String] {
        let regex = try NSRegularExpression(
            pattern: #"export\s+const\s+([A-Z0-9_]+)\s*=\s*"([^"]*)"\s*;"#
        )
        var result: [String: String] = [:]
        let range = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: range) {
            guard let name = Range(match.range(at: 1), in: text),
                  let value = Range(match.range(at: 2), in: text) else { continue }
            result[String(text[name])] = String(text[value])
        }
        return result
    }

    /// The identifiers listed in `CALLABLE_REFUSAL_REASONS = [ … ]`.
    private static func listedIdentifiers(in text: String) throws -> [String] {
        let regex = try NSRegularExpression(
            pattern: #"export\s+const\s+CALLABLE_REFUSAL_REASONS\s*=\s*\[([^\]]*)\]"#
        )
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let body = Range(match.range(at: 1), in: text) else { return [] }
        return text[body]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func serverReasons() throws -> Set<String> {
        let text = try source("callableRefusalReasons.ts")
        let constants = try stringConstants(in: text)
        let listed = try listedIdentifiers(in: text)
        return Set(listed.compactMap { constants[$0] })
    }

    @Test func everyServerConstantIsInTheServersOwnList() throws {
        let text = try Self.source("callableRefusalReasons.ts")
        let constants = try Self.stringConstants(in: text)
        let listed = try Self.listedIdentifiers(in: text)
        #expect(!constants.isEmpty)
        #expect(Set(listed) == Set(constants.keys), "declared vs listed in CALLABLE_REFUSAL_REASONS")
    }

    @Test func theServerListAndTheAppTableHaveTheSameReasons() throws {
        let server = try Self.serverReasons()
        let app = Set(CallableServerErrorText.reasonMessageKeys.keys)
            .subtracting(CallableServerErrorText.codeScopedReasons)
        #expect(!server.isEmpty)
        #expect(server.subtracting(app).isEmpty, "server reasons with no app sentence: \(server.subtracting(app).sorted())")
        #expect(app.subtracting(server).isEmpty, "app reasons the server never sends: \(app.subtracting(server).sorted())")
    }

    /// The two reasons that predate `callableRefusalReasons.ts` live in their own server modules.
    @Test func theTwoOlderReasonsMatchTheirServerConstants() throws {
        let rateLimit = try Self.stringConstants(in: Self.source("inviteRateLimitCore.ts"))
        let transfer = try Self.stringConstants(in: Self.source("deviceTransferCore.ts"))
        #expect(rateLimit["INVITE_RATE_LIMITED_REASON"] == CallableServerErrorText.rateLimitedReason)
        #expect(transfer["DEVICE_TRANSFER_SIGNING_FAILED_REASON"] == CallableServerErrorText.transferSigningFailedReason)
        #expect(CallableServerErrorText.codeScopedReasons
            == [CallableServerErrorText.rateLimitedReason, CallableServerErrorText.transferSigningFailedReason])
    }
}
