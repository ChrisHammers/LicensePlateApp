//
//  LabelFitTileTests.swift
//  LicensePlateAppTests
//
//  The START / END / ENDED tile of the trip and game screens follows the label-fit rule, and the
//  END caption is "FIN" in Spanish and French (owner 2026-12-18: "TERMINAR" / "TERMINER" were cut
//  in the tile). A layout cannot be unit-tested, so the source checks pin that every caption of
//  that tile calls the shared modifier right after its own Text. In the three tiles every word and
//  number shrinks as far as needed and is never cut (owner 2026-12-18: "Let's do A so it still
//  hits the maximum size it can."): each Text there carries `LabelFit.tileMinimumScale`.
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

    /// The call every caption of the three tiles makes.
    private static func tileFit(_ text: String) -> String {
        ".labelFit(for: \(text), maxLines: 2, minimumScale: LabelFit.tileMinimumScale)"
    }

    @Test func theTripScreenTileFollowsTheRule() throws {
        let tile = try Self.slice(
            "Views/Trips/TripSessionView.swift",
            from: "private func startEndTripButton(",
            to: "private func performEndTrip("
        )
        #expect(tile.contains("let caption = session.status == .cancelled ? \"CANCELLED\".localized : \"ENDED\".localized"))
        try Self.expectFit(tile, text: "Text(caption)", fit: Self.tileFit("caption"))
        try Self.expectFit(tile, text: "Text(\"Trip not started\".localized)", fit: Self.tileFit("\"Trip not started\".localized"))
        try Self.expectFit(tile, text: "Text(\"END\".localized)", fit: Self.tileFit("\"END\".localized"))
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
        #expect(tile.components(separatedBy: Self.tileFit("caption")).count - 1 == 2, "the ENDED and the game-ended captions")
        try Self.expectFit(tile, text: "Text(caption)", fit: Self.tileFit("caption"))
        try Self.expectFit(tile, text: "Text(\"Trip not started\".localized)", fit: Self.tileFit("\"Trip not started\".localized"))
        try Self.expectFit(tile, text: "Text(\"START\".localized)", fit: Self.tileFit("\"START\".localized"))
        try Self.expectFit(tile, text: "Text(\"END\".localized)", fit: Self.tileFit("\"END\".localized"))
    }

    // MARK: - The row of three tiles (owner 2026-12-18: "the tiles should have shrink support …
    // It should be static per screen size."). Each tile is a third of the row; the count tiles
    // take their height from a hidden number and caption that never shrink, and the middle tile
    // follows them; nothing is measured, so the row can never be wider than the screen.

    @Test(arguments: [
        ("Views/Trips/TripSessionView.swift", "private func startEndTripButton("),
        ("Views/Trips/LicensePlateGameView.swift", "private func startEndGameButton("),
    ])
    func theRowOfTilesHasAFixedSizePerScreen(file: String, nextFunction: String) throws {
        let source = try LabelFitTests.code(file)
        let chip = try Self.slice(file, from: "private func summaryChip(", to: nextFunction)

        #expect(chip.contains("let caption = title.uppercased()"))
        try Self.expectFit(chip, text: "Text(caption)", fit: Self.tileFit("caption"))
        try Self.expectFit(chip, text: "Text(value)", fit: ".minimumScaleFactor(LabelFit.tileMinimumScale)")
        // The tile's height comes from a hidden "0" over "0", never from its own words.
        #expect(chip.contains("return summaryChipTexts(value: value, caption: caption)\n            .keepsHeight(of: summaryChipTexts(value: \"0\", caption: \"0\"))\n"))
        #expect(chip.components(separatedBy: "private func summaryChipTexts(value: String, caption: String)").count - 1 == 1)
        try Self.expectFit(chip, text: "Text(value)", fit: ".layoutPriority(1)")
        #expect(!chip.contains(".frame("), "the tile takes its size from keepsHeight only")
        // The background and the VoiceOver element belong to the tile's box: they come after
        // keepsHeight, once. Only the number is laid out first, on one line.
        let keeps = try #require(chip.range(of: ".keepsHeight(of:"))
        let background = try #require(chip.range(of: ".background(", range: keeps.upperBound..<chip.endIndex))
        let element = try #require(chip.range(of: ".accessibilityElement(children: .combine)", range: background.upperBound..<chip.endIndex))
        #expect(chip.range(of: ".accessibilityLabel(\"\\(title): \\(value)\")", range: element.upperBound..<chip.endIndex) != nil)
        #expect(chip.components(separatedBy: ".background(").count - 1 == 1, "one background, on the tile's box")
        try Self.expectFit(chip, text: "Text(value)", fit: ".lineLimit(1)")
        #expect(chip.components(separatedBy: ".layoutPriority(").count - 1 == 1, "only the number is laid out first")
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

    // MARK: - Never cut (owner 2026-12-18, option A): in the three tiles a word or number takes
    // the largest size that fits. The tab titles shrink the same way; a Settings row wraps.

    @Test func theTileLimitHasNoPracticalFloor() {
        #expect(LabelFit.tileMinimumScale > 0, "minimumScaleFactor must be above 0")
        #expect(LabelFit.tileMinimumScale <= 0.1, "no practical limit: a higher floor cuts words again at the largest text sizes")
        #expect(LabelFit.minimumScale == LabelFit.tileMinimumScale, "the Settings rows and the tab titles follow the same rule: never cut")
    }

    /// A count tile keeps the height of its hidden reference: the reference is laid out but not
    /// drawn or read aloud, and the tile's content sits inside the box it makes.
    @Test func aCountTileKeepsTheHeightOfItsReference() throws {
        let rule = try LabelFitTests.code("Components/LabelFit.swift")
        let start = try #require(rule.range(of: "func keepsHeight<Reference: View>(of reference: Reference) -> some View {"))
        let end = try #require(rule.range(of: "\n    }\n", range: start.upperBound..<rule.endIndex))
        let body = rule[start.upperBound..<end.lowerBound]
        let steps = ["reference", ".hidden()", ".accessibilityHidden(true)", ".frame(maxWidth: .infinity, maxHeight: .infinity)", ".overlay(self)"]
        #expect(body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) } == steps)
    }

    /// The modifier itself: the two fixed-box branches shrink by the limit they are given (a
    /// caller that passes none, the tab titles, gets the shared one), and the branch for a row
    /// that can grow (the Settings rows) never shrinks.
    @Test func theModifierShrinksByTheLimitItIsGiven() throws {
        let rule = try LabelFitTests.code("Components/LabelFit.swift")
        let start = try #require(rule.range(of: "private struct LabelFitModifier"))
        let end = try #require(rule.range(of: "extension View", range: start.upperBound..<rule.endIndex))
        let modifier = rule[start.lowerBound..<end.lowerBound]
        #expect(modifier.components(separatedBy: ".minimumScaleFactor(minimumScale)").count - 1 == 2, "the two fixed-box branches shrink")
        #expect(modifier.components(separatedBy: ".minimumScaleFactor(").count - 1 == 2, "no branch shrinks by another limit")
        // In a fixed box: one word stays on ONE line; several words use at most `maxLines` lines.
        let oneWord = try #require(modifier.range(of: "if singleWord, maxLines != nil {\n"))
        let several = try #require(modifier.range(of: "} else if let maxLines {\n"))
        let oneWordBranch = modifier[oneWord.upperBound..<several.lowerBound]
        #expect(oneWordBranch.contains(".lineLimit(1)\n"))
        #expect(oneWordBranch.components(separatedBy: ".lineLimit(").count - 1 == 1)
        #expect(oneWordBranch.contains(".minimumScaleFactor(minimumScale)"))
        // Where the row can grow (no maxLines) the label never shrinks and has no line limit: it
        // wraps at full size (the owner's choice C of 2026-12-19, the full wrap).
        let free = try #require(modifier.range(of: "} else {\n", options: .backwards))
        let severalBranch = modifier[several.upperBound..<free.lowerBound]
        #expect(severalBranch.contains(".lineLimit(maxLines)\n"))
        #expect(severalBranch.components(separatedBy: ".lineLimit(").count - 1 == 1)
        #expect(severalBranch.contains(".minimumScaleFactor(minimumScale)"))
        #expect(severalBranch.contains(".multilineTextAlignment(alignment)"))
        let freeBranch = modifier[free.upperBound...]
        #expect(freeBranch.contains(".multilineTextAlignment(alignment)"))
        #expect(freeBranch.contains(".fixedSize(horizontal: false, vertical: true)"))
        #expect(!freeBranch.contains("minimumScaleFactor"))
        #expect(!freeBranch.contains("lineLimit"))
        #expect(modifier.components(separatedBy: "if singleWord").count - 1 == 1, "one word matters only in a fixed box")
        #expect(modifier.contains("if singleWord, maxLines != nil {"))
        #expect(!modifier.contains("LabelFit.minimumScale"))
        #expect(!modifier.contains("tileMinimumScale"))
        #expect(rule.contains("minimumScale: CGFloat = LabelFit.minimumScale\n"), "a caller that passes no limit gets the shared one")
        #expect(rule.contains("minimumScale: minimumScale\n"), "the given limit reaches the modifier")
    }

    /// Every Text of the three tiles on both screens is bound by the tile limit: the number by
    /// `.minimumScaleFactor(LabelFit.tileMinimumScale)`, every caption by its `labelFit` call
    /// carrying `minimumScale: LabelFit.tileMinimumScale`. No Text has a limit of its own.
    @Test(arguments: [
        ("Views/Trips/TripSessionView.swift", "private func startEndTripButton(", "private func performEndTrip(", 3),
        ("Views/Trips/LicensePlateGameView.swift", "private func startEndGameButton(", ".alert(\"End Game\".localized", 5),
    ])
    func everyTextInTheTilesIsNeverCut(file: String, from: String, to: String, states: Int) throws {
        let chip = try Self.slice(file, from: "private func summaryChip(", to: from)
        let tile = try Self.slice(file, from: from, to: to)
        let limit = "minimumScale: LabelFit.tileMinimumScale)"

        for (name, part, captions) in [("count tile", chip, 1), ("middle tile", tile, states)] {
            let texts = part.components(separatedBy: "Text(").count - 1
            let fits = part.components(separatedBy: ".labelFit(").count - 1
            let limited = part.components(separatedBy: limit).count - 1
            #expect(fits == captions, "\(name): one labelFit per caption")
            #expect(limited == fits, "\(name): every labelFit carries the tile limit")
            #expect(!part.contains("LabelFit.minimumScale"), "\(name): the tiles name their own limit")
            // Each labelFit call carries the limit inside its own parentheses.
            var rest = part[...]
            while let call = rest.range(of: ".labelFit(") {
                let close = try #require(rest.range(of: ")\n", range: call.upperBound..<rest.endIndex))
                #expect(rest[call.lowerBound..<close.upperBound].hasSuffix(limit + "\n"), "\(name): \(rest[call.lowerBound..<close.upperBound])")
                rest = rest[close.upperBound...]
            }
            let numbers = part.components(separatedBy: ".minimumScaleFactor(LabelFit.tileMinimumScale)").count - 1
            #expect(texts == fits + numbers, "\(name): every Text is bound by the tile limit")
        }
    }

    /// A Settings row can grow, so its title passes no `maxLines` and wraps at full size. A tab
    /// cannot, so its title names one line and shrinks. Neither passes a limit of its own.
    @Test func theSettingsRowTitlesWrapAndTheTabTitlesShrinkOnOneLine() throws {
        let settings = try LabelFitTests.code("Components/SettingsComponents.swift")
        #expect(settings.contains(".labelFit(for: title, alignment: .leading)\n"))
        #expect(!settings.contains("tileMinimumScale"))
        #expect(!settings.contains("minimumScale:"))

        let game = try LabelFitTests.code("Views/Trips/LicensePlateGameView.swift")
        let tabs = try #require(game.range(of: "ForEach(Tab.allCases) { tab in"))
        #expect(game[tabs.upperBound...].contains(".labelFit(for: tab.title, maxLines: 1)\n"), "the tab title: one line, no limit of its own")
    }
}
