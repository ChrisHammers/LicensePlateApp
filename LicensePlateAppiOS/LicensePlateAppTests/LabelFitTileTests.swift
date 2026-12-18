//
//  LabelFitTileTests.swift
//  LicensePlateAppTests
//
//  The START / END / ENDED tile of the trip and game screens follows the label-fit rule, and the
//  END caption is "FIN" in Spanish and French (owner 2026-12-18: "TERMINAR" / "TERMINER" were cut
//  in the tile). A layout cannot be unit-tested, so the source checks pin that every caption of
//  that tile calls the shared modifier right after its own Text.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct LabelFitTileTests {

    private static func table(_ language: String) throws -> [String: String] {
        let bundle = try ConsentTextBundles.bundle(language)
        let path = try #require(bundle.path(forResource: "Localizable", ofType: "strings"))
        return try #require(NSDictionary(contentsOfFile: path) as? [String: String])
    }

    @Test(arguments: [
        ("en", "START", "END", "ENDED"),
        ("es", "INICIAR", "FIN", "TERMINADO"),
        ("fr", "DÉMARRER", "FIN", "TERMINÉ"),
    ])
    func tileCaptions(language: String, start: String, end: String, ended: String) throws {
        let table = try Self.table(language)
        #expect(table["START"] == start)
        #expect(table["END"] == end)
        #expect(table["ENDED"] == ended)
    }

    /// The part of `file` from `from` to `to` (code only, comments removed).
    private static func slice(_ file: String, from: String, to: String) throws -> Substring {
        let source = try LabelFitTests.code(file)
        let start = try #require(source.range(of: from))
        let end = try #require(source.range(of: to, range: start.upperBound..<source.endIndex))
        return source[start.lowerBound..<end.lowerBound]
    }

    /// `fit` follows `text` before the next Text of the tile.
    private static func expectFit(_ tile: Substring, text: String, fit: String) throws {
        let textRange = try #require(tile.range(of: text), "\(text) is in the tile")
        let rest = tile[textRange.upperBound...]
        let fitRange = try #require(rest.range(of: fit), "\(text) is followed by \(fit)")
        if let next = rest.range(of: "Text(") {
            #expect(fitRange.upperBound <= next.lowerBound, "\(fit) belongs to \(text)")
        }
    }

    @Test func theTripScreenTileFollowsTheRule() throws {
        let tile = try Self.slice(
            "Views/Trips/TripSessionView.swift",
            from: "private func startEndTripButton(",
            to: "private func performEndTrip("
        )
        #expect(tile.contains("let caption = session.status == .cancelled ? \"CANCELLED\".localized : \"ENDED\".localized"))
        try Self.expectFit(tile, text: "Text(caption)", fit: ".labelFit(for: caption, maxLines: 2)")
        try Self.expectFit(tile, text: "Text(\"Trip not started\".localized)", fit: ".labelFit(for: \"Trip not started\".localized, maxLines: 2)")
        try Self.expectFit(tile, text: "Text(\"END\".localized)", fit: ".labelFit(for: \"END\".localized, maxLines: 2)")
    }

    @Test func theGameScreenTileFollowsTheRule() throws {
        let tile = try Self.slice(
            "Views/Trips/LicensePlateGameView.swift",
            from: "private func startEndGameButton(",
            to: ".alert(\"End Game\".localized"
        )
        #expect(tile.contains("let caption = viewModel.currentSession.status == .cancelled ? \"CANCELLED\".localized : \"ENDED\".localized"))
        #expect(tile.contains("let caption = viewModel.game.commonConfig.lifecycleState == .completed ? \"DONE\".localized : \"GAME ENDED\".localized"))
        #expect(tile.components(separatedBy: "Text(caption)").count - 1 == 2)
        #expect(tile.components(separatedBy: ".labelFit(for: caption, maxLines: 2)").count - 1 == 2, "the ENDED and the game-ended captions")
        try Self.expectFit(tile, text: "Text(caption)", fit: ".labelFit(for: caption, maxLines: 2)")
        try Self.expectFit(tile, text: "Text(\"Trip not started\".localized)", fit: ".labelFit(for: \"Trip not started\".localized, maxLines: 2)")
        try Self.expectFit(tile, text: "Text(\"START\".localized)", fit: ".labelFit(for: \"START\".localized, maxLines: 2)")
        try Self.expectFit(tile, text: "Text(\"END\".localized)", fit: ".labelFit(for: \"END\".localized, maxLines: 2)")
    }
}
