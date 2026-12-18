//
//  VoiceRegionMatcherTests.swift
//  LicensePlateAppTests
//
//  SRS L11 — tests for the voice matcher. 1 of 3 pinned the old behaviour, wrong matches
//  included, in tests named QUIRK_…; 2 of 3 fixed the English wrong matches and renamed those
//  tests to the corrected result. A test still named QUIRK_… pins a loose result kept on purpose
//  (the 4-letter fuzzy rule stays until a trial on a phone).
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

    @Test func thereAre101Regions() {
        #expect(PlateRegion.all.count == 101)
    }

    /// The usual accented spellings of the English names that have one.
    private static let accentedSpellings: [String: String] = [
        "ca-qc": "Québec",
        "mx-mic": "Michoacán",
        "mx-nle": "Nuevo León",
        "mx-que": "Querétaro",
        "mx-slp": "San Luis Potosí",
        "mx-yuc": "Yucatán",
        "mx-cmx": "México City",
        "mx-mex": "State of México",
        "us-nm": "New México"
    ]

    /// Every vowel accented ("Óhíó"), so accent folding is checked on every name.
    private static func accentingEveryVowel(_ text: String) -> String {
        let accented: [Character: Character] = [
            "a": "á", "e": "é", "i": "í", "o": "ó", "u": "ú",
            "A": "Á", "E": "É", "I": "Í", "O": "Ó", "U": "Ú"
        ]
        return String(text.map { accented[$0] ?? $0 })
    }

    /// Every one of the 101 English names gives itself: alone and inside a sentence, with and
    /// without accents, in full scope and when it is the only region in scope.
    @Test(arguments: Array(0..<101))
    func everyRegionMatchesItsOwnName(index: Int) throws {
        let regions = PlateRegion.all
        try #require(index < regions.count)
        let region = regions[index]
        var spellings = [region.name, Self.accentingEveryVowel(region.name)]
        if let accented = Self.accentedSpellings[region.id] { spellings.append(accented) }
        for spelling in spellings {
            #expect(matched(spelling) == region.id, "\(spelling)")
            #expect(matched("I see a \(spelling) plate") == region.id, "I see a \(spelling) plate")
            #expect(matched(spelling, in: [region.id]) == region.id, "\(spelling) alone in scope")
            #expect(matched("I see a \(spelling) plate", in: [region.id]) == region.id, "\(spelling) in a sentence, alone in scope")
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

    // MARK: - Wrong matches of 1 of 3, fixed in 2 of 3 (were QUIRK_ tests)

    /// Was QUIRK_westVirginiaMatchesVirginia (gave us-va).
    @Test func westVirginiaMatchesWestVirginia() {
        #expect(matched("West Virginia") == "us-wv")
        #expect(matched("Virginia") == "us-va")
    }

    /// Was QUIRK_bajaCaliforniaSurMatchesBajaCalifornia (gave mx-bcn).
    @Test func bajaCaliforniaSurMatchesItself() {
        #expect(matched("Baja California Sur") == "mx-bcs")
        #expect(matched("Baja California") == "mx-bcn")
        #expect(matched("California") == "us-ca")
    }

    /// Was QUIRK_washingtonDCMatchesWashington (gave us-wa).
    @Test func washingtonDCMatchesDistrictOfColumbia() {
        #expect(matched("Washington DC") == "us-dc")
        #expect(matched("Washington D.C.") == "us-dc")
        #expect(matched("Washington, D.C.") == "us-dc")
        #expect(matched("Washington D. C.") == "us-dc")
        #expect(matched("Washington D C") == "us-dc")
        #expect(matched("Washington") == "us-wa")
    }

    /// Was QUIRK_virginIslandsMatchVirginia (gave us-va through the fuzzy "virgin").
    @Test func virginIslandsMatchUSVirginIslands() {
        #expect(matched("US Virgin Islands") == "us-vi")
        #expect(matched("Virgin Islands") == "us-vi")
    }

    /// The singular, as a recognizer may write it, never gives Virginia.
    @Test func virginIslandSingularMatchesUSVirginIslands() {
        #expect(matched("Virgin Island") == "us-vi")
        #expect(matched("US Virgin Island") == "us-vi")
        #expect(matched("I saw a U.S. Virgin Island plate") == "us-vi")
        let usWithoutTerritories = scope([.unitedStates], usTerritories: false)
        #expect(matched("Virgin Island", in: usWithoutTerritories) == nil)
        #expect(matched("US Virgin Island", in: usWithoutTerritories) == nil)
    }

    @Test func usVirginIslandsWithPeriodsMatches() {
        #expect(matched("U.S. Virgin Islands") == "us-vi")
    }

    /// Was QUIRK_accentInFirstFourLettersNoMatch (both gave nil).
    @Test func accentsInFirstFourLettersMatch() {
        #expect(matched("Québec") == "ca-qc")
        #expect(matched("Nuevo León") == "mx-nle")
    }

    @Test func accentAfterFourLettersStillMatches() {
        #expect(matched("Querétaro") == "mx-que")
        #expect(matched("Michoacán") == "mx-mic")
        #expect(matched("Yucatán") == "mx-yuc")
        #expect(matched("San Luis Potosí") == "mx-slp")
        #expect(matched("Hawai'i") == "us-hi")
    }

    /// Each accepted spoken form, written out by hand with the region it must give (never built
    /// from the tables, so a form moved to the wrong region fails here).
    private static let spokenFormExpectations: [(String, String)] = [
        ("Newfoundland", "ca-nl"), ("Newfoundland & Labrador", "ca-nl"),
        ("PEI", "ca-pe"), ("P.E.I.", "ca-pe"), ("P E I", "ca-pe"),
        ("BC", "ca-bc"), ("B.C.", "ca-bc"), ("B C", "ca-bc"),
        ("DC", "us-dc"), ("D.C.", "us-dc"), ("D C", "us-dc"),
        ("Washington DC", "us-dc"), ("Washington D C", "us-dc"),
        ("NWT", "ca-nt"), ("N.W.T.", "ca-nt"), ("N W T", "ca-nt"), ("North west Territories", "ca-nt"),
        ("CDMX", "mx-cmx"), ("Ciudad de México", "mx-cmx"), ("Distrito Federal", "mx-cmx"),
        ("DF", "mx-cmx"), ("D.F.", "mx-cmx"), ("D F", "mx-cmx"), ("D. F.", "mx-cmx"), ("Mexico City", "mx-cmx"),
        ("Estado de México", "mx-mex"), ("Edomex", "mx-mex"), ("State of Mexico", "mx-mex"),
        ("Northern Marianas", "us-mp"), ("Mariana Islands", "us-mp"), ("CNMI", "us-mp"),
        ("Baja Sur", "mx-bcs"), ("Baja California Norte", "mx-bcn"),
        ("Virgin Islands", "us-vi"), ("Virgin Island", "us-vi"), ("US Virgin Island", "us-vi"),
        ("United States Virgin Islands", "us-vi"), ("U S Virgin Islands", "us-vi"), ("USVI", "us-vi")
    ]

    /// Was QUIRK_spokenShortFormsNoMatch (all gave nil). "Mexico State" is not a form (see below).
    @Test func spokenFormsMatch() {
        for (heard, id) in Self.spokenFormExpectations {
            #expect(matched(heard) == id, "\(heard)")
        }
    }

    /// Every form in both tables has a hand-written expectation above, so a form cannot be added
    /// or moved without saying which region it must give.
    @Test func everySpokenFormHasAnExpectation() {
        let covered = Set(Self.spokenFormExpectations.map { VoiceRegionMatcher.normalizedWords($0.0).joined(separator: " ") })
        for table in [VoiceRegionMatcher.spokenNames, VoiceRegionMatcher.spokenAbbreviations] {
            for (id, forms) in table {
                for form in forms {
                    #expect(covered.contains(form), "\(form) of \(id) has no expectation")
                }
            }
        }
    }

    /// Every table key is a real region id; every form is non-empty, already normalized, not
    /// the region's own name, and belongs to one region only (names included).
    @Test func spokenFormsBelongToOneRegionAndRealIds() {
        let ids = Set(PlateRegion.all.map(\.id))
        var owner: [[String]: String] = [:]
        for region in PlateRegion.all {
            let words = VoiceRegionMatcher.normalizedWords(region.name)
            #expect(owner[words] == nil, "\(region.name)")
            owner[words] = region.id
        }
        for table in [VoiceRegionMatcher.spokenNames, VoiceRegionMatcher.spokenAbbreviations] {
            for (id, forms) in table {
                #expect(ids.contains(id), "\(id)")
                for form in forms {
                    let words = VoiceRegionMatcher.normalizedWords(form)
                    #expect(!words.isEmpty, "\(id)")
                    #expect(words.joined(separator: " ") == form, "\(form) is not normalized")
                    #expect(owner[words] == nil, "\(form) of \(id) also belongs to \(owner[words] ?? "")")
                    owner[words] = id
                }
            }
        }
    }

    /// "mexico state" is not a form: "New Mexico state" is New Mexico. "Edomex" and
    /// "Estado de Mexico" name the State of Mexico.
    @Test func newMexicoStateGivesNewMexico() {
        let allForms = (VoiceRegionMatcher.spokenNames.values.flatMap { $0 })
            + (VoiceRegionMatcher.spokenAbbreviations.values.flatMap { $0 })
        #expect(allForms.contains("mexico state") == false)
        #expect(matched("New Mexico state") == "us-nm")
        #expect(matched("I saw a New Mexico state plate") == "us-nm")
        #expect(matched("Estado de Mexico") == "mx-mex")
        #expect(matched("Edomex") == "mx-mex")
    }

    /// Two places overlapping in the phrase: the longer span wins, then the earlier start
    /// (in both phrases the region-list order alone would give Mexico City).
    @Test func partialOverlapLongerSpanThenEarlierStart() {
        #expect(matched("State of Mexico City") == "mx-mex")
        #expect(matched("New Mexico City") == "us-nm")
    }

    /// A full place name beats an abbreviation or spelled letters in the same phrase.
    @Test func fullNameBeatsShortForm() {
        #expect(matched("A B C 1 2 3 Ohio") == "us-oh")
        #expect(matched("I saw an Ohio and a D C plate") == "us-oh")
        #expect(matched("B C") == "ca-bc")
        #expect(matched("D C") == "us-dc")
    }

    @Test func normalizationFoldsAccentsAndPunctuation() {
        #expect(matched("Québec") == "ca-qc")
        #expect(matched("Nuevo León") == "mx-nle")
        #expect(matched("Washington, D.C.?") == "us-dc")
        #expect(matched("Newfoundland & Labrador") == "ca-nl")
        #expect(matched("Baja-California") == "mx-bcn")
        #expect(VoiceRegionMatcher.normalizedWords("  Hawai'i, D.C. & Québec!  ") == ["hawaii", "dc", "and", "quebec"])
    }

    /// A word-final "'s" (straight or curly) ends the word; the place before it matches as if
    /// the "'s" were not there. Other apostrophes are still dropped inside the word.
    @Test func possessiveEndsTheWord() {
        #expect(matched("Michigan's") == "us-mi")
        #expect(matched("I saw a Michigan's plate") == "us-mi")
        #expect(matched("Michigan’s") == "us-mi")
        #expect(matched("Missouri's") == "us-mo")
        #expect(matched("Quintana Roo's") == "mx-roo")
        #expect(matched("Baja California Sur's") == "mx-bcs")
        #expect(matched("Washington DC's") == "us-dc")
        #expect(matched("D.C.'s") == "us-dc")
        #expect(matched("It's Ohio") == "us-oh")
        #expect(matched("Hawai'i") == "us-hi")
        #expect(matched("Washington DC's", in: scope([.unitedStates], dc: false)) == nil)
        #expect(matched("Baja California's", in: scope([.unitedStates])) == nil)
        #expect(matched("Virgin Islands's", in: scope([.unitedStates], usTerritories: false)) == nil)
        #expect(VoiceRegionMatcher.normalizedWords("Michigan's, it’s Hawai'i's") == ["michigan", "it", "hawaii"])
    }

    /// Fuzzy fallback: two single-word regions pass the 4-letter rule; the one sharing the
    /// longer prefix with the heard word wins, not the earlier one in the list.
    @Test func fuzzyTieGoesToTheLongerSharedPrefix() {
        #expect(matched("Missourian") == "us-mo")
        #expect(matched("Missouris") == "us-mo")
        #expect(matched("Michigans") == "us-mi")
        #expect(matched("Mississippian") == "us-ms")
        #expect(matched("Michoacana") == "mx-mic")
    }

    @Test func countryWordAloneNoMatch() {
        for word in ["Mexico", "Columbia", "Carolina", "Samoa", "Labrador", "Baja"] {
            #expect(matched(word) == nil, "\(word)")
        }
    }

    @Test func postalCodesNotAccepted() {
        for code in ["NY", "in", "or", "me", "oh", "ok", "hi"] {
            #expect(matched(code) == nil, "\(code)")
        }
    }

    /// Pinned so the looseness is known: a spoken "a" before "B C" still gives British Columbia.
    @Test func aLetterBeforeSpokenLetters() {
        #expect(matched("I saw a BC plate") == "ca-bc")
        #expect(matched("a b c") == "ca-bc")
    }

    // MARK: - Plate letters read aloud (2 of 3 fix)

    /// The spoken letter forms still name their place when they are not part of a plate.
    @Test func spokenLettersStillNameThePlace() {
        #expect(matched("B C") == "ca-bc")
        #expect(matched("D C") == "us-dc")
        #expect(matched("P E I") == "ca-pe")
        #expect(matched("I saw a B C plate") == "ca-bc")
        #expect(matched("a b c") == "ca-bc")
        #expect(matched("the D C plate") == "us-dc")
        #expect(matched("Washington D C") == "us-dc")
    }

    /// A letter form with a number or a single letter directly before or after it is part of a
    /// plate read aloud and names nothing; an "a" before it is a plate letter when the word
    /// before that "a" is a number or a single letter.
    @Test func plateLettersReadAloudNameNothing() {
        for heard in [
            "B C D 4 5 6", "X D C 1 2 3", "A B C 1 2 3", "1 D C 2", "X A B C",
            "BC 1234", "NWT 123", "PEI 123", "DF 1234"
        ] {
            #expect(matched(heard) == nil, "\(heard)")
        }
    }

    /// A dropped letter form counts as never heard: a place named elsewhere still wins, and it
    /// neither stops the fuzzy rule nor counts as an out-of-scope place.
    @Test func droppedPlateLettersDoNotStopOtherMatches() {
        #expect(matched("A B C 1 2 3 Ohio") == "us-oh")
        #expect(matched("Texan plate B C 1 2 3") == "us-tx")
        #expect(matched("Texan plate B C 1 2 3", in: scope([.unitedStates])) == "us-tx")
    }

    /// No plate read aloud names a place, in an all-region game. The sweep covers every plate in
    /// which a letter form occurs, built from the abbreviation table: each spaced form inside a
    /// three-letter spaced plate with every other letter (B C X, X B C, P E I), and each joined
    /// form as the plate's letters, with the digits after and before. A plate with no letter form
    /// cannot match: its words are single letters, digits or one 2-3 letter word, which no name
    /// equals and the 4-letter fuzzy rule cannot reach. (Every 17,576 spaced and 18,252 joined
    /// two- and three-letter plates were run once outside the suite: none matched. As one test
    /// that takes over a minute, so the suite runs the plates where a match could come from.)
    @Test func noPlateReadAloudNamesAPlace() {
        let alphabet = "abcdefghijklmnopqrstuvwxyz".map(String.init)
        var plateLetters: Set<[String]> = []
        for form in VoiceRegionMatcher.spokenAbbreviations.values.flatMap({ $0 }) {
            let letters = form.split(separator: " ").map(String.init)
            guard letters.count > 1 else {
                plateLetters.insert(letters)
                continue
            }
            for position in 0...(3 - letters.count) {
                for letter in alphabet {
                    var plate = Array(repeating: letter, count: 3)
                    plate.replaceSubrange(position..<(position + letters.count), with: letters)
                    plateLetters.insert(plate)
                }
            }
        }
        #expect(plateLetters.count > 150)
        for letters in plateLetters {
            let spoken = letters.joined(separator: " ").uppercased()
            for heard in ["\(spoken) 1 2 3", "1 2 3 \(spoken)", "\(spoken) 1234", "1234 \(spoken)"] {
                #expect(matched(heard) == nil, "\(heard)")
            }
        }
    }

    // MARK: - Longer words that start with a place name (2 of 3 fix)

    /// A heard word that starts with the full name of a one-word place never gives another
    /// one-word place through the fuzzy rule: "Michigander" gave Michoacán (Michigan is too short
    /// for the 4-letter rule's length limit), now nothing.
    @Test func longerWordStartingWithAPlaceNameNeverGivesAnotherPlace() {
        #expect(matched("Michigander") == nil)
        #expect(matched("Michiganian") == nil)
        #expect(matched("Oregonian") == nil)
        #expect(matched("Indianapolis") == nil)
        #expect(matched("Michoacana", in: scope([.unitedStates])) == nil)
        // Unchanged.
        #expect(matched("Texan") == "us-tx")
        #expect(matched("Missourian") == "us-mo")
        #expect(matched("Missouris") == "us-mo")
        #expect(matched("Michigans") == "us-mi")
        #expect(matched("Mississippian") == "us-ms")
        #expect(matched("Michoacana") == "mx-mic")
        #expect(matched("the main one") == "us-me")
        #expect(matched("camper") == "mx-cam")
        // A multi-word place is not limited by the rule.
        #expect(matched("West Virginian") == "us-wv")
        #expect(matched("Baja Californian") == "mx-bcn")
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

    /// Was QUIRK_substringInsideLongerWord (gave us-in). The fuzzy fallback is only the old
    /// word-level scoring: no "contains" step.
    @Test func wholeWordsOnly() {
        #expect(matched("Indianapolis") == nil)
        #expect(matched("I drove through Indianapolis") == nil)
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

    /// Was QUIRK_outOfScopeLongNameFallsBackToShorter (gave us-ca, us-ca, us-wa, us-va).
    @Test func outOfScopeLongNameDoesNotFallBack() {
        let usOnly = scope([.unitedStates])
        #expect(usOnly.count == 56)
        #expect(matched("Baja California", in: usOnly) == nil)
        #expect(matched("Baja California Sur", in: usOnly) == nil)
        let usWithoutDC = scope([.unitedStates], dc: false)
        #expect(matched("Washington DC", in: usWithoutDC) == nil)
        #expect(matched("DC", in: usWithoutDC) == nil)
        #expect(matched("Washington", in: usWithoutDC) == "us-wa")
        #expect(matched("US Virgin Islands", in: scope([.unitedStates], usTerritories: false)) == nil)
    }

    /// An out-of-scope place stops the fuzzy fallback ("Michoacan" would fuzzy-match Michigan).
    @Test func outOfScopePlaceStopsTheFuzzyFallback() {
        let usOnly = scope([.unitedStates])
        #expect(matched("Michoacán", in: usOnly) == nil)
        #expect(matched("Michoacan", in: usOnly) == nil)
        #expect(matched("Michigan", in: usOnly) == "us-mi")
    }

    /// An out-of-scope place never hides an in-scope place NAMED (by its name or a spoken form)
    /// elsewhere in the phrase.
    @Test func outOfScopePlaceDoesNotHideAnInScopePlace() {
        let usOnly = scope([.unitedStates])
        #expect(matched("Baja California Sur and Ohio", in: usOnly) == "us-oh")
        #expect(matched("Ontario and D C", in: usOnly) == "us-dc")
    }

    /// Pinned limits of that rule (the plan's "no fuzzy when any phrase candidate exists", and
    /// overlaps settled before the scope): an in-scope place reached only by the fuzzy rule is
    /// lost next to an out-of-scope form, and an overlapping longer out-of-scope name drops an
    /// in-scope one.
    @Test func outOfScopeFormStopsTheFuzzyRuleForTheWholePhrase() {
        let usOnly = scope([.unitedStates])
        #expect(matched("Texan", in: usOnly) == "us-tx")
        #expect(matched("Texan B C", in: usOnly) == nil)
        #expect(matched("Georgian from P E I", in: usOnly) == nil)
        #expect(matched("New Mexico City", in: scope([.mexico])) == nil)
    }

    @Test func noMatchAndEmpty() {
        #expect(matched("hello there") == nil)
        #expect(matched("") == nil)
        #expect(matched("   ") == nil)
    }

    @Test func emptyScopeMatchesNothing() {
        #expect(matched("Ohio", in: []) == nil)
    }

    /// 3 of 3 shows place names in the app language; voice still takes the English names.
    @Test func voiceTakesEnglishNotShownNames() {
        #expect(matched("New York") == "us-ny")
        #expect(matched("Nueva York") == nil)
    }

    /// A shown Spanish or French name is not a voice form, but the kept 4-letter fuzzy rule
    /// (same length within 2, same first four letters) still reads some of them: "norte" as
    /// "north" (right place, by luck) and "colombie" as "colorado" (wrong place). Pinned so it is
    /// known until voice takes Spanish and French names.
    @Test func QUIRK_shownNamesThatTheFuzzyRuleReads() {
        #expect(matched("Carolina del Norte") == "us-nc")
        #expect(matched("Colombie-Britannique") == "us-co")
    }
}
