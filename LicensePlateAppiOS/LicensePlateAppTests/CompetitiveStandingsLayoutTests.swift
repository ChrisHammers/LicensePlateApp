//
//  CompetitiveStandingsLayoutTests.swift
//  LicensePlateAppTests
//
//  L114: a Competitive game's screen was taller than the display. The Voice tab (kept in the
//  layout at opacity 0) set a minimum height for the tab area, and the standings block was four
//  times the MEASURED height of one row, so a wrapped French row doubled it. A layout cannot be
//  unit-tested: these source checks pin the shape of the fix. They do not prove that the screen
//  fits; only a look at the screen does.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct CompetitiveStandingsLayoutTests {

    private static let file = "Views/Trips/LicensePlateGameView.swift"

    /// The part of the file from `from` to `to` (code only, comments removed).
    private static func slice(from: String, to: String) throws -> Substring {
        let source = try LabelFitTests.code(file)
        let start = try #require(source.range(of: from))
        let end = try #require(source.range(of: to, range: start.upperBound..<source.endIndex))
        return source[start.lowerBound..<end.lowerBound]
    }

    private static func standingsSection() throws -> Substring {
        try slice(from: "private var competitivePlaySections: some View {", to: "private var competitiveStandingsTaskIdentity")
    }

    private static func standingsBlock() throws -> Substring {
        try slice(from: "private struct CompetitiveStandingsBlock<Rows: View>: View {", to: "#Preview(")
    }

    private static func voiceTab() throws -> Substring {
        try slice(from: "private var voiceCaptureView: some View {", to: "private func requestSpeechAuthorizationIfNeeded")
    }

    @Test func theStandingsWriteNoStateDuringLayout() throws {
        let source = try LabelFitTests.code(Self.file)
        #expect(!source.contains("competitivePlaySectionsContentSize"))
        for part in [try Self.standingsSection(), try Self.standingsBlock()] {
            #expect(!part.contains("GeometryReader"))
            #expect(!part.contains("DispatchQueue.main.async"))
            #expect(!part.contains("print("))
            #expect(!part.contains("@State"))
            #expect(!part.contains(".padding(.bottom, 0)"))
        }
    }

    @Test func theStandingsBlockHeightComesFromAHiddenReferenceOfFourRows() throws {
        let source = try LabelFitTests.code(Self.file)
        #expect(source.contains("private let competitiveStandingsVisibleRows = 4"))
        let block = try Self.standingsBlock()
        let reference = try #require(block.range(of: "ForEach(0..<competitiveStandingsVisibleRows, id: \\.self)"))
        // The reference is the real row view with one-line placeholder text.
        let row = try #require(block.range(of: "CompetitiveStandingRow(rankText:", range: reference.upperBound..<block.endIndex))
        let hidden = try #require(block.range(of: ".hidden()", range: row.upperBound..<block.endIndex))
        let axHidden = try #require(block.range(of: ".accessibilityHidden(true)", range: hidden.upperBound..<block.endIndex))
        let overlay = try #require(block.range(of: ".overlay(alignment: .top)", range: axHidden.upperBound..<block.endIndex))
        #expect(block[overlay.upperBound...].contains("ScrollView {"))
        #expect(block.contains("VStack(spacing: 0)"))
        #expect(!block.contains(".frame(height:"))
    }

    @Test func theStandingsRowsKeepTheirVoiceOverLabel() throws {
        let section = try Self.standingsSection()
        #expect(section.contains("CompetitiveStandingsBlock {"))
        let element = try #require(section.range(of: ".accessibilityElement(children: .combine)"))
        #expect(section[element.upperBound...].contains(".accessibilityLabel(competitiveStandingAccessibility(row: row))"))
    }

    @Test func theStandingsAreOnlyInACompetitiveGame() throws {
        let header = try Self.slice(from: "private var header: some View {", to: "private var competitivePlaySections")
        #expect(header.contains("if viewModel.game.commonConfig.gameMode == .competitive {\n                competitivePlaySections\n            }"))
    }

    @Test func theVoiceTabDoesNotHoldTheScreensHeight() throws {
        let voice = try Self.voiceTab()
        #expect(voice.contains(".frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)"))
        // Nothing on the Voice tab is cut (owner's decision D1).
        #expect(!voice.contains(".clipped()"))
    }

    @Test func theMicrophoneIsOutsideTheScrollAndTheStatusPartScrolls() throws {
        let voice = try Self.voiceTab()
        let gesture = try #require(voice.range(of: "DragGesture(minimumDistance: 0)"))
        let firstScroll = try #require(voice.range(of: "ScrollView {"))
        #expect(gesture.upperBound < firstScroll.lowerBound, "the microphone comes before any ScrollView")
        let fits = try #require(voice.range(of: "ViewThatFits(in: .vertical) {"))
        #expect(gesture.upperBound < fits.lowerBound)
        let afterFits = voice[fits.upperBound...]
        let unscrolled = try #require(afterFits.range(of: "voiceStatusContent(scrolls: false)"))
        let scroll = try #require(afterFits.range(of: "ScrollView {"))
        let scrolled = try #require(afterFits.range(of: "voiceStatusContent(scrolls: true)"))
        #expect(unscrolled.upperBound < scroll.lowerBound)
        #expect(scroll.upperBound < scrolled.lowerBound)
        // The heard box takes the room left without making the tab scroll by itself.
        #expect(voice.contains(".frame(idealHeight: 0, maxHeight: .infinity)"))
    }
}
