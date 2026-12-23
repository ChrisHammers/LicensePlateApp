//
//  AgeGateStore.swift
//  LicensePlateApp
//
//  COPPA F-6 (FR-27 amended, D-3): device-local record of the neutral age screen's
//  outcome. Stores ONLY the derived category and the answer timestamp — never the
//  birth year itself (data minimization) — and, since SRS L110, the home state or province
//  chosen on the same screen. No SwiftData involvement (frozen schema).
//
//  F-7 consumes `category` / `isResolved` / `answeredAt` for ad/analytics postures;
//  this store deliberately contains no ad, analytics, location, or paywall logic.
//

import Foundation
import Combine

/// Derived age category from the neutral age screen. The birth year is discarded
/// immediately after derivation and is never persisted or logged.
enum AgeGateCategory: String {
    case under13 = "under13"
    case teenAdult = "teen_adult"
}

enum AgeGateStoreKeys {
    static let category = "ageGate.category"
    static let answeredAt = "ageGate.answeredAt"
    static let pendingChildDeclaration = "ageGate.pendingChildDeclaration"
    static let pendingDeclarationUserIds = "ageGate.pendingDeclarationUserIds"
    static let declaredChildUserIds = "ageGate.declaredChildUserIds"
    static let detachedIdentityUserIds = "ageGate.detachedIdentityUserIds"
    /// FR-110(a): the age-out marker. Device-scoped PROTECTION state like the declared-uid
    /// history — deliberately NOT cleared by `clearAnswer()` or a correction, because the
    /// inputs that produced it are discarded and can never be backfilled.
    static let ageOutYearMonth = "ageGate.ageOutYearMonth"
    /// FR-74 (F-30) retry-deterrence marker: the instant an under-13 answer's cooldown
    /// lapses, as `timeIntervalSince1970`. Armed by `clearAnswer()` when the answer it
    /// ends was `under13` — i.e. an under-13 answer leaves protective residue behind on
    /// the DEVICE even after the epoch that gave it is over.
    ///
    /// Placement is deliberate (SRS v3.1 note): this is NOT a fourth ad-hoc device store.
    /// It lives in `AgeGateStore`'s existing key family beside the epoch answer, the
    /// declared-uid history and the detached-uid ratchet, so the whole precedence surface
    /// stays one document. Device-local, never synced, never written to Firestore.
    static let under13CooldownUntil = "ageGate.under13CooldownUntil"
    /// SRS L71 (item 15, owner 2026-12-14): the uid of a credential-less session the Keychain
    /// handed back on a launch where this install had no local copy of it. See
    /// `AgeGateStore.markKeychainRestoredSession(userId:)`.
    static let keychainRestoredSessionUserId = "ageGate.keychainRestoredSessionUserId"
    static let keychainRestoredSessionHadNoServerRecord = "ageGate.keychainRestoredSessionHadNoServerRecord"
    /// SRS L110 (owner 2026-12-19): the home state or province chosen with the age answer
    /// (a `PlateRegion.id`, or `HomeRegion.elsewhereId`). It belongs to the answer it was
    /// given with: whatever ends the answer removes it.
    static let homeRegionId = "ageGate.homeRegionId"
    /// SRS L125 (owner 2026-12-21): the month a teen turns adult, `(birthYear + adultAge) *
    /// 100 + birthMonth`. Kept only with a `.teenAdult` answer; removed with the answer like
    /// the home place.
    static let adultYearMonth = "ageGate.adultYearMonth"
    /// SRS L125 v2 (owner 2026-12-22): where the stored month came from, a
    /// `TeenDeclarationSource` raw value ("apple" or "age_screen"). Removed with the month.
    static let adultYearMonthSource = "ageGate.adultYearMonthSource"
    /// SRS L125 v2: accounts made on this phone during a 13-to-17 answer whose
    /// `declareTeenRegistration` has not landed yet, `uid → "YYYYMM|source"`. Kept across
    /// sign-out like the child's pending set; removed when the call lands or is refused.
    static let pendingTeenDeclarations = "ageGate.pendingTeenDeclarations"
    /// SRS L125 v2: per account, `uid → answerKey` of the answer its server age group was
    /// compared with (or that it was made on). The "marked as younger" notice is shown at
    /// most once per answer and account.
    static let teenComparedAnswerKeys = "ageGate.teenComparedAnswerKeys"
    /// SRS L125 v2: every account the teen bind has run for (declared or not). It never runs
    /// again for one of them: a parent's later change is never undone by re-declaring this
    /// phone's old answer (the child's `declaredChildUserIds` guard, for the teen).
    static let teenBoundUserIds = "ageGate.teenBoundUserIds"
    /// SRS L125 v2: the server's month TAKEN for one signed-in account (absent with the uid
    /// key present: no record, not a teen), and that account's uid. Kept apart from the
    /// answer's own month, which is the only one carried and declared.
    static let accountAdultYearMonth = "ageGate.accountAdultYearMonth"
    static let accountAdultYearMonthUserId = "ageGate.accountAdultYearMonthUserId"
}

/// SRS L125 v2: where a teen's month came from, sent with `declareTeenRegistration`.
enum TeenDeclarationSource: String, Equatable, Sendable {
    /// Apple's age range at the age screen gave the month.
    case apple
    /// The month and year typed at the age screen.
    case ageScreen = "age_screen"
}

/// UserDefaults-backed age-gate state (no SwiftData; follows `FirstSessionState` idiom).
@MainActor
final class AgeGateStore: ObservableObject {
    static let shared = AgeGateStore()

    /// Bumped on every mutation so SwiftUI surfaces can react (DeferredProfileSetupStore idiom).
    @Published private(set) var revision = 0

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Derivation (FR-27, amended FR-55 v3.7: exact boundary from month + year)

    /// Exact-boundary classification: `.teenAdult` only when the 13th-birthday MONTH is
    /// strictly in the past — `(currentYear, currentMonth) > (birthYear + 13, birthMonth)`.
    ///
    /// The residual ambiguity is NOT eliminated, only shrunk — and still resolved
    /// protectively: the day is never asked for (deliberate minimization), so a person in
    /// their birthday month may be 12 or 13, and that cohort classifies `.under13`.
    /// Month+year shrinks the ambiguous population from roughly half a birth-year cohort
    /// to one twelfth of one; the conservative tiebreak remains load-bearing and MUST NOT
    /// be "simplified" into an exact comparison by a future implementer.
    ///
    /// BOUNDARY SYMMETRY (FR-55 ↔ AGEOUT FR-110/FR-111, verified, do not touch): this
    /// gate rule (birthday month ⇒ still `.under13`) and AGEOUT's detection rule
    /// (`ageOutYearMonth < currentYearMonth`, STRICT) agree exactly — born 2014-03 ⇒
    /// marker 202703: Feb 2027 child, MARCH 2027 STILL CHILD, Apr 2027 ages out.
    /// Protection runs through the whole birthday month at both ends; flipping either
    /// comparison ages a child out during a month they may still be 12.
    ///
    /// SRS L110: `ageLine` is the line for the player's home place (`AgeLinePolicy`): 13,
    /// and 14 for Quebec. The case names are older than the table: `.under13` means "younger
    /// than the line of their place" (a 13-year-old from Quebec), `.teenAdult` the rest.
    static func category(
        forBirthMonth birthMonth: Int,
        birthYear: Int,
        currentMonth: Int,
        currentYear: Int,
        ageLine: Int = AgeLinePolicy.defaultAgeLine
    ) -> AgeGateCategory {
        currentYear * 100 + currentMonth
            > ageOutYearMonth(forBirthMonth: birthMonth, birthYear: birthYear, ageLine: ageLine)
            ? .teenAdult
            : .under13
    }

    /// FR-110(a): the age-out marker — `(birthYear + 13) * 100 + birthMonth` (born
    /// 2014-03 ⇒ `202703`), one comparable integer. Honest framing, per the SRS: this is
    /// losslessly reversible to the birth year-month (subtract 1300), so persisting it is
    /// EQUIVALENT to storing month+year — what is actually minimized is the DAY, which is
    /// never asked for. The reversibility is deliberate and load-bearing (FR-117 shows a
    /// parent the date being confirmed); a year-month is not an identifier.
    static func ageOutYearMonth(
        forBirthMonth birthMonth: Int,
        birthYear: Int,
        ageLine: Int = AgeLinePolicy.defaultAgeLine
    ) -> Int {
        (birthYear + ageLine) * 100 + birthMonth
    }

    /// SRS L125: the month a teen turns adult — `(birthYear + adultAge) * 100 + birthMonth`.
    /// Like the age-out marker it gives the birth month and year back; that is why it is
    /// kept only for a teen and only in an owner-only place on the server.
    static func adultYearMonth(
        forBirthMonth birthMonth: Int,
        birthYear: Int,
        adultAge: Int = TeenRulesPolicy.defaultAdultAge
    ) -> Int {
        (birthYear + adultAge) * 100 + birthMonth
    }

    // MARK: - Read surface (consumed by F-7)

    var category: AgeGateCategory? {
        guard let raw = defaults.string(forKey: AgeGateStoreKeys.category) else { return nil }
        return AgeGateCategory(rawValue: raw)
    }

    var answeredAt: Date? {
        let interval = defaults.double(forKey: AgeGateStoreKeys.answeredAt)
        return interval > 0 ? Date(timeIntervalSince1970: interval) : nil
    }

    /// FR-110(a): the persisted age-out marker for this device's under-13 lineage, or
    /// `nil` when no under-13 answer with birth data has ever been recorded here.
    /// Survives `clearAnswer()` and correction — see the key's doc comment.
    var ageOutYearMonth: Int? {
        let value = defaults.integer(forKey: AgeGateStoreKeys.ageOutYearMonth)
        return value > 0 ? value : nil
    }

    /// True once the neutral age screen has been answered on this device.
    var isResolved: Bool {
        category != nil
    }

    /// SRS L110: the home state or province chosen with the current age answer, or `nil`
    /// (no answer, or an answer recorded without the screen). `isResolved` does not depend
    /// on it.
    var homeRegionId: String? {
        defaults.string(forKey: AgeGateStoreKeys.homeRegionId)
    }

    /// SRS L125: the month a teen turns adult from THIS phone's answer, or `nil` (an adult
    /// answer, a child, no answer). SRS L125 v2: only this month is carried across a
    /// sign-out and declared; the rules read `effectiveAdultYearMonth`.
    var adultYearMonth: Int? {
        let value = defaults.integer(forKey: AgeGateStoreKeys.adultYearMonth)
        return value > 0 ? value : nil
    }

    /// SRS L125 v2: where the answer's month came from; nil without a month.
    var adultYearMonthSource: TeenDeclarationSource? {
        defaults.string(forKey: AgeGateStoreKeys.adultYearMonthSource).flatMap(TeenDeclarationSource.init(rawValue:))
    }

    /// SRS L125 v2: the server's month taken for `userId` this phone holds: `.some(nil)` =
    /// the account has no record (not a teen); `nil` = nothing taken for that account.
    func takenAdultYearMonth(forUserId userId: String?) -> Int?? {
        guard let userId, !userId.isEmpty,
              defaults.string(forKey: AgeGateStoreKeys.accountAdultYearMonthUserId) == userId else { return nil }
        let value = defaults.integer(forKey: AgeGateStoreKeys.accountAdultYearMonth)
        return .some(value > 0 ? value : nil)
    }

    /// SRS L125 v2: takes the server's month for the signed-in `userId` (nil: no record).
    /// Never touches the answer's own month or its source.
    func recordTakenAdultYearMonth(_ adultYearMonth: Int?, userId: String) {
        guard !userId.isEmpty else { return }
        defaults.set(userId, forKey: AgeGateStoreKeys.accountAdultYearMonthUserId)
        if let adultYearMonth {
            defaults.set(adultYearMonth, forKey: AgeGateStoreKeys.accountAdultYearMonth)
        } else {
            defaults.removeObject(forKey: AgeGateStoreKeys.accountAdultYearMonth)
        }
        revision += 1
    }

    /// SRS L125 v2: removes the server's month taken for an account (every sign-out, account
    /// deletion and local purge).
    func clearTakenAdultYearMonth() {
        guard defaults.object(forKey: AgeGateStoreKeys.accountAdultYearMonthUserId) != nil
            || defaults.object(forKey: AgeGateStoreKeys.accountAdultYearMonth) != nil else { return }
        defaults.removeObject(forKey: AgeGateStoreKeys.accountAdultYearMonthUserId)
        defaults.removeObject(forKey: AgeGateStoreKeys.accountAdultYearMonth)
        revision += 1
    }

    /// SRS L125 v2: the month the teen rules read for the signed-in account: the server's
    /// month once taken for that account, else this phone's answer.
    func effectiveAdultYearMonth(currentUserId: String?) -> Int? {
        if let taken = takenAdultYearMonth(forUserId: currentUserId) { return taken }
        return adultYearMonth
    }

    // MARK: - FR-74 retry deterrence (F-30)

    /// The instant this device's under-13 retry cooldown lapses, or `nil` when no
    /// under-13 answer has ever been ended here. See `AgeGateRetryCooldownPolicy`.
    var under13CooldownUntil: Date? {
        let interval = defaults.double(forKey: AgeGateStoreKeys.under13CooldownUntil)
        return interval > 0 ? Date(timeIntervalSince1970: interval) : nil
    }

    /// FR-74: whether the deterrence window is open right now. Time-bounded by
    /// construction — an expired marker reads inactive without being rewritten, so an
    /// offline device cannot be held past the window by a missed cleanup pass.
    func isUnder13RetryCooldownActive(now: Date = .now) -> Bool {
        AgeGateRetryCooldownPolicy.isCooldownActive(until: under13CooldownUntil, now: now)
    }

    /// FR-74(b): a 13+ answer given while the deterrence window is open. The account
    /// still provisions; the SESSION posture is held at the `.ratchetedAnonymous`
    /// equivalent until the window lapses (`ChildSessionPosturePolicy`).
    func isUnder13RetryCooldownHeld(now: Date = .now) -> Bool {
        AgeGateRetryCooldownPolicy.holdsSessionPosture(
            category: category,
            isCooldownActive: isUnder13RetryCooldownActive(now: now)
        )
    }

    /// True while the CURRENT identity epoch carries an under-13 answer, i.e. every uid
    /// this epoch provisions still owes a `declareChildRegistration`. Set by the answer,
    /// cleared only when the epoch ends (`clearAnswer`) — delivering one uid's
    /// declaration no longer "spends" the answer for the rest of the epoch.
    var hasPendingChildDeclaration: Bool {
        defaults.bool(forKey: AgeGateStoreKeys.pendingChildDeclaration)
    }

    /// Uids created/upgraded by the under-13 flow whose `declareChildRegistration` has
    /// not been confirmed yet. Declarations and profile-write holds may target ONLY
    /// these uids — a stored answer can never declare or hold any other (pre-existing)
    /// account (incident-1). While a uid is here, its profile write is held (FR-27
    /// ordering).
    ///
    /// A SET, not one slot: a single identity epoch can provision more than one uid
    /// (the deferred guest uid, then a fresh registration uid when an anonymous link
    /// fails). Binding a later uid must never release the earlier uid's hold.
    var pendingDeclarationUserIds: Set<String> {
        Set(defaults.stringArray(forKey: AgeGateStoreKeys.pendingDeclarationUserIds) ?? [])
    }

    /// True when `userId` is a uid this device provisioned under an under-13 answer and
    /// still owes a declaration for.
    func isPendingDeclaration(userId: String?) -> Bool {
        guard let userId, !userId.isEmpty else { return false }
        return pendingDeclarationUserIds.contains(userId)
    }

    /// True while ANY uid on this device still owes a declaration. The device-level
    /// correction (ratchet + stored answer) may never lift while this holds: an
    /// undelivered declaration means the server was never told about a child this
    /// device knows about.
    var hasOutstandingChildDeclaration: Bool {
        !pendingDeclarationUserIds.isEmpty
    }

    /// Uids this device successfully declared as child registrations. Used to bind the
    /// restricted state (FR-28) to the declared identity lineage rather than the whole
    /// device, so a different (adult) sign-in is not sync-held by another user's answer.
    /// Persists across sign-out (protective history; F-7's ratchet consumes it).
    func isDeclaredChildUserId(_ userId: String?) -> Bool {
        guard let userId, !userId.isEmpty else { return false }
        return declaredChildUserIds.contains(userId)
    }

    /// F-7 (FR-39): whether this device ever declared any child registration —
    /// feeds the pre-`MobileAds.start()` device-level stamp.
    var hasDeclaredChildHistory: Bool {
        !declaredChildUserIds.isEmpty
    }

    var declaredChildUserIds: Set<String> {
        Set(defaults.stringArray(forKey: AgeGateStoreKeys.declaredChildUserIds) ?? [])
    }

    /// FR-60(c) zombie guard — uids this device has DETACHED because the identity no longer
    /// exists server-side (a captain declined, or a parent used remove-and-delete, and the
    /// cleanup removed both the Auth user and `users/{uid}`).
    ///
    /// The device keeps the uid in three places the server cannot reach — the Keychain Auth
    /// session, `AppUser.firebaseUID`, and `declaredChildUserIds` — so without this the dead
    /// uid stays addressable: `updateLoginTimestampsInFirestore` and the `appPrefs` writers
    /// both use `setData(merge: true)`, which CREATES the document, and the resurrected doc
    /// cannot carry `isChildAccount` (rules forbid it on create), so it reads back as an
    /// adult. Once an identity is detached, no writer on this device may address it again.
    ///
    /// Distinct from `pendingDeclarationUserIds` on purpose: that set holds a write until a
    /// declaration lands and then RELEASES it, which is exactly why it never covered this —
    /// a deleted account's declaration had already landed.
    var detachedIdentityUserIds: Set<String> {
        Set(defaults.stringArray(forKey: AgeGateStoreKeys.detachedIdentityUserIds) ?? [])
    }

    /// True when `userId` is an identity this device has retired. Read by every self-doc
    /// writer and by the session bootstrap, which must never re-adopt a retired uid — not
    /// even when a `users/{uid}` document exists for it again (a resurrection write is
    /// exactly how the deletion stopped being detectable, see
    /// `DetachedIdentityDetectionPolicy`).
    func isIdentityDetached(_ userId: String?) -> Bool {
        guard let userId, !userId.isEmpty else { return false }
        return detachedIdentityUserIds.contains(userId)
    }

    /// SRS L71 (item 15, owner 2026-12-14): true when `userId` is the credential-less session
    /// the Keychain handed back on a launch where this install had no local copy of it — an
    /// account left behind by a deleted install, never a guest of this install.
    func isKeychainRestoredSession(_ userId: String?) -> Bool {
        guard let userId, !userId.isEmpty else { return false }
        return defaults.string(forKey: AgeGateStoreKeys.keychainRestoredSessionUserId) == userId
    }

    // MARK: - Mutations

    /// Records the derived answer for the current flow. Protective direction only: an
    /// existing `under13` answer is never overwritten by a later `teenAdult` answer
    /// within the same flow lifetime (clearing happens at sign-out; parent correction
    /// flows land in F-8).
    ///
    /// SRS L110: `homeRegionId` is the place chosen with this answer. A call without one
    /// keeps the stored place when the answer stays the same (e.g. FR-26's re-assert) and
    /// drops it when the answer changes, so a place never outlives the answer it came with.
    ///
    /// SRS L125: `adultYearMonth` is the month a teen turns adult. Kept only for a
    /// `.teenAdult` answer; a child answer, or a `.teenAdult` answer without one (an adult),
    /// removes it. SRS L125 v2: `adultYearMonthSource` is kept with it (default: the age
    /// screen).
    func recordAnswer(
        _ newCategory: AgeGateCategory,
        ageOutYearMonth: Int? = nil,
        homeRegionId: String? = nil,
        adultYearMonth: Int? = nil,
        adultYearMonthSource: TeenDeclarationSource? = nil,
        at date: Date = .now
    ) {
        if category == .under13, newCategory == .teenAdult {
            return
        }
        if let homeRegionId {
            defaults.set(homeRegionId, forKey: AgeGateStoreKeys.homeRegionId)
        } else if category != newCategory {
            defaults.removeObject(forKey: AgeGateStoreKeys.homeRegionId)
        }
        if newCategory == .teenAdult, let adultYearMonth {
            defaults.set(adultYearMonth, forKey: AgeGateStoreKeys.adultYearMonth)
            defaults.set(
                (adultYearMonthSource ?? .ageScreen).rawValue,
                forKey: AgeGateStoreKeys.adultYearMonthSource
            )
        } else {
            defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonth)
            defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonthSource)
        }
        defaults.set(newCategory.rawValue, forKey: AgeGateStoreKeys.category)
        defaults.set(date.timeIntervalSince1970, forKey: AgeGateStoreKeys.answeredAt)
        if newCategory == .under13 {
            defaults.set(true, forKey: AgeGateStoreKeys.pendingChildDeclaration)
            // FR-110(a): capture the age-out marker while the inputs still exist —
            // the gate's submit is the ONLY moment they do. A marker-less under-13
            // call (e.g. FR-26's re-assert, which has no birth data) leaves any
            // existing marker in place rather than erasing it.
            if let ageOutYearMonth {
                defaults.set(ageOutYearMonth, forKey: AgeGateStoreKeys.ageOutYearMonth)
            }
        }
        revision += 1
    }

    /// SRS L125: sets or removes the answer's month without touching the rest of the answer.
    /// SRS L125 v2: used only to remove a month that has passed; the server's month goes to
    /// `recordTakenAdultYearMonth`, never here. Does nothing for an under-13 answer.
    func recordAdultYearMonth(_ adultYearMonth: Int?) {
        guard category != .under13 else { return }
        if let adultYearMonth {
            defaults.set(adultYearMonth, forKey: AgeGateStoreKeys.adultYearMonth)
        } else {
            defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonth)
        }
        defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonthSource)
        revision += 1
    }

    // MARK: - SRS L125 v2: the player's own teen answer (`declareTeenRegistration`)

    /// The current answer's key for the notice-once rule: its content (the group answered
    /// and the answer's own month), so the same answer carried across a sign-out keeps its
    /// key. nil without an answer.
    var answerKey: String? {
        guard let category else { return nil }
        return "\(category.rawValue)|\(adultYearMonth.map(String.init) ?? "-")"
    }

    /// Accounts made on this phone during a 13-to-17 answer whose declaration has not landed.
    var pendingTeenDeclarations: [String: TeenDeclaration] {
        let raw = defaults.dictionary(forKey: AgeGateStoreKeys.pendingTeenDeclarations) as? [String: String] ?? [:]
        return raw.compactMapValues(TeenDeclaration.init(storedValue:))
    }

    func pendingTeenDeclaration(forUserId userId: String?) -> TeenDeclaration? {
        guard let userId, !userId.isEmpty else { return nil }
        return pendingTeenDeclarations[userId]
    }

    /// Called at the same synchronous bind points as `bindPendingDeclaration` (an account
    /// this flow just made: the share-code guest, a new account with no server record,
    /// create-account). Two things:
    /// - the account was made on the current answer, so its server group is never compared
    ///   with that answer (the notice is for an account the server already knew);
    /// - a 13-to-17 answer whose month has not passed (`TeenDeclarationPolicy`) is bound to
    ///   the account with its source, for `FirebaseAuthService.ensureFlowTeenDeclaration`.
    func bindTeenDeclaration(toUserId userId: String, currentYearMonth: Int) {
        guard !userId.isEmpty else { return }
        // Once per account, ever: an account bound before is known to the server.
        var bound = Set(defaults.stringArray(forKey: AgeGateStoreKeys.teenBoundUserIds) ?? [])
        guard bound.insert(userId).inserted else { return }
        defaults.set(Array(bound), forKey: AgeGateStoreKeys.teenBoundUserIds)
        if let answerKey {
            markTeenAnswerCompared(userId: userId, answerKey: answerKey)
        }
        guard let declaration = TeenDeclarationPolicy.declaration(
            category: category,
            adultYearMonth: adultYearMonth,
            source: adultYearMonthSource,
            currentYearMonth: currentYearMonth
        ) else { return }
        var raw = defaults.dictionary(forKey: AgeGateStoreKeys.pendingTeenDeclarations) as? [String: String] ?? [:]
        guard raw[userId] == nil else { return }
        raw[userId] = declaration.storedValue
        defaults.set(raw, forKey: AgeGateStoreKeys.pendingTeenDeclarations)
        revision += 1
    }

    /// The declaration landed, or the server refused it for good: nothing left to send.
    func settleTeenDeclaration(userId: String) {
        var raw = defaults.dictionary(forKey: AgeGateStoreKeys.pendingTeenDeclarations) as? [String: String] ?? [:]
        guard raw.removeValue(forKey: userId) != nil else { return }
        defaults.set(raw, forKey: AgeGateStoreKeys.pendingTeenDeclarations)
        revision += 1
    }

    /// SRS L125 v2: this answer was already compared with `userId`'s server group (the
    /// notice was shown, or was not needed), or the account was made on it.
    func hasComparedTeenAnswer(userId: String, answerKey: String) -> Bool {
        teenComparedAnswerKeys[userId] == answerKey
    }

    /// Marks it compared, for that account only: once no notice is needed, or once the
    /// notice is on screen.
    func markTeenAnswerCompared(userId: String, answerKey: String) {
        guard !userId.isEmpty else { return }
        var keys = teenComparedAnswerKeys
        keys[userId] = answerKey
        defaults.set(keys, forKey: AgeGateStoreKeys.teenComparedAnswerKeys)
    }

    private var teenComparedAnswerKeys: [String: String] {
        defaults.dictionary(forKey: AgeGateStoreKeys.teenComparedAnswerKeys) as? [String: String] ?? [:]
    }

    /// Binds the epoch's under-13 answer to a uid the flow just created or upgraded.
    /// EVERY uid an under-13 epoch provisions is bound — not only the first one to
    /// reach a declaration site — so a second provisioning inside the same epoch can
    /// never slip through as an ordinary adult account.
    ///
    /// Scoped by the CURRENT epoch's answer, so an epoch that never answered under-13
    /// (or whose answer was cleared at sign-out) binds nothing: a stale answer still
    /// cannot hold or declare a pre-existing account (incident-1/incident-2).
    func bindPendingDeclaration(toUserId userId: String) {
        guard category == .under13, !userId.isEmpty else { return }
        guard !isDeclaredChildUserId(userId) else { return }
        var ids = pendingDeclarationUserIds
        guard ids.insert(userId).inserted else { return }
        defaults.set(Array(ids), forKey: AgeGateStoreKeys.pendingDeclarationUserIds)
        revision += 1
    }

    /// Binds `userId` if the current epoch requires it and reports whether it still
    /// owes a declaration. This is the whole pre-network decision made by
    /// `FirebaseAuthService.ensureFlowChildDeclaration`, exposed as one call so the
    /// declare-before-write ordering is testable without Firebase.
    @discardableResult
    func bindAndCheckDeclarationOutstanding(forFlowUserId userId: String) -> Bool {
        bindPendingDeclaration(toUserId: userId)
        return isPendingDeclaration(userId: userId)
    }

    /// Marks the under-13 declaration as delivered for `userId` (the declared uid).
    /// The epoch's answer itself is NOT consumed: any further uid the same epoch
    /// provisions must be declared too.
    func markChildDeclarationSent(userId: String) {
        guard !userId.isEmpty else { return }
        var pending = pendingDeclarationUserIds
        pending.remove(userId)
        defaults.set(Array(pending), forKey: AgeGateStoreKeys.pendingDeclarationUserIds)
        var ids = declaredChildUserIds
        ids.insert(userId)
        defaults.set(Array(ids), forKey: AgeGateStoreKeys.declaredChildUserIds)
        revision += 1
    }

    /// COPPA F-8 (FR-5/FR-25 client half): a manager-authorized CORRECTION cleared this
    /// uid's server flag, so the device's under-13 lineage for that uid is no longer
    /// true and must not keep applying child postures until reinstall.
    ///
    /// Authority: only the server can clear `isChildAccount`, and only a family manager
    /// can ask it to (`setFamilyMemberChildStatus` / approval with explicit
    /// `isChild: false`). A FRESH, EXPLICIT server read of `false` for a DECLARED uid is
    /// therefore authoritative — unlike a revocation, where the flag stays TRUE and
    /// nothing here runs. This is the one and only path that removes a uid from the
    /// declared history.
    ///
    /// F-6×F-8 MERGE DECISION (deliberate, not mechanical): this retires ONLY confirmed
    /// `declaredChildUserIds`. It must NEVER drop a uid from `pendingDeclarationUserIds`.
    /// A pending uid is one whose declaration never reached the server, so the server
    /// was never told it is a child — a `false` there is the MISSING DECLARATION, not a
    /// manager's decision, and there is no authority behind it to honor. Dropping it
    /// would release that uid's profile-write hold and let the very account this device
    /// knows to be a child be written out as an adult, permanently.
    func clearDeclaredChildUserId(_ userId: String) {
        guard !userId.isEmpty else { return }
        var ids = declaredChildUserIds
        guard ids.remove(userId) != nil else { return }
        defaults.set(Array(ids), forKey: AgeGateStoreKeys.declaredChildUserIds)
        revision += 1
    }

    /// Device-level half of the same correction: the stored under-13 ANSWER is what
    /// `isLocationRestrictedForCurrentFlow` and the guest-provisioning gate read, and it
    /// is not uid-scoped. It may only be dropped once no child lineage remains on this
    /// device — the caller enforces that (`ChildDeviceCorrectionPolicy`). A `teenAdult`
    /// answer is left alone; there is nothing protective to lift.
    ///
    /// Fail-closed guard (defense in depth, independent of the caller): an undelivered
    /// declaration is an unfulfilled promise about a specific account, so the epoch
    /// answer and the pending set both survive while one is outstanding.
    func clearUnder13AnswerAfterCorrection() {
        guard category == .under13 else { return }
        guard !hasOutstandingChildDeclaration else { return }
        defaults.removeObject(forKey: AgeGateStoreKeys.category)
        defaults.removeObject(forKey: AgeGateStoreKeys.answeredAt)
        defaults.removeObject(forKey: AgeGateStoreKeys.pendingChildDeclaration)
        defaults.removeObject(forKey: AgeGateStoreKeys.homeRegionId)
        defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonth)
        defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonthSource)
        revision += 1
    }

    /// Records that this device has stopped using `userId` as an identity, because the
    /// account behind it is gone server-side (FR-60(c) decline/deletion cleanup) or because
    /// the session was a restored identity this device's current age answer does not own.
    ///
    /// One-way in every path except one. The original reasoning — "a detached anonymous uid is
    /// unrecoverable by construction, it has no credentials, so there is no future in which
    /// writing to it again is correct" — held until FR-84 (F-41) built exactly that future:
    /// a parent-issued transfer code IS the credential path this comment said could not exist.
    /// The single sanctioned release is `releaseDetachedIdentityAfterTransfer(userId:)` below,
    /// which runs only on a server-verified, guardian-authorized adoption. Every other caller
    /// still treats this as a permanent protective ratchet, like `declaredChildUserIds`.
    func markIdentityDetached(userId: String) {
        guard !userId.isEmpty else { return }
        var ids = detachedIdentityUserIds
        guard ids.insert(userId).inserted else { return }
        defaults.set(Array(ids), forKey: AgeGateStoreKeys.detachedIdentityUserIds)
        revision += 1
    }

    /// SRS L71 (item 15, owner 2026-12-14): records the credential-less session the Keychain
    /// handed back on a launch where this install had no local copy of it.
    ///
    /// UserDefaults does not survive an app delete and the Keychain does, so after a reinstall
    /// this is set again on the first launch and survives a kill before the age answer.
    /// Written ONLY by `FirebaseAuthService.initializeAuthState`, before its first await.
    /// Cleared by `clearKeychainRestoredSession()` when the first-run flow finishes. Until
    /// then a drop retires the uid on this phone (`markIdentityDetached`), and a transfer
    /// adoption of the same uid binds it, which `RestoredIdentityAgeAnswerPolicy` checks first.
    func markKeychainRestoredSession(userId: String) {
        guard !userId.isEmpty else { return }
        defaults.set(userId, forKey: AgeGateStoreKeys.keychainRestoredSessionUserId)
        defaults.removeObject(forKey: AgeGateStoreKeys.keychainRestoredSessionHadNoServerRecord)
        revision += 1
    }

    /// SRS L71: the launch read found NO server record for the Keychain-restored account. The
    /// launch then creates one, and that record carries no child mark, so a later read of it
    /// must never count as "the server says this is not a child's": the account stays
    /// UNKNOWN and is dropped at the age answer ("unknown means treat as child and throw
    /// away"). Kept in UserDefaults so it survives a kill before the answer; a no-op when no
    /// session is marked.
    func markKeychainRestoredSessionHadNoServerRecord() {
        guard defaults.object(forKey: AgeGateStoreKeys.keychainRestoredSessionUserId) != nil else { return }
        defaults.set(true, forKey: AgeGateStoreKeys.keychainRestoredSessionHadNoServerRecord)
        revision += 1
    }

    var keychainRestoredSessionHadNoServerRecord: Bool {
        defaults.bool(forKey: AgeGateStoreKeys.keychainRestoredSessionHadNoServerRecord)
    }

    /// SRS L71 (owner 2026-12-14, "bring back the continue as guest"): the first-run flow is
    /// finished, so a guest kept through it is this install's own guest from here on. A later
    /// Create Account (Settings) links the e-mail to it, as for any guest: guest to signed-up,
    /// trips kept. Called by `AppCoordinator` where onboarding is marked complete.
    func clearKeychainRestoredSession() {
        guard defaults.object(forKey: AgeGateStoreKeys.keychainRestoredSessionUserId) != nil else { return }
        defaults.removeObject(forKey: AgeGateStoreKeys.keychainRestoredSessionUserId)
        defaults.removeObject(forKey: AgeGateStoreKeys.keychainRestoredSessionHadNoServerRecord)
        revision += 1
    }

    // MARK: - Device transfer adoption (FR-84 / F-41)

    /// The ONE sanctioned exit from `detachedIdentityUserIds`, and it exists because the
    /// ratchet's premise stops being true under FR-84.
    ///
    /// The ratchet was built for identities this device could never legitimately hold again:
    /// a server-deleted account, or a Keychain-restored session belonging to a previous
    /// player. A completed device transfer is the opposite claim, and it is made by the
    /// SERVER after the FR-62 guardianship ladder authorized it: this uid is live, consented,
    /// and this device is now its home. Without a release, a device that once hosted and
    /// detached a child — §3.1.1 items 5/7/8's whole failure family, which is exactly the
    /// population most likely to need a transfer — could never take that child back, and the
    /// support answer would be "your account is stranded on the phone you already have".
    ///
    /// Deliberately NOT exposed to any other caller: nothing else in the app can produce the
    /// server-verified fact this release rests on.
    func releaseDetachedIdentityAfterTransfer(userId: String) {
        guard !userId.isEmpty else { return }
        var ids = detachedIdentityUserIds
        guard ids.remove(userId) != nil else { return }
        defaults.set(Array(ids), forKey: AgeGateStoreKeys.detachedIdentityUserIds)
        revision += 1
    }

    /// Record the local child evidence for an account this device just adopted by transfer.
    ///
    /// The account is ALREADY a consented child server-side, so this device must end up
    /// carrying the same evidence a device that provisioned the child itself would carry —
    /// otherwise every client-side child hold reads a cold cache and lets an adult-shaped
    /// session run on a child's account (§3.1.1 item 5's class, arriving through a new door).
    /// Three writes, each answering a specific hazard:
    ///
    ///  1. `recordAnswer(.under13)` — the device now hosts a child, and the age answer is what
    ///     `isLocationRestrictedForCurrentFlow`, the guest-provisioning gate and the posture
    ///     signal all read. FR-84 says the transfer must not re-ASK the age question, and it
    ///     does not: the answer is derived from the server's own consented-child fact, which
    ///     is strictly better evidence than a self-report. The `recordAnswer` ratchet means
    ///     this can only tighten the device's posture, never loosen it.
    ///  2. release the detach ratchet — see above.
    ///  3. mark DECLARED, not pending — `declareChildRegistration` provisions a NEW child, and
    ///     this child was declared long ago. Landing the uid straight in `declaredChildUserIds`
    ///     is what makes `RestoredIdentityAgeAnswerPolicy.requiresLocalDetach` return false for
    ///     it on the very next launch. Skip that and the adopted identity looks precisely like
    ///     a restored stranger's session under an under-13 answer — the one detach reason that
    ///     also WIPES the profile (`IdentityDetachReason.restoredIdentityUnder13Answer`), so
    ///     the transfer would undo itself and take the child's username and avatar with it.
    ///
    /// Idempotent: re-running it is a no-op on every set.
    func adoptTransferredChildIdentity(userId: String, at date: Date = .now) {
        guard !userId.isEmpty else { return }
        // SRS L110: the place stored here was chosen by whoever answered the age screen on
        // this phone, not by the child whose account is adopted. That child's record keeps
        // the place their own answer gave it. SRS L125: the same for the teen month.
        defaults.removeObject(forKey: AgeGateStoreKeys.homeRegionId)
        defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonth)
        defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonthSource)
        let plan = DeviceTransferAdoptionPolicy.adoption(
            currentCategory: category,
            isIdentityDetached: isIdentityDetached(userId),
            isAlreadyDeclaredChild: isDeclaredChildUserId(userId)
        )
        if plan.recordsUnder13Answer {
            recordAnswer(.under13, at: date)
        }
        if plan.releasesDetachRatchet {
            releaseDetachedIdentityAfterTransfer(userId: userId)
        }
        if plan.marksDeclaredChild {
            markChildDeclarationSent(userId: userId)
        }
    }

    // MARK: - Consent-seeking window (FR-60(b)/(d), FR-26 re-admission)

    /// Uids that are PURSUING ADMISSION to a family at this instant — the open half of
    /// `UnconsentedChildCloudWritePolicy`'s window.
    ///
    /// In memory only, and deliberately so: the window is scoped to one share-code attempt by
    /// one user gesture. Persisting it would let a killed app leave it latched open forever,
    /// which is the cloud-footprint bug the hold exists to prevent.
    ///
    /// It lives HERE rather than on `FirebaseAuthService` because both write choke points need
    /// it — `saveUserDataToFirestore` (service layer) and `UserRepository.assertMayWriteUserDocument`
    /// (repository layer) — and the repository could only ever answer `false` for a private
    /// field on the service. One authority, consulted by both, is what makes the window mean
    /// the same thing at every hold.
    private var consentSeekingUserIds: Set<String> = []

    func isSeekingConsent(userId: String?) -> Bool {
        guard let userId, !userId.isEmpty else { return false }
        return consentSeekingUserIds.contains(userId)
    }

    /// Opens the window for `userId`. Idempotent; the matching `endConsentSeeking` closes it.
    func beginConsentSeeking(userId: String) {
        guard !userId.isEmpty else { return }
        guard consentSeekingUserIds.insert(userId).inserted else { return }
        revision += 1
    }

    func endConsentSeeking(userId: String) {
        guard consentSeekingUserIds.remove(userId) != nil else { return }
        revision += 1
    }

    /// Closes the window for every uid. Called when a consent-seeking attempt unwinds, so a
    /// mid-attempt identity swap (settle → fresh mint) cannot strand the retired uid's entry.
    func endAllConsentSeeking() {
        guard !consentSeekingUserIds.isEmpty else { return }
        consentSeekingUserIds.removeAll()
        revision += 1
    }

    /// Clears the epoch-scoped answer. Called on sign-out and account deletion so the
    /// next registration flow asks fresh — a stale answer can never carry over to a new
    /// or different account (incident-2).
    ///
    /// Uid-bound state deliberately survives: `declaredChildUserIds` (protective
    /// history, consumed by F-7's ratchet) AND `pendingDeclarationUserIds` — an
    /// undelivered declaration is a promise this device made about ONE specific
    /// account. Dropping it at sign-out would leave a declared child account with no
    /// child evidence on the device and none on the server, and its next profile write
    /// would sail through as an adult.
    ///
    /// FR-74 (F-30): ending an `under13` answer ARMS the device retry-deterrence marker
    /// (`ageGate.under13CooldownUntil`). That is the whole point of the requirement — an
    /// under-13 answer must not be launderable by signing out and immediately re-answering
    /// 13+, so some protective residue survives the epoch it was given in. The marker only
    /// ever extends (`AgeGateRetryCooldownPolicy.cooldownDeadline`); a later `teenAdult`
    /// clear can neither shorten nor erase it.
    func clearAnswer(now: Date = .now) {
        let endedCategory = category
        defaults.removeObject(forKey: AgeGateStoreKeys.category)
        defaults.removeObject(forKey: AgeGateStoreKeys.answeredAt)
        defaults.removeObject(forKey: AgeGateStoreKeys.pendingChildDeclaration)
        defaults.removeObject(forKey: AgeGateStoreKeys.homeRegionId)
        defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonth)
        defaults.removeObject(forKey: AgeGateStoreKeys.adultYearMonthSource)
        // SRS L125 v2: the server's month taken for the ending account goes with it.
        clearTakenAdultYearMonth()
        if let deadline = AgeGateRetryCooldownPolicy.cooldownDeadline(
            clearedCategory: endedCategory,
            existingDeadline: under13CooldownUntil,
            now: now
        ) {
            defaults.set(deadline.timeIntervalSince1970, forKey: AgeGateStoreKeys.under13CooldownUntil)
        }
        revision += 1
    }

    /// FR-74(d′): applies `AgeGateOnboardingRestartPolicy` at the onboarding entry point —
    /// an UNBOUND `teenAdult` answer does not survive a return to onboarding start, while an
    /// `under13` answer does.
    ///
    /// Deliberately routed through `clearAnswer(now:)` rather than removing the keys
    /// directly, and both reasons are load-bearing:
    ///
    ///  * `clearAnswer` is the ONE place an epoch answer ends, so the uid-bound state it
    ///    preserves — `pendingDeclarationUserIds` and `declaredChildUserIds` — is preserved
    ///    here by construction rather than by a duplicated guard that could drift.
    ///  * its FR-74 cooldown arm keys on the ENDED category, and the only category that can
    ///    reach it from here is `teenAdult`, which arms nothing
    ///    (`AgeGateRetryCooldownPolicy.cooldownDeadline` returns the existing deadline
    ///    untouched for any non-`under13` clear). That is exactly what (d′) needs: a
    ///    re-asked adult is not silently dropped into a deterrence window they never
    ///    earned, and a live window belonging to a real child is neither shortened nor
    ///    extended by this path.
    ///
    /// - Returns: true when the answer was cleared, i.e. the flow must ask again.
    @discardableResult
    func clearUnboundAnswerAtOnboardingStartIfNeeded(
        hasCompletedOnboarding: Bool,
        hasProvisionedIdentity: Bool,
        now: Date = .now
    ) -> Bool {
        guard AgeGateOnboardingRestartPolicy.clearsUnboundAnswerAtOnboardingStart(
            category: category,
            hasCompletedOnboarding: hasCompletedOnboarding,
            hasProvisionedIdentity: hasProvisionedIdentity,
            hasBoundDeclarationUserIds: hasOutstandingChildDeclaration || hasDeclaredChildHistory
        ) else { return false }
        clearAnswer(now: now)
        return true
    }

    /// FR-74: the deterrence marker lifts under the existing FR-39 correction valve
    /// conditions as well — a manager-authorized correction that retires the device's
    /// whole child lineage has more authority than a retry-deterrence timer, and leaving
    /// the marker armed would keep restricting a device the correction just cleared.
    ///
    /// Called ONLY from the correction path (`ChildDeviceCorrectionPolicy.liftsDeviceMarkers`
    /// ⇒ `liftDeviceChildMarkers`). Nothing else may clear it: a self-service clear would
    /// hand the child exactly the escape the marker exists to close.
    func clearUnder13RetryCooldownAfterCorrection() {
        guard under13CooldownUntil != nil else { return }
        defaults.removeObject(forKey: AgeGateStoreKeys.under13CooldownUntil)
        revision += 1
    }
}

// MARK: - Guest provisioning policy (FR-27 / FR-60 acceptance seam)

/// Pure rules for anonymous-identity creation. The age answer is scoped to an
/// IDENTITY EPOCH: sign-out and account deletion clear it, so a stored answer never
/// carries across identities — and no NEW anonymous uid is ever provisioned without
/// an answer for the current epoch. First launch and post-sign-out guest rebirth are
/// the same case; signed-in / keychain-restored sessions (uid exists) never gate.
///
/// FR-60 (F-18) narrows this further: an **under-13 answer no longer provisions at all**.
/// A child who never seeks family consent gets no Firebase account and no `users/{uid}` —
/// they play entirely locally, on a uid-less `AppUser`. The single provisioning moment for
/// that population is share-code entry, which IS the act of seeking consent, and it must
/// say so explicitly at the call site (`isConsentSeekingRedemption`). Nothing else may.
enum GuestProvisioningPolicy {
    /// Gate on `FirebaseAuthService.signInAnonymously` — the single place fresh
    /// anonymous uids are created.
    ///
    /// - Parameters:
    ///   - category: this identity epoch's answer; `nil` = unanswered (FR-27: never provision).
    ///   - isConsentSeekingRedemption: true ONLY on the share-code redemption sequence
    ///     (FR-60(b)). This is the whole exception — it is a parameter rather than a stored
    ///     flag so that "may a child be provisioned right now?" is answered by the caller's
    ///     identity, not by device state an unrelated code path could have left behind.
    ///   - hasDeclaredChildHistory: `AgeGateStore.hasDeclaredChildHistory` — this device has
    ///     confirmed at least one child registration. Device pass 2026-08-17 (bug 2): the
    ///     epoch ANSWER is not sufficient on its own, because it is clearable. `clearAnswer()`
    ///     (sign-out, hard reset, post-deletion) ends the epoch, `requiresAgeGateForGuestProvisioning`
    ///     then becomes true again, and the next answer — a `teenAdult` tap, or `AppCoordinator`'s
    ///     `--skipOnboarding` auto-answer — passed this gate with no reference whatsoever to the
    ///     child lineage the device is still carrying. That is how a settled, uid-less child
    ///     acquired a BRAND-NEW anonymous uid (and, with it, a fresh `users/{uid}` that every
    ///     wave-3b hold was blind to, because those holds key on the RETIRED uid).
    ///
    ///     The ratchet is the protective direction FR-74(d′)/OD-9(iv) already mandate — "device
    ///     child history overrides in all cases". It is not permanent: a manager CORRECTION
    ///     retires the lineage through `clearDeclaredChildUserId`, and signing in to a real
    ///     account never comes through here at all (FR-60(e)/OD-9(i): sign-in or reinstall are
    ///     the sanctioned exits).
    static func mayCreateAnonymousIdentity(
        category: AgeGateCategory?,
        isConsentSeekingRedemption: Bool = false,
        hasDeclaredChildHistory: Bool = false
    ) -> Bool {
        // Consent-seeking redemption is the one sanctioned mint for a child device, and it
        // is checked first so the ratchet can never close the consent exit it protects.
        if isConsentSeekingRedemption {
            return category != nil
        }
        guard !hasDeclaredChildHistory else { return false }
        guard let category else { return false }
        return category != .under13
    }

    /// Whether the current session must pass the age screen before guest provisioning.
    static func requiresAgeGate(hasFirebaseUid: Bool, isResolved: Bool) -> Bool {
        !hasFirebaseUid && !isResolved
    }
}

// MARK: - FR-74 (F-30): age-gate retry deterrence

/// **An under-13 answer cannot be laundered through sign-out.**
///
/// §16's "answer-shopping" row closed re-answering on the SAME identity (`recordAnswer`
/// refuses to overwrite `under13` with `teenAdult`), and FR-39's device ratchet closed the
/// anonymous rebirth. What both left open — R-11, amended into this FR — is sign-out
/// followed by a fresh *registration*: a registered sign-in is exempt from the ratchet by
/// design, so a truthful under-13 answer left no residue against an immediate retry.
///
/// The residue is one device-local deadline. Ending an `under13` answer arms it
/// (`AgeGateStore.clearAnswer`); while it is armed:
///
///  * **(a) re-answering under-13 → the normal child flow, always allowed.** Nothing here
///    can ever refuse a child; the protective answer is never the one being deterred.
///  * **(b) answering 13+ → the account still provisions, but the SESSION is held** at the
///    `.ratchetedAnonymous` equivalent (no ads, no analytics, no location, no purchases,
///    no RevenueCat) until the deadline passes, then normal on the next resolution.
///
/// Fail-closed for the child-retry case, and it only ever DELAYS a genuine adult on a
/// shared device — they play immediately, restricted, and are unrestricted after OD-5's
/// window. Device-local, never synced.
enum AgeGateRetryCooldownPolicy {
    /// OD-5 (owner, defaults acceptable): 24 hours.
    nonisolated static let defaultDuration: TimeInterval = 24 * 60 * 60

    /// The marker to persist when an epoch answer ends.
    ///
    /// Two rules, both load-bearing:
    ///  * only an `under13` answer arms anything — ending a `teenAdult` answer has no
    ///    protective residue to leave;
    ///  * the deadline only ever EXTENDS. A later `teenAdult` clear (sign-out from the very
    ///    session the hold is restricting) must not be able to shorten or erase a live
    ///    window, or the hold would be escapable by signing out twice.
    nonisolated static func cooldownDeadline(
        clearedCategory: AgeGateCategory?,
        existingDeadline: Date?,
        now: Date,
        duration: TimeInterval = defaultDuration
    ) -> Date? {
        guard clearedCategory == .under13 else { return existingDeadline }
        let armed = now.addingTimeInterval(duration)
        guard let existingDeadline else { return armed }
        return max(existingDeadline, armed)
    }

    /// Strictly time-bounded: an elapsed deadline is inactive without anything having to
    /// run to retire it, so a device that was offline (or never relaunched) through the
    /// window is not held a moment longer than the window.
    nonisolated static func isCooldownActive(until: Date?, now: Date) -> Bool {
        guard let until else { return false }
        return until > now
    }

    /// FR-74(b), stated exactly: the hold attaches to a 13+ ANSWER given inside the
    /// window, not to the device and not to an identity.
    ///
    /// An `under13` answer is NOT held here — it is `.childDirected` by its own evidence,
    /// which is strictly stronger; and an UNANSWERED epoch is not held here either, because
    /// it has nothing to be trusted about yet and FR-19/FR-39 already keep it `.unresolved`
    /// or `.ratchetedAnonymous`. Sign-IN is untouched (D-17: sign-in never asks), so a
    /// session that gave no answer is not restricted by this rule.
    nonisolated static func holdsSessionPosture(
        category: AgeGateCategory?,
        isCooldownActive: Bool
    ) -> Bool {
        isCooldownActive && category == .teenAdult
    }
}

// MARK: - FR-74(a′) / OD-9: account provenance as age evidence

/// OD-9 (owner, 2026-08-14): *"Guest accounts ARE in the cloud, only children accounts are
/// local… No one should ever be in an unresolved state other than kids' accounts."*
///
/// Under FR-60 the act of PROVISIONING is itself the age evidence: an under-13 epoch cannot
/// mint a cloud account except through the declare-first redemption path, which sets
/// `isChildAccount = true` BEFORE the first profile write (and holds that write when the
/// declaration fails, so no flagless child document can exist). Therefore a **flagless
/// `users/{uid}` document structurally means "born from a 13+ answer."**
///
/// So a fresh, ingest-gated server read of an EXISTING self document satisfies the epoch
/// half of the age test in place of the device answer — which is what un-bricks the
/// keychain-restored guest whose UserDefaults a reinstall wiped (ads, purchases, location).
///
/// STRICT SCOPE, per OD-8's resolution note: read-provenance answers the epoch/location
/// trust question ONLY. The FR-39 device-marker CORRECTION path still demands a literal
/// server-written `false` (`ChildDeviceCorrectionPolicy`), because there an absent key
/// genuinely is absence of evidence and trusting it would erase a real child's protections
/// irreversibly. Do not widen this into that path.
///
/// Accepted residuals (OD-9(v)): an offline reinstalled guest holds until first
/// connectivity, and a tampered client minting a flagless document is equivalent to lying
/// at the neutral screen.
enum AgeGateAccountProvenancePolicy {
    /// - Parameter freshChildAccountResolution: `UserRepository.isChildAccount(for:)` for
    ///   the CURRENT auth uid. Its tri-state is exactly the signal this needs: an entry
    ///   exists only when THIS session read `users/{uid}` from the server, ungated by cache
    ///   or pending writes (`ChildFlagIngestPolicy`), AND the document existed — every
    ///   ingest site skips an absent document. `nil` therefore means "no such evidence",
    ///   never "adult".
    /// - Parameter isRetryCooldownActive: FR-74 wins over OD-9 where they meet. A device
    ///   inside the deterrence window has child history by definition, and OD-9(iv) is
    ///   explicit that device child history overrides in all cases — so provenance may not
    ///   resolve an epoch there.
    nonisolated static func resolvesEpoch(
        freshChildAccountResolution: Bool?,
        isRetryCooldownActive: Bool = false
    ) -> Bool {
        guard !isRetryCooldownActive else { return false }
        return freshChildAccountResolution != nil
    }
}

// MARK: - FR-74(b′) / OD-9(ii): the immediate rebirth ask

/// *"A session must never reach gameplay UI age-unasked."*
///
/// D-17's incident was not that the age question was asked — it was that it was asked
/// 10–20 seconds late, after gameplay UI had already rendered. OD-9(ii) settles it: a
/// post-sign-out rebirth (a NEW guest with genuinely no information) is asked **at session
/// start, before the first interactive frame**, and that boundary is the sanctioned one.
///
/// D-17's no-mid-session-prompt rule is untouched and is why the caller must evaluate this
/// ONCE per process, at the splash→root transition. A hard sign-out that happens mid-session
/// must NOT raise this screen under the player's hands; that rebirth stays a restricted
/// local guest (option B) until the next launch, which is where this fires.
enum AgeGateSessionStartPolicy {
    /// - Parameters:
    ///   - hasCompletedOnboarding: before onboarding completes, the in-flow asks own the
    ///     question (quick-start before any of its buttons acts, legacy onboarding's `.ageVerification`,
    ///     sign-up's in-form ask). This gate exists only for sessions that would otherwise
    ///     go straight to gameplay.
    ///   - hasProvisionedIdentity / hasLiveAuthSession: OD-9's own discriminator between its
    ///     two halves. A session that HOLDS an identity is (i) — the keychain-restored guest
    ///     — and resolves through `AgeGateAccountProvenancePolicy` on its first server read,
    ///     or holds until connectivity (OD-9(v)); asking it would contradict that and would
    ///     also drop an under-13 answer onto a restored identity (`RestoredIdentityAgeAnswerPolicy`,
    ///     SRS §3.1.1 items 6/8). Only a session with NO uid and NO Auth session is (ii)'s
    ///     "genuinely no information" rebirth.
    ///   - isRegisteredIdentity: defence in depth. FR-27/D-17 forbid the age answer touching
    ///     a registered account at all; a soft sign-out leaves credentials on the row.
    ///     Note 2026-12-17 (SRS L101): an under-13 answer now ends a signed-up sign-in on this
    ///     phone (`leavesCredentialedSession`); a reading of FR-27, not legal advice.
    ///   - hasDeviceChildHistory: OD-9(iv) — device child history overrides in all cases.
    ///     Those devices route through FR-74's cooldown, **never a clean re-ask**.
    nonisolated static func requiresImmediateAsk(
        hasCompletedOnboarding: Bool,
        isAgeAnswered: Bool,
        hasProvisionedIdentity: Bool,
        hasLiveAuthSession: Bool,
        isRegisteredIdentity: Bool,
        hasDeviceChildHistory: Bool
    ) -> Bool {
        guard hasCompletedOnboarding else { return false }
        guard !isAgeAnswered else { return false }
        guard !hasProvisionedIdentity, !hasLiveAuthSession else { return false }
        guard !isRegisteredIdentity else { return false }
        return !hasDeviceChildHistory
    }
}

// MARK: - FR-74(d′): an UNBOUND answer does not survive a return to onboarding start

/// **An abandoned onboarding's age answer is not a lasting answer — unless it is the
/// protective one.**
///
/// Owner-found in device testing 2026-08-15. FR-27 binds an age answer to the identity that
/// gave it, and `clearAnswer()` ends the answer when that identity's epoch ends (sign-out,
/// account deletion). An **abandoned onboarding never provisions an identity at all**, so
/// no epoch ever ends, `clearAnswer()` never fires, the answer floats indefinitely, and
/// `OnboardingCoordinator.stepAfterDisclaimer(isAgeGateResolved:)` skips `.ageVerification`
/// on the next run. The hazard is D-17 incident 2's class exactly: an adult answers,
/// abandons before account creation, hands the device to a child, who resumes onboarding
/// and is silently treated as an adult.
///
/// **The asymmetry is load-bearing.** A `teenAdult` answer is cleared and re-asked; an
/// `under13` answer PERSISTS. Clearing the protective answer would hand a child an
/// answer-shopping escape — restart, answer 1990, be an adult — which is precisely what
/// FR-74's cooldown exists to prevent. It mirrors `recordAnswer`'s standing refusal to
/// overwrite `under13` with `teenAdult`, and FR-19's asymmetric cache trust.
///
/// **Nothing uid-bound is ever cleared here.** `pendingDeclarationUserIds` and
/// `declaredChildUserIds` are promises this device made about SPECIFIC accounts (v2.1
/// FR-27/G29) and outrank any restart; they are only ever READ, as evidence that the answer
/// is bound and therefore out of scope.
enum AgeGateOnboardingRestartPolicy {
    /// - Parameters:
    ///   - category: this device's stored answer. `under13` and "unanswered" are both
    ///     no-ops — the first because it is the protective answer FR-74 refuses to help a
    ///     child shop away (this is also why FR-60's local-first under-13 player, who has
    ///     no account by design and never will, is never in scope), the second because
    ///     there is nothing to clear.
    ///   - hasCompletedOnboarding: `AppCoordinator.hasSeenOnboarding`. The trigger is the
    ///     onboarding ENTRY POINT rendering for a user who has not finished onboarding. A
    ///     user who completed onboarding and is merely replaying a screen is NOT in scope —
    ///     they have an answer bound to a real session, and re-asking them would be the
    ///     mid-session prompt D-17 forbids.
    ///   - hasProvisionedIdentity: `AppUser.firebaseUID != nil`. An identity exists, so the
    ///     answer is bound to an epoch that `clearAnswer()` ends on its own terms; this rule
    ///     has nothing to add and must not pre-empt it.
    ///   - hasBoundDeclarationUserIds: the answer named at least one uid
    ///     (`pendingDeclarationUserIds` ∪ `declaredChildUserIds`). Out of scope for the same
    ///     reason, and protective in the same direction as OD-9(iv) — a device carrying
    ///     child history routes through FR-74's cooldown, never a clean re-ask.
    nonisolated static func clearsUnboundAnswerAtOnboardingStart(
        category: AgeGateCategory?,
        hasCompletedOnboarding: Bool,
        hasProvisionedIdentity: Bool,
        hasBoundDeclarationUserIds: Bool
    ) -> Bool {
        guard category == .teenAdult else { return false }
        guard !hasCompletedOnboarding else { return false }
        guard !hasProvisionedIdentity, !hasBoundDeclarationUserIds else { return false }
        return true
    }
}

// MARK: - Under-13 answer on a RESTORED identity (FR-60(a) completion, FR-74(d′) spirit)

/// FR-60(a) stops an under-13 answer from CREATING an anonymous identity. It says nothing
/// about an identity that already exists — and the iOS Keychain survives app deletion, so a
/// reinstall hands the next session a restored anonymous uid before the age screen is ever
/// shown.
///
/// The result is a chimera, because the two halves of the system key off different things:
///
///  * the flow-scoped half (location restriction, `hasPendingChildDeclaration`) reads the
///    ANSWER, so it correctly treats the session as a child;
///  * the identity-bound half (`ChildRestrictedModeService.childSessionState`, the FR-28
///    banner, `UserDocumentWritePolicy`) reads whether the uid is BOUND to that answer — and
///    a restored uid never passed through `bindPendingDeclaration`, so it reads `.notChild`.
///
/// So the child loses the FR-28 banner (their only route to share-code entry), sees adult
/// "Sign up to access" gates, and — worst — every `users/{uid}` writer is unheld, which
/// creates a FLAGLESS document for a child: a zero-server-footprint population acquiring
/// exactly the footprint FR-60 exists to prevent.
///
/// The restored identity is dropped LOCALLY ONLY (it may hold another person's data; deleting
/// it server-side is never this device's call), and the session continues as the clean,
/// unprovisioned local-first player FR-60 specifies.
///
/// SRS L71 (item 15, owner rules 2026-12-14): "unknown means treat as child and throw away",
/// and "Lets bring back the continue as guest". A credential-less session the KEYCHAIN handed
/// back after a reinstall (`isKeychainRestoredSession`) is dropped at an under-13 answer (as
/// any unbound session is) and at a 13+ answer UNLESS this session's own server read says
/// the account is NOT a child's (`UserRepository.isChildAccount(for:)` == false). A server
/// child mark or no server answer (offline, not read yet) drops it; the device cache alone
/// never counts as "not a child". A kept guest goes on through Continue as Guest as before;
/// Create Account during that first run still starts a NEW user
/// (`dropsBeforeCreatingAccount`). For a session of THIS install, FR-74(d′)'s asymmetry
/// still holds: only the protective answer displaces an identity the answer does not own.
enum RestoredIdentityAgeAnswerPolicy {
    /// - Parameters:
    ///   - category: the answer just recorded for this epoch. nil never drops.
    ///   - isAnonymousSession: an uncredentialed session (anonymous or custom-token). A
    ///     registered session is out of scope — it has credentials, its owner can sign back
    ///     in, and FR-27 forbids the age answer touching it at all.
    ///     Note 2026-12-17 (SRS L101, owner): read against its text, FR-27 forbids DECLARING
    ///     such an account a child and HOLDING its writes. Ending its sign-in on this phone
    ///     does neither, so an under-13 answer now leaves a signed-up sign-in
    ///     (`leavesCredentialedSession`); this rule still never drops one. This is a reading
    ///     of the requirement, not legal advice; it is for the counsel review. Also for the
    ///     counsel review: the under-13 answer is kept across this sign-out. Keeping the
    ///     answer across a sign-out is older than this change ("Start Playing" does it since
    ///     the item 11 follow-up: owner 2026-09-14, committed 2026-09-16); so is asking the
    ///     age over a signed-in account in the older onboarding. The sign-out at the answer
    ///     itself is new (2026-12-17).
    ///   - isBoundToCurrentAnswer: the uid passed through `bindPendingDeclaration` for THIS
    ///     epoch (pending or already declared). A uid this flow provisioned is the normal
    ///     case and must never be detached.
    ///   - isKeychainRestoredSession: the uid is the one the Keychain handed back on a launch
    ///     where this install had no copy of it (`AgeGateStore.isKeychainRestoredSession`).
    ///   - serverResolvedIsChild: THIS session's server read of the uid's child flag
    ///     (`UserRepository.isChildAccount(for:)`): nil until a server snapshot was ingested.
    ///     Only read for a 13+ answer over a Keychain-restored session: `false` keeps it,
    ///     `true` and nil drop it. Never the device cache.
    static func requiresLocalDetach(
        category: AgeGateCategory?,
        isAnonymousSession: Bool,
        isBoundToCurrentAnswer: Bool,
        isKeychainRestoredSession: Bool,
        serverResolvedIsChild: Bool?
    ) -> Bool {
        guard let category else { return false }
        guard isAnonymousSession else { return false }
        guard !isBoundToCurrentAnswer else { return false }
        if category == .under13 { return true }
        guard isKeychainRestoredSession else { return false }
        return serverResolvedIsChild != false
    }

    /// SRS L101 (owner 2026-12-17: "under 13 answer = clear adult and child (no second checks
    /// needed)"): an under-13 answer over a SIGNED-UP (credentialed) sign-in leaves that
    /// sign-in on this phone now: ANY signed-up sign-in live at that answer, whether the
    /// Keychain handed it back or it was made earlier in this onboarding (2026-12-17). Before
    /// this, such a sign-in stayed live under the child screen until "Start Playing", so
    /// "Join a Family" acted as the adult. Leaving is a sign-out on this phone only: the only
    /// write to the account is the push-token release every sign-out makes, its id is never
    /// marked as dropped (its owner can sign in again), and no account is made for the child.
    /// A credential-less session is not this rule's: `requiresLocalDetach` handles it.
    static func leavesCredentialedSession(
        category: AgeGateCategory?,
        isCredentialedSession: Bool
    ) -> Bool {
        category == .under13 && isCredentialedSession
    }

    /// SRS L101 (2026-12-17): the same rule once at app start, while onboarding is not
    /// finished. The answer is stored before the sign-out, so a kill in between (or a phone
    /// already in that state when this build lands) would bring the child screen back over the
    /// signed-in adult. A finished onboarding is never touched here.
    static func leavesCredentialedSessionAtStart(
        category: AgeGateCategory?,
        isCredentialedSession: Bool,
        hasCompletedOnboarding: Bool
    ) -> Bool {
        guard !hasCompletedOnboarding else { return false }
        return leavesCredentialedSession(category: category, isCredentialedSession: isCredentialedSession)
    }

    /// SRS L71 (owner 2026-12-14): "Create Account doesn't care about the guest account at
    /// onboarding/fresh install". When `createAccount` runs while the live session is still
    /// the marked Keychain-restored one (the first-run flow has not finished, so the marker
    /// is still set), that session is dropped first and the account is created as a NEW
    /// user. A bound uid (this answer provisioned or adopted it) and a registered session are
    /// never dropped.
    static func dropsBeforeCreatingAccount(
        isUncredentialedSession: Bool,
        isBoundToCurrentAnswer: Bool,
        isKeychainRestoredSession: Bool
    ) -> Bool {
        isUncredentialedSession && !isBoundToCurrentAnswer && isKeychainRestoredSession
    }

    /// SRS L71: the server's answer the age-answer rule may rely on. "Not a child's" means the
    /// server record EXISTED when this install first saw the account and carries no child mark
    /// (a guest's record never carries one). An account with no server record at that launch
    /// is unknown, whatever a later read says: the launch itself creates a record without a
    /// mark.
    static func serverAnswerForRestoredSession(
        thisSessionsRead: Bool?,
        hadNoServerRecordAtLaunch: Bool
    ) -> Bool? {
        hadNoServerRecordAtLaunch ? nil : thisSessionsRead
    }

    /// SRS L71: the reason recorded for a drop this policy asked for. An under-13 answer keeps
    /// its own reason; a 13+ answer that drops a Keychain-restored session (the server says
    /// child, or there is no server answer) starts a new user. SRS L95 (owner 2026-12-15):
    /// both reasons start a new user now.
    static func detachReason(for category: AgeGateCategory?) -> IdentityDetachReason {
        category == .under13 ? .restoredIdentityUnder13Answer : .restoredIdentityAdultAnswer
    }

    /// SRS L71: whether the launch bootstrap records the live session as Keychain-restored.
    /// True only for a credential-less session this install keeps no local copy of.
    static func marksKeychainRestoredSession(
        isUncredentialedSession: Bool,
        hasLocalCopy: Bool
    ) -> Bool {
        isUncredentialedSession && !hasLocalCopy
    }
}

// MARK: - Device transfer adoption (FR-84 / F-41)

/// What a device must write locally when it adopts a consented child's EXISTING account via a
/// parent-issued transfer code.
///
/// Placed here, beside `RestoredIdentityAgeAnswerPolicy`, because the two policies describe
/// the same device state from opposite sides and a reader who finds one needs the other.
/// `RestoredIdentityAgeAnswerPolicy` detaches an anonymous session that an under-13 answer does
/// not own — a session it assumes is a stranger's, restored from the Keychain across a
/// reinstall. A transferred identity presents that EXACT shape: anonymous-equivalent session,
/// under-13 answer, uid this epoch never provisioned. The difference is provenance, and
/// provenance is invisible to the detach policy, so the adoption has to establish ownership in
/// the store BEFORE the next launch runs the check. It does that by landing the uid in
/// `declaredChildUserIds`, which `requiresLocalDetach` reads through `isBoundToCurrentAnswer`.
///
/// Get this wrong and the failure is quiet and expensive: the very next launch detaches the
/// account the parent just transferred, with the one `IdentityDetachReason` that also discards
/// the inherited profile — so the child loses the username and avatar as well as the session,
/// and the parent's transfer code is already spent.
enum DeviceTransferAdoptionPolicy {

    /// The three local writes an adoption may need. Each is independently skippable so the
    /// operation is idempotent — a retried transfer must not restamp an answer date or churn
    /// the sets.
    struct Adoption: Equatable {
        /// The device's age answer is not already `under13`, so the transfer must record it.
        /// Never a downgrade: `recordAnswer`'s own ratchet refuses `under13 → teenAdult`, and
        /// this policy only ever asks for `under13`.
        var recordsUnder13Answer: Bool
        /// This device previously detached the uid it is now adopting — the §3.1.1 items 5/7/8
        /// population, and the likeliest transfer recipient of all.
        var releasesDetachRatchet: Bool
        /// The uid is not yet in this device's declared-child history.
        var marksDeclaredChild: Bool

        /// True when the adoption is already fully recorded — a retry, or a redundant call.
        var isNoOp: Bool {
            !recordsUnder13Answer && !releasesDetachRatchet && !marksDeclaredChild
        }
    }

    static func adoption(
        currentCategory: AgeGateCategory?,
        isIdentityDetached: Bool,
        isAlreadyDeclaredChild: Bool
    ) -> Adoption {
        Adoption(
            recordsUnder13Answer: currentCategory != .under13,
            releasesDetachRatchet: isIdentityDetached,
            marksDeclaredChild: !isAlreadyDeclaredChild
        )
    }

    /// A transfer whose target is the session already running is nothing to do, and running the
    /// adoption anyway would sign the device out of the account it is already holding.
    static func mayAdopt(transferredUserId: String, currentUserId: String?) -> Bool {
        !transferredUserId.isEmpty && transferredUserId != currentUserId
    }

    /// Whether the play this device recorded BEFORE the transfer follows the child onto the
    /// adopted account. It does when the session that held it was the child's own local-first
    /// or provisional identity. A registered adult setting up a hand-me-down phone from their
    /// own account (owner ruling 2, 2026-09-09) keeps their trips: re-attributing them to the
    /// child would be a false record on both sides.
    static func rebindsLocalPlay(
        preRedeemSessionIsRegistered: Bool,
        previousPlayIdentity: String,
        adoptedUserId: String
    ) -> Bool {
        !preRedeemSessionIsRegistered
            && !previousPlayIdentity.isEmpty
            && previousPlayIdentity != adoptedUserId
    }
}

// MARK: - Server-deleted identity detection (FR-60(c) zombie guard)

/// FR-60(c) deletes a declined or expired provisional child: the Auth user AND `users/{uid}`
/// both go. The cleanup deliberately preserves the DEVICE's age answer and ratchet so the
/// child re-enters a code later and "re-provisions cleanly" — but the device also keeps the
/// UID, and both `ChildConsentRedemptionPolicy.requiresProvisioning` and
/// `signInAnonymously` short-circuit on `firebaseUID != nil`. So the re-provision never
/// happens: the next redemption calls with the dead uid, the server's declared-child read
/// hits a missing document, and the caller is refused as unregistered.
///
/// Meanwhile the dead uid is still addressable by every `users/{uid}` merge writer, which
/// resurrects the document — flagless, because rules forbid `isChildAccount` on create.
///
/// Both halves are the same defect: a deleted identity that the device never let go of.
enum DetachedIdentityDetectionPolicy {
    /// What a self-read of `users/{uid}` established about the identity.
    enum SelfDocumentStatus {
        /// Read succeeded and the document exists.
        case present
        /// Read succeeded and the document is CONFIRMED absent.
        case confirmedAbsent
        /// The read failed (offline, transport, App Check). Never actionable — a network
        /// blip must not cost a live account its session.
        case unknown
        /// §3.1.1 item 7 (2026-08-28): the AUTH SERVER itself answered that this user no
        /// longer exists (a forced token refresh failed with a definitive death code).
        /// Stronger than `confirmedAbsent` — a missing doc needs the delivered-declaration
        /// corroboration to prove deletion, but the Auth server's own verdict needs none.
        /// This is what ends the limbo a lapsed JWT otherwise leaves: every doc read fails
        /// as `.unknown` forever while the local store keeps rendering a dead identity.
        case deadIdentity
    }

    /// True when a session must be dropped because the account behind it is gone.
    ///
    /// Scoped to ANONYMOUS sessions whose declaration this device already DELIVERED. That
    /// scope is what makes "absent" provable rather than merely unobserved: a delivered
    /// declaration is a server write, so the document existed; its absence now can only mean
    /// deletion. A brand-new uid mid-provisioning has no delivered declaration yet, so the
    /// rule cannot misfire on it and sign out an account seconds after minting it.
    static func requiresDetach(
        isAnonymousSession: Bool,
        documentStatus: SelfDocumentStatus,
        wasDeclaredByThisDevice: Bool
    ) -> Bool {
        guard isAnonymousSession else { return false }
        // The Auth server's own death verdict is definitive without corroboration — the
        // declared-gate below exists to make doc-ABSENCE provable, and this is stronger.
        if documentStatus == .deadIdentity { return true }
        guard wasDeclaredByThisDevice else { return false }
        return documentStatus == .confirmedAbsent
    }

    /// §3.1.1 item 7 (2026-08-28, wedged-simulator forensics): the teardown is a STATE
    /// the device converges to, not a one-shot event. The original detach can run before
    /// `modelContext` exists (observed: F-18 at launch with every row mutation a silent
    /// `try?` no-op), and the one-way ratchet then blocks a natural retry — so a row can
    /// carry a retired firebaseUID, an activeFamilyId, and local family rows FOREVER
    /// unless something re-checks. True whenever the uid is ratcheted and any residue
    /// remains; the caller re-runs the full teardown, which is idempotent.
    static func requiresResidueTeardown(
        isDetachedUid: Bool,
        rowFirebaseUidPresent: Bool,
        rowActiveFamilyIdPresent: Bool,
        hasLocalFamilyRows: Bool
    ) -> Bool {
        guard isDetachedUid else { return false }
        return rowFirebaseUidPresent || rowActiveFamilyIdPresent || hasLocalFamilyRows
    }

    /// §3.1.1 item 7 (2026-08-28): a DETACHED uid still resolves LOCAL rows — that is
    /// exactly why the teardown leaves it on `AppUser.id` — but it must NEVER key a
    /// cloud channel again: its listeners can only bounce off rules, and its writes can
    /// only resurrect state the server deleted. This is the single tiebreak between the
    /// two uses of `firebaseUID ?? id`, so a launch that re-derives the retired uid
    /// binds nothing.
    static func cloudChannelUserId(
        _ resolvedUserId: String?,
        isDetached: (String) -> Bool
    ) -> String? {
        guard let resolvedUserId, !resolvedUserId.isEmpty else { return nil }
        return isDetached(resolvedUserId) ? nil : resolvedUserId
    }

    /// Whether this session is even worth a server round-trip — the pre-network half of
    /// the decision, so "when do we look?" is testable separately from "what did we see?".
    ///
    /// Device pass 2026-08-16 (bug 1). Wave 1 only ever LOOKED at three moments: the
    /// auth-state bootstrap, a share-code redemption, and Firebase's own force-sign-out.
    /// A captain's remove-and-delete happens while the child's app is in the foreground and
    /// produces none of them — the cached ID token stays valid for the rest of its hour, so
    /// the client keeps reading and writing as an account that no longer exists. Worse, the
    /// window is self-sealing: the first self-doc write in it RECREATES `users/{uid}`, and
    /// the next launch's bootstrap then reads `.present` and never detaches. The detection
    /// therefore has to run on its own schedule (foreground, session restore) rather than
    /// only on identity edges.
    ///
    /// - Parameters:
    ///   - hasFirebaseUid: a uid-less local-first child has nothing to verify.
    ///   - isAlreadyDetached: the ratchet is one-way; a retired uid never needs re-checking.
    static func requiresVerification(
        hasFirebaseUid: Bool,
        isAnonymousSession: Bool,
        wasDeclaredByThisDevice: Bool,
        isAlreadyDetached: Bool,
        isOnline: Bool
    ) -> Bool {
        guard hasFirebaseUid, isAnonymousSession, wasDeclaredByThisDevice else { return false }
        guard !isAlreadyDetached, isOnline else { return false }
        return true
    }

    /// Device pass 2026-08-17 (bug 1): the state NEITHER wave-1 nor wave-3b could see — a
    /// local player still naming a uid while Firebase Auth holds no session at all.
    ///
    /// Both existing detectors are blind to it by construction.
    /// `verifyAnonymousChildIdentityIfNeeded` opens with `guard let firebaseUser = auth.currentUser`,
    /// and `releaseVanishedAnonymousIdentityIfNeeded` needs `lastObservedAnonymousUid`, which is
    /// only ever set by a listener callback that fired WITH a user *in this process*. Kill the
    /// app after a force-sign-out (or lose the race where the listener reaches the teardown
    /// before the bootstrap has published `currentUser`) and neither arms: the uid is never
    /// added to the detached set, so every wave-3b write hold stays inert, and
    /// `ChildConsentRedemptionPolicy.requiresProvisioning` reads `hasFirebaseUid: true` and
    /// skips the mint — which is how the consent exit answered "You are not signed in. Sign in
    /// and try again." to a child who has no account to sign in to.
    ///
    /// No network is involved and none is possible: without a session the `.server` self-read
    /// that `requiresDetach` depends on is refused by rules, so it can only ever return
    /// `.unknown`. The local facts are sufficient and unambiguous — an anonymous identity has
    /// no credentials, so a session that is gone is gone forever.
    ///
    /// - Parameters:
    ///   - isRegisteredIdentity: a registered account CAN sign back in; its uid stays.
    ///   - wasDeclaredByThisDevice: same scoping as `requiresDetach`. Restricts the rule to the
    ///     child lineage this device knows about, so an adult guest's session is never settled
    ///     out from under them by this path.
    static func requiresLocalOnlyDetach(
        hasLocalFirebaseUid: Bool,
        hasLiveAuthSession: Bool,
        isRegisteredIdentity: Bool,
        wasDeclaredByThisDevice: Bool
    ) -> Bool {
        guard hasLocalFirebaseUid, !hasLiveAuthSession else { return false }
        guard !isRegisteredIdentity, wasDeclaredByThisDevice else { return false }
        return true
    }
}

// MARK: - Why an identity was retired (FR-60(a)/(c) settle)

/// `detachAnonymousIdentityLocally` serves two populations that need DIFFERENT settles, and
/// the difference was previously carried by a `StaticString` used only for a DEBUG print.
///
///  * The child whose own account was deleted server-side keeps their local profile: the
///    username and avatar are theirs, the trips are theirs, and only the dead uid goes.
///  * The RESTORED identity that this epoch's under-13 answer does not own is somebody
///    else's account (or a previous epoch's). Wave 1 dropped the session but left the
///    profile it had already hydrated from that account's `users/{uid}` — which is why a
///    reinstall came back as "LittleTimmy" on a device whose age answer had been wiped: the
///    launch bootstrap reads the Keychain-restored uid's document long before the age screen
///    is shown, and the detach that follows never undid the inheritance.
enum IdentityDetachReason: String {
    /// FR-60(a): an under-13 answer landed on an identity it does not own.
    case restoredIdentityUnder13Answer
    /// FR-60(c): a confirmed-absent `users/{uid}` — declined, or remove-and-delete.
    case serverDeletedIdentity
    /// Firebase force-signed-out an anonymous session that no longer exists.
    case vanishedAnonymousSession
    /// A uid already on the one-way ratchet was offered to the session again.
    case alreadyDetachedIdentity
    /// A local player naming a uid with no Auth session left (`requiresLocalOnlyDetach`).
    case sessionLostBeforeRedemption
    /// §3.1.1 item 7 (2026-08-28): a PRIOR detach ran before `modelContext` existed, so
    /// its row mutations silently no-oped while the one-way ratchet stuck — leaving a row
    /// that still carries the retired identity. This re-run converges the device to the
    /// detached state the ratchet already recorded.
    case residualStateAfterDetach
    /// FR-84 follow-up (owner T7, 2026-09-14): the child's account moved to ANOTHER device and
    /// the server revoked this one's session. The account is somebody's — it is now on the new
    /// device — so this device must not keep wearing its name and avatar until a relaunch.
    case transferredAwayIdentity
    /// SRS L71 (item 15, owner 2026-12-14): a 13+ answer landed on a credential-less account
    /// the Keychain handed back after a reinstall and the server did not say "not a child", or
    /// Create Account ran over that account during the first run. Not this player's: a fresh
    /// start.
    case restoredIdentityAdultAnswer

    /// True when the local player must NOT keep the retired account's identity fields.
    /// The two restored-identity cases (under-13 and 13+ answers) and the transferred-away
    /// account: there the account is somebody else's, so carrying its username/avatar forward
    /// is the same mistake as carrying its uid.
    var discardsInheritedProfile: Bool {
        self == .restoredIdentityUnder13Answer
            || self == .transferredAwayIdentity
            || self == .restoredIdentityAdultAnswer
    }

    /// SRS L71: the dropped local row gets a NEW local id, so nothing keyed to the old uid
    /// (trips, events, streak, reward marks) is rebound onto, shown to or uploaded under the
    /// new user. Same reassignment as `FirebaseAuthService.resetLocalUserToGuest()`.
    /// SRS L95 (owner 2026-12-15): the under-13 drop too; a child again after a reinstall is
    /// always a NEW child, and nothing of the dropped account is shown to it or moved onto
    /// its later account. Not the transferred-away account (not asked).
    var startsFreshLocalIdentity: Bool {
        self == .restoredIdentityAdultAnswer
            || self == .restoredIdentityUnder13Answer
    }
}

// MARK: - Unconsented-child cloud footprint (FR-60(b)/(d) acceptance seam)

/// FR-60's promise is not "a child's uid is deleted afterwards" — it is that an unconsented
/// child leaves **no server footprint at all**, and FR-60(d) is explicit that the profile
/// write is what "follows" consent, not what precedes it.
///
/// The pre-FR-88 holds could not express that. They key on a UID SET — pending-declaration
/// and detached — so they cover a uid that owes a declaration and a uid that is dead, and
/// nothing in between. The population in between is the one that keeps reappearing in device
/// testing: a child who provisioned at share-code entry (FR-60(b) sanctions the mint) whose
/// redemption then went nowhere — a wrong code, a throttle, a decline that spared the
/// account. They hold a live anonymous uid, no consent, and no family deciding about them,
/// and every ordinary profile writer treats them as an ordinary account. Changing an avatar
/// publishes a child's name and avatar to a server that has no consent to hold either.
///
/// FR-88 is what finally makes the rule expressible: `users/{uid}.pendingFamilyRequest` is
/// server truth for "a family is deciding about me", so the sanctioned window has an
/// observable end as well as a beginning.
///
/// The window, stated once: **a child's cloud profile is writable exactly while consent is
/// being sought or has been granted.**
///
/// SRS L121, point 2 B (owner 2026-12-20) narrows what "writable" means while consent is
/// being sought: only the nickname and the avatar go up (`profileKeysSentBeforeConsent`).
/// The login date, the settings and the rest of the profile wait until consent is given.
enum UnconsentedChildCloudWritePolicy {
    /// SRS L121, point 2 B (owner 2026-12-20): before a parent has confirmed, the only
    /// profile values a child's phone sends are the two the family's adult must see to
    /// decide who is asking. Everything else the profile save would send waits for consent.
    /// The same two keys the server copies onto the join request
    /// (`PENDING_REQUEST_IDENTITY_FIELDS`).
    static let profileKeysSentBeforeConsent: Set<String> = ["userName", "avatarId"]

    /// What the profile save writes for a child without consent: the two keys, out of the
    /// map it would otherwise send in full.
    static func profileSentBeforeConsent(from data: [String: Any]) -> [String: Any] {
        data.filter { profileKeysSentBeforeConsent.contains($0.key) }
    }

    /// SRS L121, point 2 B: a child's row that still owes its full profile to the server
    /// keeps the values the server record does not hold yet, whatever a merge from the
    /// server brings. The reduced save marks the row (`needsSync`), and no merge clears the
    /// mark while this rule holds; the full save clears it. So the rule also covers the
    /// moments between consent and that save. (The other places that clear the mark end or
    /// replace the identity: sign-out, a detached identity, a row adopted from another
    /// device, which therefore merges as always.)
    static func keepsHeldLocalValues(rowNeedsSync: Bool, isChildAccount: Bool) -> Bool {
        rowNeedsSync && isChildAccount
    }

    /// The same rule for a row on this phone. The child signal is read from the three
    /// stores keyed by uid (this device's declaration, this session's server answer, the
    /// answer kept from an earlier session), not from the session service: at a start-up
    /// load the session's current user may not be set yet.
    @MainActor
    static func keepsHeldLocalValuesNow(of row: AppUser, userId: String) -> Bool {
        keepsHeldLocalValues(
            rowNeedsSync: row.needsSync,
            isChildAccount: AgeGateStore.shared.isDeclaredChildUserId(userId)
                || UserRepository.shared.isChildAccount(for: userId) == true
                || ChildSignalCache.shared.cachedIsChildAccount(for: userId) == true
        )
    }

    /// - Parameters:
    ///   - isUnconsentedChild: `ChildRestrictedModeService.isRestrictedUnconsentedChild`. A
    ///     consented child is a full member (FR-85) and writes freely; an adult is untouched.
    ///   - isFamilyApprovalPending: the FR-88 reconciled value. Server truth wins; the
    ///     device's optimistic flag stands only while the server has not answered, which is
    ///     the same fail-toward-open direction the banner uses — an offline child mid-consent
    ///     must not have their profile write silently dropped.
    ///   - isSeekingConsentNow: this child is PURSUING ADMISSION right now — the whole
    ///     share-code attempt, from the moment the code is submitted until the redemption
    ///     resolves. Their profile write is part of the sanctioned window (FR-83/FR-86 need
    ///     the name and avatar to distinguish two pending children), and it necessarily runs
    ///     before any pending row exists.
    ///
    ///     Device pass 2026-08-17 (wave 8). This parameter was `isConsentSeekingProvisioning`
    ///     and it meant "the uid is inside FR-60(b)'s mint sequence". That is a statement about
    ///     PROVISIONING, and provisioning is the one thing a sticky post-revocation child does
    ///     NOT do — they already hold a uid, so the mint is skipped and the window never
    ///     opened for the population FR-26 names as needing re-admission most. The window is
    ///     about intent, not about identity creation: see `AgeGateStore.beginConsentSeeking`,
    ///     which now owns it for the whole attempt rather than for one method's body.
    static func isWriteHeld(
        isUnconsentedChild: Bool,
        isFamilyApprovalPending: Bool,
        isSeekingConsentNow: Bool
    ) -> Bool {
        guard isUnconsentedChild else { return false }
        return !isFamilyApprovalPending && !isSeekingConsentNow
    }

    /// FR-19's asymmetric trust applied to the WRITE side (SRS §3.1.1 item 5, owner device
    /// find 2026-08-26): an ANONYMOUS session whose server child flag is UNRESOLVED this
    /// process may not write launch bookkeeping (login timestamps).
    ///
    /// `UserRepository.isChildAccount(for:)`'s own contract says "nil is NEVER treated as
    /// 'not child' for gating" — and the launch write was doing exactly that. A reinstall
    /// wipes every device-local child marker (age answer, ratchet, `ChildSignalCache`)
    /// while the Keychain still restores the child's uid, so the first hold answer of the
    /// process was blind and the login-timestamp merge landed on an unconsented child's
    /// `users/{uid}`. Resolve first, write after: on the ordinary online launch the
    /// hydrate ingests the flag BEFORE the tracking write runs, so an adult guest loses
    /// nothing — only a session nobody has classified yet is held, and only until the
    /// server answers.
    ///
    /// Registered (non-anonymous) sessions are exempt: they authenticated with
    /// credentials, and child registered accounts are governed by their own holds.
    static func isUnresolvedAnonymousLaunchWriteHeld(
        isAnonymousSession: Bool,
        resolvedIsChildAccount: Bool?
    ) -> Bool {
        isAnonymousSession && resolvedIsChildAccount == nil
    }
}

// MARK: - Consent-seeking redemption sequence (FR-60(b) acceptance seam)

/// The ordering FR-60(b) mandates when an under-13 local player enters a family share code.
/// Extracted as pure rules so the sequence is pinned by test without Firebase, in the same
/// spirit as `ChildRegistrationOrderingTests`' transcription of the FR-27 sequence.
///
/// Why the order is load-bearing, step by step:
///  1. `mintAnonymousIdentity` — nothing before this exists server-side. This is the first
///     and only moment an under-13 player acquires a backend identity.
///  2. `bindDeclaration` — FR-27's bind-before-publish discipline. The uid is bound
///     SYNCHRONOUSLY, before `currentUser` publishes it, because the instant it is
///     observable SwiftUI can run a `users/{uid}` writer; binding after the declaration's
///     `await` leaves that window unguarded by construction. Violating this is what
///     produced the "created an account, set to child, but am seeing ads" incident.
///  3. `declareChildRegistration` — the server sets `isChildAccount = true` BEFORE any
///     profile write. Under FR-60 it is also what makes step 4 possible at all: the server
///     carve-out (`assertRegisteredAccountOrDeclaredChild`) admits an anonymous caller only
///     on that flag.
///  4. `redeemShareCode` — last. Redeeming with an undeclared uid would present an
///     anonymous, unflagged account to the family, and the captain's approval would then
///     admit a child as an adult.
enum ChildConsentRedemptionPolicy {
    enum Step: Int, CaseIterable, Comparable {
        case mintAnonymousIdentity
        case bindDeclaration
        case declareChildRegistration
        case redeemShareCode

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// FR-60(b) order, in one place, so a test can assert it rather than a comment.
    static let orderedSteps: [Step] = Step.allCases

    /// True when share-code entry must provision first: an under-13 epoch that has no uid
    /// yet. A child who already holds a uid (declined once and re-entering, or sticky
    /// post-revocation) skips straight to redemption.
    static func requiresProvisioning(hasFirebaseUid: Bool, category: AgeGateCategory?) -> Bool {
        !hasFirebaseUid && category == .under13
    }

    /// FR-60(c) zombie guard, run BEFORE `requiresProvisioning` decides to skip.
    ///
    /// "A child who already holds a uid skips straight to redemption" is only sound while
    /// that uid still exists. After a decline or a remove-and-delete it does not, and the
    /// skip is what strands the child: the callable's declared-child read hits a deleted
    /// document and refuses them as unregistered, on every code they try, forever. The
    /// existing uid therefore has to be verified against the server before it is trusted;
    /// `DetachedIdentityDetectionPolicy` owns the verdict.
    static func requiresIdentityVerification(hasFirebaseUid: Bool, category: AgeGateCategory?) -> Bool {
        hasFirebaseUid && category == .under13
    }

    /// The gate in front of step 4. A uid whose declaration never reached the server is
    /// exactly the "flagless account" failure shape FR-27 exists to prevent, so redemption
    /// is refused and retried rather than proceeding — the uid stays bound and its profile
    /// write stays held (`UserDocumentWritePolicy`), so nothing leaks in the meantime.
    static func mayRedeem(hasFirebaseUid: Bool, isDeclarationOutstanding: Bool) -> Bool {
        hasFirebaseUid && !isDeclarationOutstanding
    }

    /// SRS §3.1.1 item 3 (owner ruling 2026-08-26): only an ACCEPT pursues admission, so
    /// only an accept may run inside the consent-seeking window. §312.5(c)(1) covers
    /// pre-consent identity collection solely for the purpose of obtaining consent — a
    /// child REFUSING an invite is doing the opposite, so a decline must never provision,
    /// publish a profile, or open the window. Wave 8 briefly wrapped both paths; this
    /// policy is what keeps that from coming back unnoticed.
    static func inviteResponseSeeksConsent(accept: Bool) -> Bool { accept }

// MARK: - What the consent exit does with the session in front of it

    /// FR-26/FR-28f (device pass 2026-08-17, wave 8). Re-admission is one of the two exits a
    /// sticky post-revocation child MUST always have, and the exit had a dead end in it.
    ///
    /// `requiresProvisioning` answers ONE question — "must a uid be minted?" — and the caller
    /// treated a `false` as "then there is nothing to do but redeem". That is wrong for the
    /// state this whole family of bugs keeps producing: **a uid on the local row with no Auth
    /// session behind it.** `hasFirebaseUid` is true, so the mint is skipped; the session is
    /// dead, so the exit refuses with `child_gate.join.setup_incomplete`; and the refusal is
    /// worded as retryable while the state that produced it is terminal. Every subsequent code
    /// takes the identical path. That is a locked-out child, which FR-26 forbids.
    ///
    /// Making the decision a total function over the three facts that matter is the fix: there
    /// is no input for which the answer is "refuse", because at this exit there is always
    /// something the device can do.
    enum Resolution: Equatable {
        /// Not a child session and no under-13 answer — an adult redeeming a code. The exit's
        /// ordinary gates own them; this method has nothing to add.
        case passThrough
        /// A live session on an existing uid. The sticky post-revocation child's normal path:
        /// publish the profile inside the window (FR-83/FR-86) and redeem.
        case redeemWithExistingIdentity
        /// A uid whose Auth session is gone. An anonymous session has no credentials, so it is
        /// unrecoverable — the uid is residue. Settle it locally, then mint.
        case settleThenProvision
        /// FR-60(b)'s ordinary first provisioning: an under-13 player with no uid at all.
        case provision
    }

    /// - Parameters:
    ///   - isChildSession: `ChildRestrictedModeService.isChildAccountSession`. Wider than
    ///     `category == .under13` on purpose — a sticky child's evidence can be server truth
    ///     (`isChildAccount`) on a device whose epoch answer was cleared by a reinstall or a
    ///     hard reset, and that child is exactly the one who must not be stranded.
    static func resolution(
        hasFirebaseUid: Bool,
        hasLiveAuthSession: Bool,
        isChildSession: Bool,
        category: AgeGateCategory?
    ) -> Resolution {
        let isChildFlow = isChildSession || category == .under13
        guard isChildFlow else {
            // An adult with no uid still provisions through the ordinary guest path, not this
            // one; an adult with a uid has nothing to do here either.
            return .passThrough
        }
        guard hasFirebaseUid else { return .provision }
        return hasLiveAuthSession ? .redeemWithExistingIdentity : .settleThenProvision
    }
}

// MARK: - Consent assurance levels (FR-59.2 / v4 FR-108 — Swift mirror)

/// The client half of the leveled-consent framework. MIRRORS `consentRequestsCore.ts`
/// exactly — the level lattice and required level are pinned by a parity test on each
/// side, so the two runtimes cannot drift (progression-catalog discipline).
///
/// Owner design 2026-08-27: awaiting-state UI derives from THIS data, not from
/// hardcoded copy — when a Level 2 method ships, its rows describe their own
/// verification channel by adding a case here, and no view changes.
enum ConsentAssurancePolicy {
    /// Server-owned required level; MVP default 1 (email_plus), per the owner's
    /// 2026-08-27 ruling. The runtime knob rides the FR-104 wave.
    static let requiredLevel = 1

    /// The closed method lattice — raw values match the server's consent records.
    enum Method: String, CaseIterable {
        case emailPlus = "email_plus"
        case cardTransaction = "card_transaction"
        case idVerification = "id_verification"

        var assuranceLevel: Int {
            switch self {
            case .emailPlus: return 1
            case .cardTransaction, .idVerification: return 2
            }
        }
    }

    /// What an awaiting-verification approval row shows, keyed by the method in flight.
    /// MVP has exactly one method, so rows resolve it from `requiredLevel`; when a second
    /// method exists the row will carry the server-stamped method instead.
    struct AwaitingPresentation: Equatable {
        var subtitleKey: String
        var cancelAccessibilityKey: String
        var iconSystemName: String
    }

    static func awaitingPresentation(
        method: Method = .emailPlus
    ) -> AwaitingPresentation {
        switch method {
        case .emailPlus:
            return AwaitingPresentation(
                subtitleKey: "family.approval.awaiting_guardian_subtitle",
                cancelAccessibilityKey: "family.a11y.cancel_guardian_confirmation",
                iconSystemName: "envelope.badge"
            )
        case .cardTransaction, .idVerification:
            // Level 2 ships with its own copy; until then these cases are unreachable
            // (no server path mints them) and fall back to the email presentation so a
            // premature record can never render a blank row.
            return awaitingPresentation(method: .emailPlus)
        }
    }

    
}


// MARK: - Profile-write policy (FR-27 acceptance seam)

/// Pure decision behind `FirebaseAuthService.saveUserDataToFirestore`: the ONLY accounts
/// whose profile write can ever be held are the uids a registration flow provisioned
/// while their under-13 declaration is still outstanding. Existing accounts are never
/// held and can never be declared by a stored answer (incident-1 regression: the policy
/// takes no category/answer input at all — an unbound stale answer cannot hold or
/// declare anything).
enum AgeGateProfileWritePolicy {
    /// - Parameter detachedIdentityUserIds: FR-60(c) zombie guard. A uid this device
    ///   detached because the account no longer exists server-side is held FOREVER — the
    ///   pending-declaration half releases once a declaration lands, which is precisely why
    ///   it never covered a DELETED declared child (its declaration had already landed).
    static func isProfileWriteHeld(
        userUid: String?,
        pendingDeclarationUserIds: Set<String>,
        detachedIdentityUserIds: Set<String> = []
    ) -> Bool {
        guard let userUid, !userUid.isEmpty else { return false }
        return pendingDeclarationUserIds.contains(userUid)
            || detachedIdentityUserIds.contains(userUid)
    }
}

// MARK: - users/{uid} document write guard (FR-27 ordering, all writers)

/// Every Firestore writer that can CREATE `users/{uid}` must pass this, not just the
/// profile write. `setData(merge: true)` creates the document when it is absent, so a
/// preference write (notification prefs, game defaults, participation defaults) racing
/// ahead of the declaration would provision a FLAGLESS `users/{uid}` for a child — the
/// exact shape that reads back as `isChildAccount` absent → not-a-child, turns on ads,
/// and (post-F-8) trips the manager-correction path that erases the device's under-13
/// lineage for good.
///
/// The declare-before-write choke point (`createNewUserFromFirebase` /
/// `saveUserDataToFirestore`) is the only writer permitted to bring the document into
/// existence; everyone else waits behind the same hold.
enum UserDocumentWritePolicy {
    /// Held for the uids that still owe a child declaration, and forever for the uids this
    /// device detached because the account behind them was deleted server-side.
    static func isWriteHeld(
        userId: String?,
        pendingDeclarationUserIds: Set<String>,
        detachedIdentityUserIds: Set<String> = []
    ) -> Bool {
        AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: userId,
            pendingDeclarationUserIds: pendingDeclarationUserIds,
            detachedIdentityUserIds: detachedIdentityUserIds
        )
    }
}

/// Thrown by `users/{uid}` writers that are held behind an outstanding child
/// declaration. Callers surface it like any other write failure and retry later; the
/// declaration itself is retried by the choke point.
struct UserDocumentWriteHeldError: LocalizedError {
    let userId: String

    var errorDescription: String? {
        "Profile write held pending child registration for \(userId)."
    }
}

// MARK: - Child-flag ingest policy (COPPA F-7, FR-19 asymmetric trust)

/// FR-19 requires that only THIS SESSION'S FRESH SERVER READ of `users/{uid}` may
/// resolve the child projection. A latency-compensated snapshot (served from the local
/// cache, or reflecting our own not-yet-acknowledged write) is not that read: for a
/// brand-new uid it shows the fields the client just wrote and nothing else, so a
/// missing `isChildAccount` there means "unknown", not "adult". Such snapshots leave
/// the tri-state projection nil, which keeps the session held (fail-closed).
enum ChildFlagIngestPolicy {
    static func mayIngest(isFromCache: Bool, hasPendingWrites: Bool) -> Bool {
        !isFromCache && !hasPendingWrites
    }
}
