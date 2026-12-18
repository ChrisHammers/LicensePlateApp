//
//  PlateRegionDisplayNameTests.swift
//  LicensePlateAppTests
//
//  SRS L11, 3 of 3: the 101 states, provinces and territories are shown in the app language
//  ("region.<id>" in Localizable.strings), while `PlateRegion.name` stays English for ids,
//  stored data, analytics, payloads, the voice matcher and the order of `PlateRegion.all`.
//  The en / es / fr strings are read from the BUILT app's .lproj bundles (ConsentTextBundles),
//  so the simulator language never decides what is checked.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct PlateRegionDisplayNameTests {

    private func shownNames(_ language: String) throws -> [String: String] {
        PlateRegion.displayNames(bundle: try ConsentTextBundles.bundle(language))
    }

    /// The shown names of one country, in the plate list's order for that language.
    private func listOrder(_ country: PlateRegion.Country, _ language: String) throws -> [String] {
        let names = try shownNames(language)
        let groups = PlateRegion.groupedByCountry(
            shownName: { names[$0.id] ?? $0.name },
            locale: Locale(identifier: language)
        )
        let regions = try #require(groups.first { $0.country == country }).regions
        return regions.map { names[$0.id] ?? $0.name }
    }

    // MARK: - Names

    /// Every region id has a non-empty shown name in en, es and fr, and the English shown name
    /// is exactly `name` (nothing an English player sees changes).
    @Test func everyRegionHasAShownNameInEveryLanguageAndEnglishIsTheName() throws {
        #expect(PlateRegion.all.count == 101)
        for language in ConsentTextBundles.languages {
            for region in PlateRegion.all {
                let value = try ConsentTextBundles.value(for: "region.\(region.id)", language: language)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language) \(region.id)")
                if language == "en" {
                    #expect(value == region.name, "en \(region.id)")
                }
            }
        }
    }

    @Test func spanishAndFrenchSpotChecks() throws {
        let es = try shownNames("es")
        let fr = try shownNames("fr")
        #expect(es["us-ny"] == "Nueva York")
        #expect(es["mx-cmx"] == "Ciudad de México")
        #expect(es["ca-pe"] == "Isla del Príncipe Eduardo")
        #expect(fr["ca-bc"] == "Colombie-Britannique")
        #expect(fr["us-wv"] == "Virginie-Occidentale")
        #expect(fr["ca-nl"] == "Terre-Neuve-et-Labrador")
    }

    @Test func missingKeyFallsBackToEnglishNotTheKey() {
        #expect(PlateRegion.displayName(forId: "us-zz", englishName: "X", bundle: .main) == "X")
        #expect(PlateRegion(id: "us-zz", name: "Probe", country: .unitedStates).displayName == "Probe")
        // An id that names no region shows the id, as the display sites did before.
        #expect(PlateRegion.displayName(forId: "us-zz") == "us-zz")
    }

    /// Spanish and French players are told to say the place name in English: the Voice tab
    /// caption, the FAQ answer and the onboarding line. The English values do not say so.
    @Test func voiceTextsSayInEnglishInSpanishAndFrench() throws {
        let keys = [
            "voice.hint.place_names",
            "onboarding.how_it_works.spot_plates.description",
            "Tap the Voice tab, then press the microphone button. Speak the name of the state or province you see (e.g., 'California' or 'Ontario'). The app will listen and try to match what you said to a valid license plate region. If a match is found, you'll be asked to confirm before adding it to your collection."
        ]
        for key in keys {
            #expect(try ConsentTextBundles.value(for: key, language: "es").contains("en inglés"), "es \(key)")
            #expect(try ConsentTextBundles.value(for: key, language: "fr").contains("en anglais"), "fr \(key)")
            #expect(try !ConsentTextBundles.value(for: key, language: "en").contains("English"), "en \(key)")
        }
        // French: État (the political unit) takes a capital, in the FAQ answer as in the onboarding line.
        #expect(try ConsentTextBundles.value(for: keys[1], language: "fr").contains("l'État"))
        #expect(try ConsentTextBundles.value(for: keys[2], language: "fr").contains("l'État ou de la province"))
    }

    // MARK: - Orders

    /// `PlateRegion.all` keeps its English order (logic order and the voice tie-break).
    @Test func allOrderIsStillEnglishOrder() {
        #expect(PlateRegion.all.map(\.id) == [
            "ca-ab", "ca-bc", "ca-mb", "ca-nb", "ca-nl", "ca-nt", "ca-ns", "ca-nu",
            "ca-on", "ca-pe", "ca-qc", "ca-sk", "ca-yt", "mx-ags", "mx-bcn", "mx-bcs",
            "mx-cam", "mx-chp", "mx-chh", "mx-coa", "mx-col", "mx-dur", "mx-gua", "mx-gro",
            "mx-hid", "mx-jal", "mx-cmx", "mx-mic", "mx-mor", "mx-nay", "mx-nle", "mx-oax",
            "mx-pue", "mx-que", "mx-roo", "mx-slp", "mx-sin", "mx-son", "mx-mex", "mx-tab",
            "mx-tam", "mx-tla", "mx-ver", "mx-yuc", "mx-zac", "us-al", "us-ak", "us-as",
            "us-az", "us-ar", "us-ca", "us-co", "us-ct", "us-de", "us-dc", "us-fl",
            "us-ga", "us-gu", "us-hi", "us-id", "us-il", "us-in", "us-ia", "us-ks",
            "us-ky", "us-la", "us-me", "us-md", "us-ma", "us-mi", "us-mn", "us-ms",
            "us-mo", "us-mt", "us-ne", "us-nv", "us-nh", "us-nj", "us-nm", "us-ny",
            "us-nc", "us-nd", "us-mp", "us-oh", "us-ok", "us-or", "us-pa", "us-pr",
            "us-ri", "us-sc", "us-sd", "us-tn", "us-tx", "us-vi", "us-ut", "us-vt",
            "us-va", "us-wa", "us-wv", "us-wi", "us-wy"
        ])
    }

    /// In English the plate list reads exactly as before (the old plain `<` on `name`).
    @Test func englishListOrderUnchanged() throws {
        for country in PlateRegion.Country.allCases {
            let old = PlateRegion.all.filter { $0.country == country }.map(\.name).sorted { $0 < $1 }
            #expect(try listOrder(country, "en") == old, "\(country)")
        }
    }

    @Test func spanishListOrder() throws {
        #expect(try listOrder(.mexico, "es") == [
            "Aguascalientes", "Baja California", "Baja California Sur", "Campeche", "Chiapas",
            "Chihuahua", "Ciudad de México", "Coahuila", "Colima", "Durango", "Estado de México",
            "Guanajuato", "Guerrero", "Hidalgo", "Jalisco", "Michoacán", "Morelos", "Nayarit",
            "Nuevo León", "Oaxaca", "Puebla", "Querétaro", "Quintana Roo", "San Luis Potosí",
            "Sinaloa", "Sonora", "Tabasco", "Tamaulipas", "Tlaxcala", "Veracruz", "Yucatán",
            "Zacatecas"
        ])
        let us = try listOrder(.unitedStates, "es")
        let iowa = try #require(us.firstIndex(of: "Iowa"))
        #expect(Array(us[iowa...(iowa + 3)]) == [
            "Iowa", "Islas Marianas del Norte", "Islas Vírgenes de EE. UU.", "Kansas"
        ])
    }

    @Test func frenchListOrder() throws {
        #expect(try listOrder(.canada, "fr") == [
            "Alberta", "Colombie-Britannique", "Île-du-Prince-Édouard", "Manitoba",
            "Nouveau-Brunswick", "Nouvelle-Écosse", "Nunavut", "Ontario", "Québec",
            "Saskatchewan", "Terre-Neuve-et-Labrador", "Territoires du Nord-Ouest", "Yukon"
        ])
        #expect(try listOrder(.mexico, "fr") == [
            "Aguascalientes", "Basse-Californie", "Basse-Californie du Sud", "Campeche", "Chiapas",
            "Chihuahua", "Coahuila", "Colima", "Durango", "État de Mexico", "Guanajuato",
            "Guerrero", "Hidalgo", "Jalisco", "Michoacán", "Morelos", "Nayarit", "Nuevo León",
            "Oaxaca", "Puebla", "Querétaro", "Quintana Roo", "San Luis Potosí", "Sinaloa",
            "Sonora", "Tabasco", "Tamaulipas", "Tlaxcala", "Veracruz", "Ville de Mexico",
            "Yucatán", "Zacatecas"
        ])
        let us = try listOrder(.unitedStates, "fr")
        let idaho = try #require(us.firstIndex(of: "Idaho"))
        #expect(Array(us[idaho...(idaho + 5)]) == [
            "Idaho", "Îles Mariannes du Nord", "Îles Vierges des États-Unis", "Illinois", "Indiana", "Iowa"
        ])
    }

    /// The list's groups (built once for the app language) hold every region once, in the
    /// countries' fixed order.
    @Test func displayGroupsHoldEveryRegionOnce() {
        let groups = PlateRegion.displayGroupsByCountry
        #expect(groups.map(\.country) == PlateRegion.Country.allCases)
        let ids = groups.flatMap { $0.regions.map(\.id) }
        #expect(ids.count == 101)
        #expect(Set(ids) == Set(PlateRegion.all.map(\.id)))
        for group in groups {
            #expect(group.regions.allSatisfy { $0.country == group.country })
        }
    }
}
