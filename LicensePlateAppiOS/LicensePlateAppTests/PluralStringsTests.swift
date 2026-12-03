//
//  PluralStringsTests.swift
//  LicensePlateAppTests
//
//  Pre-release (owner, 2026-12-02/03): counted text must read right for every count in
//  English, Spanish (es-419) and French (fr-CA) — "1 game", not "1 games", and French treats
//  0 as singular. The counted strings live in Localizable.stringsdict plural entries; these
//  tests load each language's table from the BUILT app (ConsentTextBundles precedent), so
//  the simulator language never decides what is checked, and format 0, 1 and 2 with that
//  language's plural rules.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct PluralStringsTests {

    /// (key, language, count, expected) — one row per count the rule distinguishes.
    struct Case: CustomStringConvertible, Sendable {
        let key: String
        let language: String
        let args: [Int]
        let expected: String
        var description: String { "\(language) \(key) \(args)" }
    }

    private static func c(_ key: String, _ language: String, _ args: [Int], _ expected: String) -> Case {
        Case(key: key, language: language, args: args, expected: expected)
    }

    /// Formats `key` from one language's table the way `String.localized(_:)` does, with that
    /// language's locale (what `LocalizationHelper.runningLocale` is when the app runs in it).
    private static func format(_ testCase: Case) throws -> String {
        let bundle = try ConsentTextBundles.bundle(testCase.language)
        let format = bundle.localizedString(forKey: testCase.key, value: nil, table: nil)
        let locale = Locale(identifier: testCase.language)
        return String(format: format, locale: locale, arguments: testCase.args.map { $0 as CVarArg })
    }

    static let cases: [Case] = [
        // The ones the owner's screens showed.
        c("%d found", "en", [1], "1 found"),
        c("%d found", "es", [0], "0 encontradas"),
        c("%d found", "es", [1], "1 encontrada"),
        c("%d found", "es", [2], "2 encontradas"),
        c("%d found", "fr", [0], "0 trouvée"),
        c("%d found", "fr", [1], "1 trouvée"),
        c("%d found", "fr", [2], "2 trouvées"),
        c("%d discoveries", "en", [0], "0 discoveries"),
        c("%d discoveries", "en", [1], "1 discovery"),
        c("%d discoveries", "en", [2], "2 discoveries"),
        c("%d discoveries", "es", [1], "1 hallazgo"),
        c("%d discoveries", "es", [2], "2 hallazgos"),
        c("%d discoveries", "fr", [0], "0 découverte"),
        c("%d discoveries", "fr", [1], "1 découverte"),
        c("%d discoveries", "fr", [2], "2 découvertes"),
        c("%d games", "en", [0], "0 games"),
        c("%d games", "en", [1], "1 game"),
        c("%d games", "en", [2], "2 games"),
        c("%d games", "es", [1], "1 juego"),
        c("%d games", "es", [2], "2 juegos"),
        c("%d games", "fr", [0], "0 jeu"),
        c("%d games", "fr", [1], "1 jeu"),
        c("%d games", "fr", [2], "2 jeux"),
        c("%d participants", "en", [1], "1 participant"),
        c("%d participants", "en", [2], "2 participants"),
        c("%d participants", "es", [1], "1 participante"),
        c("%d participants", "es", [2], "2 participantes"),
        c("%d participants", "fr", [0], "0 participant"),
        c("%d participants", "fr", [2], "2 participants"),
        c("%d selected", "en", [1], "1 selected"),
        c("%d selected", "es", [1], "1 seleccionado"),
        c("%d selected", "es", [2], "2 seleccionados"),
        c("%d selected", "fr", [1], "1 sélectionné"),
        c("%d selected", "fr", [2], "2 sélectionnés"),
        // Family dashboard pending-requests header.
        c("%d requests pending", "en", [1], "1 request pending"),
        c("%d requests pending", "en", [2], "2 requests pending"),
        c("%d requests pending", "es", [1], "1 solicitud pendiente"),
        c("%d requests pending", "es", [2], "2 solicitudes pendientes"),
        c("%d requests pending", "fr", [1], "1 demande en attente"),
        c("%d requests pending", "fr", [2], "2 demandes en attente"),
        // Two and three counts in one string: each count takes its own form.
        c("%1$d participants · %2$d games", "en", [1, 2], "1 participant · 2 games"),
        c("%1$d participants · %2$d games", "en", [2, 1], "2 participants · 1 game"),
        c("%1$d participants · %2$d games", "es", [1, 2], "1 participante · 2 juegos"),
        c("%1$d participants · %2$d games", "fr", [2, 1], "2 participants · 1 jeu"),
        c("trip_summary.a11y.counts", "en", [1, 1, 2], "1 participant, 1 game, 2 discoveries"),
        c("trip_summary.a11y.counts", "es", [2, 1, 1], "2 participantes, 1 juego, 1 hallazgo"),
        c("trip_summary.a11y.counts", "fr", [1, 2, 0], "1 participant, 2 jeux, 0 découverte"),
        c("game.progression.scoring_sub", "en", [1, 2], "1 first find · 2 discoveries (all participants)"),
        c("game.progression.scoring_sub", "es", [2, 1], "2 primeros hallazgos · 1 descubrimiento (todos)"),
        c("game.progression.scoring_sub", "fr", [1, 2], "1 première trouvaille · 2 découvertes (tous participants)"),
        // The rest of the counted strings.
        c("Trip completed · %d games", "en", [1], "Trip completed · 1 game"),
        c("Trip completed · %d games", "es", [2], "Viaje completado · 2 juegos"),
        c("Trip completed · %d games", "fr", [1], "Voyage terminé · 1 jeu"),
        c("%d first finds", "en", [1], "1 first find"),
        c("%d first finds", "es", [1], "1 primer hallazgo"),
        c("%d first finds", "fr", [0], "0 première découverte"),
        c("%d first finds", "fr", [2], "2 premières découvertes"),
        c("%d invites pending", "en", [1], "1 invite pending"),
        c("%d invites pending", "es", [1], "1 invitación pendiente"),
        c("%d invites pending", "fr", [2], "2 invitations en attente"),
        c("%d outgoing invites pending", "en", [1], "1 outgoing invite pending"),
        c("%d outgoing invites pending", "es", [2], "2 invitaciones enviadas pendientes"),
        c("%d outgoing invites pending", "fr", [1], "1 invitation envoyée en attente"),
        c("%d license plates found", "en", [1], "1 license plate found"),
        c("%d license plates found", "es", [1], "1 placa encontrada"),
        c("%d license plates found", "fr", [0], "0 plaque trouvée"),
        c("%d license plates found", "fr", [2], "2 plaques trouvées"),
        c("savedTrips.hiddenCount.signUp", "en", [1], "Sign up to keep 1 more saved trip visible."),
        c("savedTrips.hiddenCount.signUp", "es", [1], "Regístrate para mantener visible 1 viaje guardado más."),
        c("savedTrips.hiddenCount.signUp", "fr", [2], "Créez un compte pour garder 2 trajets enregistrés supplémentaires visibles."),
        c("savedTrips.hiddenCount.upgrade", "en", [1], "Upgrade to view 1 older saved trip."),
        c("savedTrips.hiddenCount.upgrade", "es", [2], "Mejora tu plan para ver 2 viajes guardados anteriores."),
        c("savedTrips.hiddenCount.upgrade", "fr", [1], "Passez à une offre supérieure pour voir 1 ancien trajet enregistré."),
        c("finder.stack.accessibility.overflow", "en", [1], "Plus 1 more finder"),
        c("finder.stack.accessibility.overflow", "es", [1], "Y 1 persona más"),
        c("finder.stack.accessibility.overflow", "fr", [2], "Et 2 découvreurs supplémentaires"),
        c("social.inbox.a11y.pending_count", "en", [1], "1 pending"),
        c("social.inbox.a11y.pending_count", "es", [1], "1 pendiente"),
        c("social.inbox.a11y.pending_count", "es", [2], "2 pendientes"),
        c("social.inbox.a11y.avatar_pending", "en", [1], "1 pending friend or family request"),
        c("social.inbox.a11y.avatar_pending", "es", [1], "1 solicitud de amigos o familia pendiente"),
        c("social.inbox.a11y.avatar_pending", "fr", [2], "2 demandes d’amis ou de famille en attente"),
    ]

    @Test(arguments: cases)
    func countedStringReadsRightForTheCount(_ testCase: Case) throws {
        #expect(try Self.format(testCase) == testCase.expected)
    }

    /// The app's own formatting path (`String.localized(_:)`) applies the plural rule: in the
    /// running language a count of one gets the singular form, exactly as the table says.
    @Test func localizedFormattingAppliesThePluralRuleInTheRunningLanguage() throws {
        let language = LocalizationHelper.runningLocale.language.languageCode?.identifier ?? "en"
        let one = try Self.format(Self.c("%d games", language, [1], ""))
        let two = try Self.format(Self.c("%d games", language, [2], ""))
        #expect("%d games".localized(1) == one)
        #expect("%d games".localized(2) == two)
        #expect(one != two)
    }

    /// Every plural entry exists in all three languages, and the counted keys are not also
    /// left in Localizable.strings (where they would read wrong if the stringsdict were lost).
    @Test func pluralEntriesExistInEveryLanguageOnly() throws {
        func keys(_ language: String, _ ext: String) throws -> Set<String> {
            let bundle = try ConsentTextBundles.bundle(language)
            let path = try #require(bundle.path(forResource: "Localizable", ofType: ext))
            let dict = try #require(NSDictionary(contentsOfFile: path) as? [String: Any])
            return Set(dict.keys)
        }
        let en = try keys("en", "stringsdict")
        for key in Set(Self.cases.map(\.key)) {
            #expect(en.contains(key), "en stringsdict lacks \(key)")
        }
        for language in ConsentTextBundles.languages {
            let plural = try keys(language, "stringsdict")
            #expect(plural == en, "\(language) stringsdict keys differ from en")
            let strings = try keys(language, "strings")
            #expect(strings.intersection(plural).sorted() == [], "\(language) has a counted key in both tables")
        }
    }
}
