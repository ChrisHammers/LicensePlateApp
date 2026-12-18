//
//  AppPrefsWriteShapeTests.swift
//  LicensePlateAppTests
//
//  SRS L108: the two account-default writers must save NESTED maps under `appPrefs`, the
//  shape both readers (the app's fetches and the server's seed,
//  functions/src/tripParticipantPrefs.ts) look for. With `setData` a dotted key is a literal
//  field name, so the old `"appPrefs.gameDefaults"` key wrote a field nobody reads.
//
//  No Firestore here: the writers send exactly `UserRepository.…MergePayload(_:)` and the
//  fetches parse with `UserRepository.…FetchResult(from:)`, so the round trip through those
//  four functions is the round trip through the user record.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct AppPrefsWriteShapeTests {

    private let game = UserRepository.GameDefaults(
        includeUS: false,
        includeCanada: true,
        includeMexico: false,
        startTripRightAway: false
    )

    private let participation = ParticipationDefaults(
        skipVoiceConfirmation: true,
        saveLocationWhenMarkingPlates: false,
        showMyLocationOnLargeMap: false,
        trackMyLocationDuringTrip: false
    )

    /// Every key at every level of a payload.
    private static func allKeys(_ map: [String: Any]) -> [String] {
        map.flatMap { key, value -> [String] in
            if let nested = value as? [String: Any] { return [key] + allKeys(nested) }
            return [key]
        }
    }

    @Test func gameDefaultsWriteIsReadBackByTheAppReader() {
        let result = UserRepository.gameDefaultsFetchResult(from: UserRepository.gameDefaultsMergePayload(game))
        #expect(result.cloudMapPresent == true)
        #expect(result.defaults == game)
    }

    @Test func participationDefaultsWriteIsReadBackByTheAppReader() {
        let result = UserRepository.participationDefaultsFetchResult(
            from: UserRepository.participationDefaultsMergePayload(participation)
        )
        #expect(result.cloudMapPresent == true)
        #expect(result.defaults == participation)
    }

    @Test func noKeyInEitherPayloadHoldsADot() {
        let payloads: [[String: Any]] = [
            UserRepository.gameDefaultsMergePayload(game),
            UserRepository.participationDefaultsMergePayload(participation),
        ]
        for payload in payloads {
            #expect(Array(payload.keys) == ["appPrefs"])
            let dotted = Self.allKeys(payload).filter { $0.contains(".") }
            #expect(dotted.isEmpty, "dotted keys: \(dotted)")
        }
    }

    /// Records written by the old build carry only the literal dotted field; it is not read,
    /// so the first load with the fixed build migrates the phone copy once.
    @Test func theOldLiteralFieldIsNotReadBack() {
        let gameResult = UserRepository.gameDefaultsFetchResult(from: ["appPrefs.gameDefaults": game.firestoreMap])
        #expect(gameResult.cloudMapPresent == false)
        #expect(gameResult.defaults == .default)
        let partResult = UserRepository.participationDefaultsFetchResult(
            from: ["appPrefs.participationDefaults": participation.firestoreMap]
        )
        #expect(partResult.cloudMapPresent == false)
        #expect(partResult.defaults == .default)
    }

    /// The record after both merges: each reader finds its own map beside the other.
    @Test func bothMapsSideBySideAreEachRead() {
        let data: [String: Any] = [
            "appPrefs": [
                "gameDefaults": game.firestoreMap,
                "participationDefaults": participation.firestoreMap,
            ] as [String: Any],
            // A stray literal field from the old build, with other values, is ignored.
            "appPrefs.participationDefaults": ParticipationDefaults.default.firestoreMap,
        ]
        let gameResult = UserRepository.gameDefaultsFetchResult(from: data)
        let partResult = UserRepository.participationDefaultsFetchResult(from: data)
        #expect(gameResult.cloudMapPresent && gameResult.defaults == game)
        #expect(partResult.cloudMapPresent && partResult.defaults == participation)
    }

    @Test func aMissingRecordReadsAsNoCloudMap() {
        #expect(UserRepository.gameDefaultsFetchResult(from: nil).cloudMapPresent == false)
        #expect(UserRepository.participationDefaultsFetchResult(from: nil).cloudMapPresent == false)
    }

    /// Source pin: no writer in UserRepository goes back to a dotted `appPrefs` key, and both
    /// writers send the payload builders tested above.
    @Test func noUserRepositoryWriterUsesADottedAppPrefsKey() throws {
        let sources = try EgressTripwireTests.appSources()
        let source = try #require(sources["Repositories/UserRepository.swift"])
        let code = source.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(!code.contains("\"appPrefs."), "a dotted appPrefs key is back in UserRepository")
        #expect(code.contains("setData(Self.gameDefaultsMergePayload(defaults), merge: true)"))
        #expect(code.contains("setData(Self.participationDefaultsMergePayload(defaults), merge: true)"))
    }
}
