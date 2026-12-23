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

/// SRS L125 (owner 2026-12-21): what the app does for a teen, a player at or above the age
/// line of their place and younger than the adult age. `true` means "as for an adult".
struct TeenRules: Equatable {
    var adsAllowed: Bool
    var analyticsAllowed: Bool
    var locationSwitchesStartOn: Bool
    /// Only once the teen has switched a location switch on; with all three off no
    /// position is read at all.
    var preciseLocationAllowed: Bool
    var showsLocationSignal: Bool
    var comeBackRemindersAllowed: Bool
    var returnStreakAllowed: Bool
}

/// SRS L125: one rule set for every home place, with overrides by place. Adult age 18
/// everywhere today; a place with no entry, and no place, gets the defaults.
enum TeenRulesPolicy {
    static let defaultAdultAge = 18

    /// Home place id → adult age, only for the places whose adult age is not the default.
    static let adultAgeByHomeRegionId: [String: Int] = [:]

    /// The owner's values (SRS L125). The streak stays for teens (his word).
    static let defaultRules = TeenRules(
        adsAllowed: true,
        analyticsAllowed: false,
        locationSwitchesStartOn: false,
        preciseLocationAllowed: true,
        showsLocationSignal: true,
        comeBackRemindersAllowed: false,
        returnStreakAllowed: true
    )

    /// Home place id → rules, only for the places that differ. New York: no ads for a teen.
    static let rulesByHomeRegionId: [String: TeenRules] = {
        var newYork = defaultRules
        newYork.adsAllowed = false
        return ["us-ny": newYork]
    }()

    static func adultAge(forHomeRegionId homeRegionId: String?) -> Int {
        guard let homeRegionId else { return defaultAdultAge }
        return adultAgeByHomeRegionId[homeRegionId] ?? defaultAdultAge
    }

    static func rules(forHomeRegionId homeRegionId: String?) -> TeenRules {
        guard let homeRegionId else { return defaultRules }
        return rulesByHomeRegionId[homeRegionId] ?? defaultRules
    }
}

/// SRS L125: whether the session is a teen's: a stored month the player turns adult
/// (`AgeGateStore.adultYearMonth`) that has not passed. An adult answer records no month,
/// and a child is never a teen. SRS L125 v2: the month may be the server's on a phone with
/// no answer (a sign-in without the age screen); an under-13 answer is never a teen.
enum TeenSessionPolicy {
    /// Pure. True for a stored month that is not in the past, unless the answer is under 13.
    /// The adult birthday month itself still counts as a teen: the day is never asked for,
    /// the same protective rule as a child's month (`AgeGateStore.category`).
    static func isTeen(category: AgeGateCategory?, adultYearMonth: Int?, currentYearMonth: Int) -> Bool {
        guard category != .under13, let adultYearMonth else { return false }
        return currentYearMonth <= adultYearMonth
    }

    /// Pure. The rules when the session is a teen's, nil otherwise.
    static func rules(
        category: AgeGateCategory?,
        adultYearMonth: Int?,
        homeRegionId: String?,
        currentYearMonth: Int
    ) -> TeenRules? {
        guard isTeen(category: category, adultYearMonth: adultYearMonth, currentYearMonth: currentYearMonth) else {
            return nil
        }
        return TeenRulesPolicy.rules(forHomeRegionId: homeRegionId)
    }

    /// Reads `AgeGateStore.shared`. nil for an adult, a child, or no answer. SRS L125 v2:
    /// the month is the server's once taken for the signed-in `userId`, else the answer's.
    @MainActor static func currentRules(userId: String?, now: Date = .now) -> TeenRules? {
        let calendar = Calendar.current
        let store = AgeGateStore.shared
        return rules(
            category: store.category,
            adultYearMonth: store.effectiveAdultYearMonth(currentUserId: userId),
            homeRegionId: store.homeRegionId,
            currentYearMonth: calendar.component(.year, from: now) * 100 + calendar.component(.month, from: now)
        )
    }
}

/// SRS L125: the one read of each teen switch outside location. `rules` is
/// `TeenSessionPolicy`'s answer for the session: nil (an adult, a child, no answer) leaves
/// everything as it is today; a child keeps its own postures, which these never relax.
enum TeenSwitchReads {
    static func adsAllowed(_ rules: TeenRules?) -> Bool { rules?.adsAllowed ?? true }
    static func analyticsAllowed(_ rules: TeenRules?) -> Bool { rules?.analyticsAllowed ?? true }
    static func returnStreakAllowed(_ rules: TeenRules?) -> Bool { rules?.returnStreakAllowed ?? true }

    /// Only the two come-back reminders (the inactive-trip reminder and the streak
    /// reminder) follow the switch; invites and milestones are untouched.
    static func notificationAllowed(_ kind: NotificationEligibilityKind, _ rules: TeenRules?) -> Bool {
        switch kind {
        case .inactiveActiveTripReminder, .returnStreakReminder:
            return rules?.comeBackRemindersAllowed ?? true
        case .tripInvite, .friendInvite, .familyInvite, .milestone:
            return true
        }
    }
}

/// SRS L125: the one read of each teen location switch. Same rule as `TeenSwitchReads`: nil
/// rules (an adult, a child, no answer) leave everything as it is today, and a child keeps
/// its own location hold, which these never relax.
enum TeenLocationReads {
    /// The three location switches in Privacy & Permissions start off for a teen: a teen
    /// session stores `false` for a switch with no stored value, once
    /// (`LocationSettingsBootstrap.storeTeenStartingValues`). Everyone else keeps the
    /// registered starting value, on.
    static func storesOffStartingValue(_ rules: TeenRules?) -> Bool {
        guard let rules else { return false }
        return !rules.locationSwitchesStartOn
    }

    /// Only the AUTOMATIC permission requests and the position reads follow the block: a
    /// permission request the teen asked for with their own tap always goes through. The
    /// child gate is separate and never relaxed by this.
    static func allowsPermissionRequest(isTeenBlocked: Bool, askedByPlayer: Bool) -> Bool {
        askedByPlayer || !isTeenBlocked
    }

    /// Location forced off as for a child: a place whose rules say no precise location.
    static func forcesLocationOff(_ rules: TeenRules?) -> Bool {
        guard let rules else { return false }
        return !rules.preciseLocationAllowed
    }

    /// No position read and no location permission asked: the case above, or a teen with
    /// all three switches off. One switch on, and the app behaves as for an adult.
    static func blocksPositionReading(_ rules: TeenRules?, isAnyLocationSwitchOn: Bool) -> Bool {
        guard let rules else { return false }
        return forcesLocationOff(rules) || !isAnyLocationSwitchOn
    }

    /// The app's own sign: only in a teen session whose rules say so, while a position is read.
    static func showsSignal(_ rules: TeenRules?, isReadingPosition: Bool) -> Bool {
        (rules?.showsLocationSignal ?? false) && isReadingPosition
    }
}

/// SRS L125 v2 (owner 2026-12-22, "Teen should be similar to child, in terms of how it is
/// set"): the player's own 13-to-17 answer is sent once, for an account made on this phone
/// during that answer (`declareTeenRegistration`, the teen twin of `declareChildRegistration`).
/// The phone never writes the month in any other way.
struct TeenDeclaration: Equatable, Sendable {
    let adultYearMonth: Int
    let source: TeenDeclarationSource

    /// `AgeGateStore`'s stored form, "YYYYMM|source".
    var storedValue: String { "\(adultYearMonth)|\(source.rawValue)" }

    init(adultYearMonth: Int, source: TeenDeclarationSource) {
        self.adultYearMonth = adultYearMonth
        self.source = source
    }

    init?(storedValue: String) {
        let parts = storedValue.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, let month = Int(parts[0]), let source = TeenDeclarationSource(rawValue: parts[1]) else {
            return nil
        }
        self.init(adultYearMonth: month, source: source)
    }
}

enum TeenDeclarationPolicy {
    /// Pure. What an account made during this answer declares: a 13-to-17 answer whose
    /// month has not passed, with the month's source (the age screen when none was stored).
    /// An adult answer, a child answer or no answer declares nothing.
    static func declaration(
        category: AgeGateCategory?,
        adultYearMonth: Int?,
        source: TeenDeclarationSource?,
        currentYearMonth: Int
    ) -> TeenDeclaration? {
        guard category == .teenAdult, let adultYearMonth, adultYearMonth >= currentYearMonth else { return nil }
        return TeenDeclaration(adultYearMonth: adultYearMonth, source: source ?? .ageScreen)
    }

    /// The server's reply to `declareTeenRegistration` (`UserRepository.declareTeenRegistration`).
    struct Reply: Equatable, Sendable {
        enum Group: String, Equatable, Sendable { case child, teen }
        let group: Group
        /// The stored month (the first one sent wins); nil for a child.
        let adultYearMonth: Int?
        let alreadyDeclared: Bool
    }

    /// Pure. Whether a failed declaration is dropped (the server refused the month or the
    /// source: sending it again cannot succeed) instead of kept for the next try.
    static func dropsPending(afterErrorCode code: Int?) -> Bool {
        code == invalidArgumentCode
    }

    /// `FunctionsErrorCode.invalidArgument.rawValue`, kept here so the policy stays pure.
    static let invalidArgumentCode = 3

    /// The current month in UTC, as the server reads it (`isValidAdultYearMonth`, the
    /// passed-month delete rule), whatever the phone's time zone.
    static func currentYearMonth(_ now: Date = .now) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar.component(.year, from: now) * 100 + calendar.component(.month, from: now)
    }
}

/// SRS L125 v2: an age group, youngest first. A later adult month is a younger teen.
enum TeenAgeGroup: Equatable, Sendable {
    case child
    case teen(adultYearMonth: Int)
    case adult

    /// Pure. True when `self` is older than `other`: adult over teen or child; teen over
    /// child; a teen with an earlier adult month over one with a later month.
    func isOlder(than other: TeenAgeGroup) -> Bool {
        switch (self, other) {
        case (.adult, .adult), (.child, _), (_, .adult):
            return false
        case (.adult, _):
            return true
        case (.teen, .child):
            return true
        case let (.teen(mine), .teen(theirs)):
            return mine < theirs
        }
    }
}

/// SRS L125 v2, point 3: signing in to an account the server already knows. The server's
/// group is taken; when the answer given at this phone's age screen is OLDER than it, the
/// player sees once (per answer and account) "We have you marked as younger…". It never
/// blocks.
enum TeenComparisonPolicy {
    /// Pure. The group this phone's answer gives: nil without an answer.
    static func phoneGroup(category: AgeGateCategory?, adultYearMonth: Int?, currentYearMonth: Int) -> TeenAgeGroup? {
        switch category {
        case nil:
            return nil
        case .under13:
            return .child
        case .teenAdult:
            guard let adultYearMonth, adultYearMonth >= currentYearMonth else { return .adult }
            return .teen(adultYearMonth: adultYearMonth)
        }
    }

    /// Pure. The server's group: the child flag wins; then a teen record whose month has not
    /// passed; else an adult.
    static func serverGroup(isChildAccount: Bool, recordMonth: Int?, currentYearMonth: Int) -> TeenAgeGroup {
        if isChildAccount { return .child }
        guard let recordMonth, recordMonth >= currentYearMonth else { return .adult }
        return .teen(adultYearMonth: recordMonth)
    }

    /// Pure. Whether the notice is shown for this comparison.
    static func showsNotice(phoneGroup: TeenAgeGroup?, serverGroup: TeenAgeGroup) -> Bool {
        phoneGroup?.isOlder(than: serverGroup) ?? false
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
