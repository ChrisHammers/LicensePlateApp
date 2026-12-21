//
//  HomeRegionPolicy.swift
//  LicensePlateApp
//
//  SRS L110 (owner 2026-12-19): the home state or province asked together with the age.
//  Pure rules, no storage: the age line by home place, and whether a profile save may
//  carry the place. The place itself is kept in `AgeGateStore`, beside the age answer.
//

import Foundation

/// The home place a player chooses on the age screen.
enum HomeRegion {
    /// Recorded for a player who lives outside the United States, Canada and Mexico. Every
    /// other value is a `PlateRegion.id` ("us-tx", "ca-qc", "mx-nle").
    static let elsewhereId = "other"

    /// The field on `users/{uid}` that carries the place.
    static let profileFieldKey = "homeRegion"

    /// The shown name of a saved place: the region's name in the app's language, or
    /// "Somewhere else". An id that names no region is shown as it is.
    static func displayName(forId id: String) -> String {
        id == elsewhereId ? "age_gate.country_elsewhere".localized : PlateRegion.displayName(forId: id)
    }
}

/// The age line by home place: a player younger than the line is treated as a child.
///
/// Every place gives 13 except the places in the table, and so does "no place". Quebec gives
/// 14 (owner 2026-12-20): its privacy act asks for a parent's consent for a minor under 14
/// (CQLR c. P-39.1, s. 4.1 and 14; SRS L110).
///
/// An entry here is NOT the whole change for that place: the parent's date window
/// (`maxYearsAhead` in FamilyChildStatusPolicy.swift, and the server's
/// `MAX_AGE_OUT_YEARS_AHEAD`) must reach the highest line in the table (a test holds them
/// together), and every text that says 13 and the parent notice must follow (SRS L110 lists
/// them; a text about one member takes its number through `memberText`).
enum AgeLinePolicy {
    static let defaultAgeLine = 13

    /// Home place id → age line, only for the places whose line is not the default.
    static let ageLineByHomeRegionId: [String: Int] = ["ca-qc": 14]

    static func ageLine(forHomeRegionId homeRegionId: String?) -> Int {
        guard let homeRegionId else { return defaultAgeLine }
        return ageLineByHomeRegionId[homeRegionId] ?? defaultAgeLine
    }

    /// The line to show in a text about one particular member, from the home place saved on
    /// that member's record. `nil` when no place is known (a record the reader may not open,
    /// a child's place not uploaded yet, a member who never saved one): the text then names
    /// both numbers. Only the app does this: the server names both numbers in every text,
    /// because its texts go out before consent (SRS L110).
    static func ageLine(forSavedHomeRegionId homeRegionId: String?) -> Int? {
        guard let homeRegionId, !homeRegionId.isEmpty else { return nil }
        return ageLine(forHomeRegionId: homeRegionId)
    }

    /// The one place a text about one particular member picks its form (SRS L110, way A).
    /// With that member's line, `key` is filled with `arguments` and then the line, so the
    /// line is always the last placeholder ("%2$d" after a name). With no line known,
    /// `notKnownKey`, the form that names both numbers, is filled with `arguments` alone.
    /// Keeping the choice here means no screen can show a guessed 13.
    static func memberText(
        _ key: String,
        notKnownKey: String,
        ageLine: Int?,
        _ arguments: CVarArg...
    ) -> String {
        guard let ageLine else {
            return String(format: notKnownKey.localized, locale: LocalizationHelper.runningLocale, arguments: arguments)
        }
        return String(format: key.localized, locale: LocalizationHelper.runningLocale, arguments: arguments + [ageLine])
    }
}

/// Whether a profile save may carry the home place (owner 2026-12-19: on the main profile
/// record; for a child "like all other data if consent is given").
enum HomeRegionUploadPolicy {
    /// The place to write with this save, or nil to leave the field out of the write. A
    /// left-out field is never a delete: the record keeps what an earlier save wrote.
    ///
    /// - A child session sends it only once consent is given (the session has its family).
    /// - Any other session sends it only for an answer of "13 or older", and not while the
    ///   24-hour hold after an under-13 answer on this device is running.
    static func homeRegionIdToSend(
        homeRegionId: String?,
        category: AgeGateCategory?,
        childSessionState: ChildRestrictedModeService.ChildSessionState,
        isUnder13RetryCooldownHeld: Bool
    ) -> String? {
        guard let homeRegionId, !homeRegionId.isEmpty else { return nil }
        switch childSessionState {
        case .consentedChild:
            return homeRegionId
        case .unconsentedChild:
            return nil
        case .notChild:
            return category == .teenAdult && !isUnder13RetryCooldownHeld ? homeRegionId : nil
        }
    }

    /// The same rule for the current session, read from the two stores that hold its
    /// inputs. The profile save and the session-start write both ask here, so the place
    /// goes up with whichever comes first once the rule allows it (consent arrives, the
    /// hold ends, a sign-in to an existing account).
    static func homeRegionIdToSendNow() -> String? {
        homeRegionIdToSend(
            homeRegionId: AgeGateStore.shared.homeRegionId,
            category: AgeGateStore.shared.category,
            childSessionState: ChildRestrictedModeService.shared.childSessionState,
            isUnder13RetryCooldownHeld: AgeGateStore.shared.isUnder13RetryCooldownHeld()
        )
    }
}
