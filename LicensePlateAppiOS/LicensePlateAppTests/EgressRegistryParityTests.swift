//
//  EgressRegistryParityTests.swift
//  LicensePlateAppTests
//
//  COPPA F-62 slice S2 (v4 FR-102(e)): `egressRegistry.v1.json` is CHECKED-IN DATA, read
//  from the source tree via #filePath (the ConsentScopeCatalogParityTests precedent). This
//  suite compares `EgressRegistry.snapshot()` against it and NEVER writes the file. On a
//  difference it prints the current snapshot, so a human reviews the change and pastes it;
//  every registry change is a visible fixture diff. Slice S10 copies the same bytes into
//  the functions tree for the parental inventory.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct EgressRegistryParityTests {

    struct Fixture: Decodable {
        let schema: Int
        /// Channel id → the test suites the channel's declared classes depend on.
        let invariants: [String: [String]]
        /// `functions/src/payloadKeys.ts` allowlist key → PIClass raw value
        /// (checked by EgressTripwireTests).
        let gameplayPayloadKeyClasses: [String: String]
        let channels: [EgressRegistryEntry]
    }

    static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    static let fixtureURL = testsDir.appendingPathComponent("egressRegistry.v1.json")

    static func loadFixture() throws -> Fixture {
        try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: fixtureURL))
    }

    @Test func fixtureIsSchemaOne() throws {
        #expect(try Self.loadFixture().schema == 1)
    }

    @Test func snapshotEqualsTheCheckedInFixture() throws {
        let fixture = try Self.loadFixture()
        let snapshot = EgressRegistry.snapshot()
        if snapshot != fixture.channels {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let text = (try? encoder.encode(snapshot)).flatMap { String(data: $0, encoding: .utf8) } ?? "<encode failed>"
            print("[EgressRegistryParityTests] registry snapshot differs from egressRegistry.v1.json; review and paste as \"channels\":\n\(text)")
        }
        #expect(snapshot.map(\.id) == fixture.channels.map(\.id))
        for (current, recorded) in zip(snapshot, fixture.channels) {
            #expect(current == recorded, "\(current.id)")
        }
    }

    @Test func channelIdsAreUniqueSnakeCase() {
        let ids = EgressRegistry.channels.map { $0.channelId }
        #expect(Set(ids).count == ids.count)
        for id in ids {
            #expect(id.range(of: "^[a-z][a-z0-9_]*$", options: .regularExpression) != nil, "\(id)")
            #expect(EgressRegistry.channel(id: id)?.channelId == id)
        }
        #expect(EgressRegistry.channel(id: "no_such_channel") == nil)
    }

    /// Each invariant names a channel that exists and a test suite file that exists.
    @Test func invariantsNameRealChannelsAndSuites() throws {
        let fixture = try Self.loadFixture()
        #expect(!fixture.invariants.isEmpty)
        for (channelId, suites) in fixture.invariants {
            #expect(EgressRegistry.channel(id: channelId) != nil, "\(channelId)")
            #expect(!suites.isEmpty, "\(channelId)")
            for suite in suites {
                let file = Self.testsDir.appendingPathComponent("\(suite).swift")
                #expect(FileManager.default.fileExists(atPath: file.path), "\(channelId): \(suite)")
            }
        }
    }
}
