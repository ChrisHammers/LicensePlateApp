//
//  LocalizationParityTests.swift
//  LicensePlateAppTests
//
//  Pre-release (owner, 2026-12-02): every user-facing string ships in English, Spanish
//  (es-419) and French (fr-CA). Reads the BUILT app's en / es / fr Localizable.strings
//  tables directly (ConsentTextBundles precedent), so the simulator language never decides
//  what is checked.
//

import Foundation
import Testing
@testable import LicensePlateApp

struct LocalizationParityTests {

    private static func table(_ language: String) throws -> [String: String] {
        let bundle = try ConsentTextBundles.bundle(language)
        let path = try #require(bundle.path(forResource: "Localizable", ofType: "strings"))
        let dict = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
        return dict
    }

    private static func placeholders(_ s: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: "%(?:\\d\\$)?(?:@|d|lld|ld)")
        let range = NSRange(s.startIndex..., in: s)
        return regex.matches(in: s, range: range)
            .compactMap { Range($0.range, in: s).map { String(s[$0]) } }
            .sorted()
    }

    /// Every English key exists in Spanish and French, and nothing exists only there.
    @Test func everyLanguageHasTheSameKeys() throws {
        let en = Set(try Self.table("en").keys)
        for language in ["es", "fr"] {
            let other = Set(try Self.table(language).keys)
            #expect(en.subtracting(other).sorted() == [], "missing in \(language)")
            #expect(other.subtracting(en).sorted() == [], "only in \(language)")
        }
    }

    /// Translations keep the English value's format placeholders, so `.localized(args)`
    /// never reads the wrong argument type.
    @Test func translationsKeepPlaceholders() throws {
        let en = try Self.table("en")
        for language in ["es", "fr"] {
            let other = try Self.table(language)
            for (key, english) in en {
                guard let value = other[key] else { continue }
                #expect(Self.placeholders(value) == Self.placeholders(english), "\(language) \(key)")
            }
        }
    }

    /// The 2026-12-02 additions a Spanish or French player used to see in English. The counted
    /// ones ("%d found", "%d discoveries", "trip_summary.a11y.counts") moved to plural entries on
    /// 2026-12-03 and are checked per count in `PluralStringsTests`.
    @Test(arguments: [
        "Safe Driving", "Safe Driving Guidelines", "Opens Safe Driving Guidelines",
        "Start Game", "End Game", "Game settings", "Trip summary", "Travel Log",
        "Include US Territories", "Games to play", "Choose a username",
        "license_card.holder", "avatar.dog.name", "user_badge.compass_rose_ticks.name",
        "badge_picker.title", "badge_picker.stamp_note", "badge_picker.lock.founder",
        "license_picker.part.title", "license_picker.part.style", "license_picker.part.badge",
        "badge_picker.lock.family", "badge_picker.lock.captain.title", "badge_picker.lock.captain",
        "item_picker.locked.hint", "reward.popup.item.badge", "reward.popup.item.background",
        "reward.row.unlocks", "rank.unlock.platinum_foil", "avatar_picker.part.title", "reward.popup.item.ring", "reward.popup.item.avatar_variant",
        "rank.unlock.teal_ring", "rank.unlock.navy_double_ring", "rank.unlock.steel_variant",
        "avatar_picker.variants.title", "avatar_picker.rings.title",
        "family.child.inventory.ring", "family.child.inventory.avatar_variant",
        "family.child.inventory.license_style",
        "Avatars", "Reach Rank %d: %@", "Earn XP on your trips to rank up.",
        "Earn the achievement %@", "Earn a secret achievement", "Keep playing to discover it.",
        "Not available yet", "There is no way to earn this yet.", "Reward",
        "This style comes with the %@ season.", "This style is for our founding members.",
        "Gold member style", "Royale member style",
        "Create an account to use this style and keep your progress on every device.",
        "Upgrade to Gold to unlock this style and more.", "Upgrade to Royale for access to this style.",
        "Join or create a family to unlock family styles.",
        "child_gate.premium.license_style_inline", "Season", "Starter",
        "Create an account to access paid items.",
        "family.child.declared_notice_title", "family.child.declared_notice_body",
        "family.child.error.family_too_new", "voice.hint.place_names",
        "voice.confirm.title_state", "voice.confirm.title_province"
    ])
    func addedKeyIsTranslated(key: String) throws {
        for language in ConsentTextBundles.languages {
            let value = try ConsentTextBundles.value(for: key, language: language)
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language) \(key)")
        }
        let english = try ConsentTextBundles.value(for: key, language: "en")
        if english.count > 12 {
            for language in ["es", "fr"] {
                #expect(try ConsentTextBundles.value(for: key, language: language) != english, "\(language) \(key)")
            }
        }
    }

    @Test func avatarNamesResolveFromKeysWithoutChangingIds() {
        let dog = AvatarCatalog.guestAvatars.first { $0.id == "dog" }
        #expect(dog?.displayName == "Speeding Dog")
        let unknown = AvatarItem(id: "probe_no_key", displayName: "Probe", unlockSource: .guest)
        #expect(unknown.localizedDisplayName == "Probe")
    }

    @Test func safeDrivingGuidelinesAreSafeDrivingCopy() throws {
        // The Help & About page reuses the onboarding body; its heading must exist in all three.
        for language in ConsentTextBundles.languages {
            _ = try ConsentTextBundles.value(for: "Keep Road Trips Fun — And Safe", language: language)
            _ = try ConsentTextBundles.value(for: "Safe Driving Guidelines", language: language)
        }
    }
}
