//
//  LabelFitTests.swift
//  LicensePlateAppTests
//
//  The label-fit rule (owner 2026-12-18 and 2026-12-19): a label is never cut. Where its row can
//  grow it wraps at full size; in a box of a fixed size it shrinks, one word on one line.
//  `LabelFit.isSingleWord` tells one word from several; the source checks pin that the places the
//  owner named call the shared modifier (a layout cannot be unit-tested).
//

import Foundation
import Testing
@testable import LicensePlateApp

struct LabelFitTests {

    @Test(arguments: [
        ("END", true),
        ("FIN", true),
        ("TERMINAR", true),
        ("  START  ", true),
        ("", true),
        ("Terre-Neuve", true),
        ("Quoi\u{00A0}?", true),
        ("Privacy & Permissions", false),
        ("New Trip/Game Defaults", false),
        ("a\nb", false),
        ("a\tb", false),
    ])
    func singleWord(text: String, expected: Bool) {
        #expect(LabelFit.isSingleWord(text) == expected)
    }

    @Test func aLabelInAFixedBoxMayShrinkWithoutAPracticalLimit() {
        #expect(LabelFit.minimumScale > 0 && LabelFit.minimumScale <= 0.1, "no practical limit: a label is never cut")
    }

    /// The source of `file` with comment lines removed, so a check matches code only.
    @MainActor static func code(_ file: String) throws -> String {
        let sources = try EgressTripwireTests.appSources()
        let source = try #require(sources[file])
        return source
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @MainActor @Test func theSettingsRowTitleFollowsTheRule() throws {
        let source = try Self.code("Components/SettingsComponents.swift")
        let start = try #require(source.range(of: "struct SettingNavigationRow: View {"))
        let end = try #require(source.range(of: "private var accessibilityLabelText", range: start.upperBound..<source.endIndex))
        let row = source[start.upperBound..<end.lowerBound]

        let title = try #require(row.range(of: "Text(title)"))
        let fit = try #require(row.range(of: ".labelFit(for: title, alignment: .leading)\n"), "the title follows the rule, with no line limit")
        let description = try #require(row.range(of: "Text(description)"))
        #expect(title.upperBound <= fit.lowerBound && fit.upperBound <= description.lowerBound,
                "the rule is on the title, not the description")
        // The description takes the height it needs, or the row cuts it once the title wraps.
        let grows = try #require(row.range(of: ".fixedSize(horizontal: false, vertical: true)", range: description.upperBound..<row.endIndex))
        if let next = row.range(of: "Spacer()", range: description.upperBound..<row.endIndex) {
            #expect(grows.upperBound <= next.lowerBound, "the description, not a later view")
        }
    }
}
