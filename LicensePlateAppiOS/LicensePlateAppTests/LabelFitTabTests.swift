//
//  LabelFitTabTests.swift
//  LicensePlateAppTests
//
//  The game screen's tab titles follow the label-fit rule (owner 2026-12-18): a one-word title
//  stays on one line and may shrink, never split with a hyphen (French "Progression" was).
//  A layout cannot be unit-tested, so this pins the call on the tab title.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct LabelFitTabTests {

    @Test func theGameTabTitleFollowsTheRule() throws {
        let source = try LabelFitTests.code("Views/Trips/LicensePlateGameView.swift")
        let tabs = try #require(source.range(of: "ForEach(Tab.allCases) { tab in"))
        let rest = source[tabs.upperBound...]
        let title = try #require(rest.range(of: "Text(tab.title)"))
        let fit = try #require(rest.range(of: ".labelFit(for: tab.title)"), "the tab title follows the rule")
        let style = try #require(rest.range(of: ".buttonStyle(.plain)"))
        #expect(title.upperBound <= fit.lowerBound && fit.upperBound <= style.lowerBound,
                "the rule is on the tab title, inside the tab's label")
    }

    @Test(arguments: ["en", "es", "fr"])
    func tabTitlesAreSingleWords(language: String) throws {
        let bundle = try ConsentTextBundles.bundle(language)
        for tab in ["List", "Voice", "Progress"] {
            let title = bundle.localizedString(forKey: tab, value: nil, table: nil)
            #expect(LabelFit.isSingleWord(title), "\(language) \(tab) = \(title)")
        }
    }
}
