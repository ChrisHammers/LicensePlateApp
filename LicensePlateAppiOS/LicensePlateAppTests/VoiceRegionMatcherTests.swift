//
//  VoiceRegionMatcherTests.swift
//  LicensePlateAppTests
//
//  SRS L11 (1 of 3) — characterization tests for the voice matcher moved out of
//  LicensePlateGameView. They pin TODAY's behaviour, wrong matches included.
//  A test named QUIRK_… pins a known wrong or loose result on purpose; commit 2 of L11
//  flips those it fixes (and drops the prefix), so the change is visible in the diff.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct VoiceRegionMatcherTests {

    // MARK: - Scopes

    private var allIds: Set<String> { Set(PlateRegion.all.map(\.id)) }

    private func scope(
        _ countries: [PlateRegion.Country],
        usTerritories: Bool = true,
        canadianTerritories: Bool = true,
        dc: Bool = true
    ) -> Set<String> {
        LicensePlateScopeCalculator.targetRegionIdSet(for: LicensePlateGameConfig(
            selectedCountriesRawValues: countries.map(\.rawValue),
            territoryOptions: LicensePlateTerritoryOptions(
                includeUSTerritories: usTerritories,
                includeCanadianTerritories: canadianTerritories,
                includeDC: dc
            )
        ))
    }

    /// The matched region id, through the same entry point the view model uses.
    private func matched(_ heard: String, in targetIds: Set<String>? = nil) -> String? {
        VoiceRegionMatcher.match(heard, inScope: targetIds ?? allIds)?.id
    }

    // MARK: - Plain names

    @Test func exactNamesMatchCaseAndSpaces() {
        #expect(matched("Ohio") == "us-oh")
        #expect(matched("ohio") == "us-oh")
        #expect(matched("  Ohio  ") == "us-oh")
        #expect(matched("New    York") == "us-ny")
    }

    @Test func nameInsideSentenceMatches() {
        #expect(matched("I just saw Texas") == "us-tx")
    }

    /// Every one of the 101 English names gives itself, except the two names that contain an
    /// earlier name in list order ("Virginia", "Baja California"). Commit 2 of L11 removes the exceptions.
    @Test func everyRegionMatchesItsOwnNameExceptTwo() {
        #expect(PlateRegion.all.count == 101)
        let knownExceptions: [String: String] = [
            "us-wv": "us-va", // QUIRK: "West Virginia" gives Virginia
            "mx-bcs": "mx-bcn" // QUIRK: "Baja California Sur" gives Baja California
        ]
        for region in PlateRegion.all {
            let expected = knownExceptions[region.id] ?? region.id
            #expect(matched(region.name) == expected, "\(region.name)")
        }
    }

    @Test func everyRegionMatchesItsOwnNameWhenAloneInScope() {
        for region in PlateRegion.all {
            #expect(matched(region.name, in: [region.id]) == region.id, "\(region.name)")
        }
    }

    @Test func twoNamesFirstInListOrderWins() {
        #expect(matched("Ohio and Texas") == "us-oh")
        #expect(matched("Texas and Ohio") == "us-oh")
    }

    /// The order of the region list is the tie-break: reversed, the later name wins.
    @Test func regionOrderIsTheTieBreak() {
        let reversed = Array(PlateRegion.all.reversed())
        #expect(VoiceRegionMatcher.match("Ohio and Texas", inScope: allIds, regions: reversed)?.id == "us-tx")
        #expect(VoiceRegionMatcher.match("Ohio and Texas", inScope: allIds, regions: PlateRegion.all)?.id == "us-oh")
    }

    // MARK: - Pinned quirks (today's wrong or loose matches)

    @Test func QUIRK_westVirginiaMatchesVirginia() {
        #expect(matched("West Virginia") == "us-va")
    }

    @Test func QUIRK_bajaCaliforniaSurMatchesBajaCalifornia() {
        #expect(matched("Baja California Sur") == "mx-bcn")
    }

    @Test func QUIRK_washingtonDCMatchesWashington() {
        #expect(matched("Washington DC") == "us-wa")
        #expect(matched("Washington D.C.") == "us-wa")
    }

    /// "virgin" is a fuzzy prefix of "virginia", and Virginia comes first in list order.
    @Test func QUIRK_virginIslandsMatchVirginia() {
        #expect(matched("US Virgin Islands") == "us-va")
        #expect(matched("Virgin Islands") == "us-va")
    }

    @Test func usVirginIslandsWithPeriodsMatches() {
        #expect(matched("U.S. Virgin Islands") == "us-vi")
    }

    @Test func QUIRK_accentInFirstFourLettersNoMatch() {
        #expect(matched("Québec") == nil)
        #expect(matched("Nuevo León") == nil)
    }

    @Test func accentAfterFourLettersStillMatches() {
        #expect(matched("Querétaro") == "mx-que")
        #expect(matched("Michoacán") == "mx-mic")
        #expect(matched("Yucatán") == "mx-yuc")
        #expect(matched("San Luis Potosí") == "mx-slp")
        #expect(matched("Hawai'i") == "us-hi")
    }

    @Test func QUIRK_spokenShortFormsNoMatch() {
        let forms = [
            "Newfoundland", "Newfoundland & Labrador", "PEI", "P.E.I.", "BC", "B.C.", "DC", "NWT",
            "North west Territories", "CDMX", "Ciudad de México", "Estado de México", "Mexico State",
            "Northern Marianas", "Baja Sur", "Distrito Federal"
        ]
        for form in forms {
            #expect(matched(form) == nil, "\(form)")
        }
    }

    @Test func countryWordAloneNoMatch() {
        for word in ["Mexico", "Columbia", "Carolina", "Samoa", "Labrador"] {
            #expect(matched(word) == nil, "\(word)")
        }
    }

    @Test func fuzzyPrefixKeepsLooseForms() {
        #expect(matched("Texan") == "us-tx")
        #expect(matched("Alaskan") == "us-ak")
        #expect(matched("Northwest Territory") == "ca-nt")
    }

    @Test func QUIRK_fuzzyCatchesEverydayWords() {
        #expect(matched("the main one") == "us-me")
        #expect(matched("camper") == "mx-cam")
    }

    @Test func QUIRK_substringInsideLongerWord() {
        #expect(matched("Indianapolis") == "us-in")
    }

    @Test func arkansasAndKansasStayApart() {
        #expect(matched("Arkansas") == "us-ar")
        #expect(matched("Kansas") == "us-ks")
        #expect(matched("Kansas City") == "us-ks")
    }

    @Test func newMexicoIsNotMexicanState() {
        #expect(matched("New Mexico") == "us-nm")
        #expect(matched("Mexico City") == "mx-cmx")
        #expect(matched("State of Mexico") == "mx-mex")
    }

    // MARK: - Scope

    @Test func scopeLimitsMatches() {
        let allButDC = scope([.unitedStates, .canada, .mexico], dc: false)
        #expect(matched("District of Columbia", in: allButDC) == nil)
        #expect(matched("New Mexico", in: scope([.mexico])) == nil)
        #expect(matched("Ontario", in: scope([.unitedStates])) == nil)
    }

    @Test func QUIRK_outOfScopeLongNameFallsBackToShorter() {
        let usOnly = scope([.unitedStates])
        #expect(usOnly.count == 56)
        #expect(matched("Baja California", in: usOnly) == "us-ca")
        #expect(matched("Baja California Sur", in: usOnly) == "us-ca")
        #expect(matched("Washington DC", in: scope([.unitedStates], dc: false)) == "us-wa")
        #expect(matched("US Virgin Islands", in: scope([.unitedStates], usTerritories: false)) == "us-va")
    }

    @Test func noMatchAndEmpty() {
        #expect(matched("hello there") == nil)
        #expect(matched("") == nil)
        #expect(matched("   ") == nil)
    }

    @Test func emptyScopeMatchesNothing() {
        #expect(matched("Ohio", in: []) == nil)
    }
}
