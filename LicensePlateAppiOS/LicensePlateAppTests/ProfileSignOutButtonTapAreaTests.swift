//
//  ProfileSignOutButtonTapAreaTests.swift
//  LicensePlateAppTests
//
//  The Profile's Sign Out button takes a tap anywhere inside its outline (owner 2026-12-18).
//  It is a plain-style button whose label is "words, Spacer, arrow" inside a stroked outline:
//  without a content shape on the label only the words and the arrow were hit, and a tap in the
//  middle did nothing (seen on the simulator 2026-12-18). A tap area cannot be unit-tested, so
//  this pins the one line that gives the label its whole shape.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct ProfileSignOutButtonTapAreaTests {

    @Test func theSignOutLabelCarriesItsWholeShape() throws {
        let sources = try EgressTripwireTests.appSources()
        let view = try #require(sources["Views/App Settings/UserProfileView.swift"])

        // From the Sign Out action to the end of that button's label (its style line).
        let action = try #require(view.range(of: "Task { await signOutViewModel.requestSignOut() }"))
        let style = try #require(view.range(of: ".buttonStyle(.plain)", range: action.upperBound..<view.endIndex))
        let label = view[action.upperBound..<style.lowerBound]

        #expect(label.contains("Text(\"Sign Out\".localized)"), "this is the Sign Out button's label")
        let outline = try #require(label.range(of: ".stroke(Color.red, lineWidth: 2)"), "the outline is still a stroke")
        let shape = try #require(
            label.range(of: ".contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))"),
            "the label's whole outlined shape takes the tap"
        )
        #expect(outline.upperBound <= shape.lowerBound, "the shape is set on the padded, outlined label")
    }
}
