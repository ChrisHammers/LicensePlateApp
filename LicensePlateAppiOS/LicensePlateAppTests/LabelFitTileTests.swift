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

    // MARK: - The row of three tiles (owner 2026-12-18: "the tiles should have shrink support …
    // It should be static per screen size."). Each tile is a third of the row and the tallest
    // sets the height; nothing is measured, so the row can never be wider than the screen.

    @Test(arguments: [
        ("Views/Trips/TripSessionView.swift", "private func startEndTripButton("),
        ("Views/Trips/LicensePlateGameView.swift", "private func startEndGameButton("),
    ])
    func theRowOfTilesHasAFixedSizePerScreen(file: String, nextFunction: String) throws {
        let source = try LabelFitTests.code(file)
        let chip = try Self.slice(file, from: "private func summaryChip(", to: nextFunction)

        #expect(chip.contains("let caption = title.uppercased()"))
        try Self.expectFit(chip, text: "Text(caption)", fit: ".labelFit(for: caption, maxLines: 2)")
        try Self.expectFit(chip, text: "Text(value)", fit: ".minimumScaleFactor(LabelFit.minimumScale)")
        #expect(chip.contains(".frame(maxWidth: .infinity, maxHeight: .infinity)"))
        #expect(!chip.contains(".fixedSize(horizontal: true"))
        #expect(!chip.contains("GeometryReader"))

        let row = try #require(source.range(of: "HStack(spacing: 12) {\n                summaryChip("), "the row of tiles")
        let afterRow = source[row.upperBound...]
        let fixed = try #require(afterRow.range(of: ".fixedSize(horizontal: false, vertical: true)"))
        let padding = try #require(afterRow.range(of: ".padding(.horizontal, 32)"))
        #expect(fixed.upperBound <= padding.lowerBound, "the row's height fix comes right after the row")

        #expect(!source.contains("ChipSizePreference"))
        #expect(!source.contains("chipWidth"))
        #expect(!source.contains("chipHeight"))
    }

    /// The middle tile takes the size the count tiles give the row: its words never change the
    /// row's height (owner 2026-12-18: "It should be static per screen size.").
    @Test(arguments: [
        ("Views/Trips/TripSessionView.swift", "private func startEndTripButton(", "private func performEndTrip(", 3),
        ("Views/Trips/LicensePlateGameView.swift", "private func startEndGameButton(", ".alert(\"End Game\".localized", 5),
    ])
    func theMiddleTileFollowsTheRowsSize(file: String, from: String, to: String, states: Int) throws {
        let tile = try Self.slice(file, from: from, to: to)
        #expect(tile.components(separatedBy: ".followsRowSize()").count - 1 == states, "every state of the tile")
        #expect(!tile.contains(".frame(height:"))
        #expect(!tile.contains(".frame(maxWidth: .infinity, maxHeight: .infinity)"), "it must not set the row's height")
    }
}
