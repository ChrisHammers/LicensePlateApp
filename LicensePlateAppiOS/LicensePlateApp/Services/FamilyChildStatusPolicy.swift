//
//  FamilyChildStatusPolicy.swift
//  LicensePlateApp
//
//  COPPA F-8 (FR-1/2/5/25/29/30/31): pure client-side policy for the family
//  child-management surfaces. Everything here is a value type or a static function so
//  the consent rules, callable payload shapes, and rejection mapping are unit-testable
//  without Firebase.
//
//  The SERVER is the authority (`childAccountCore.ts` / `familyChildStatusFlows.ts`).
//  This file exists so the UI mirrors those rules and a manager never walks into a raw
//  server rejection: every state the server refuses is a state the UI blocks first.
//

import Foundation
import FirebaseFunctions

// MARK: - Correction reasons (FR-2/FR-5)

/// The ONLY reasons a manager may clear the flag. Raw values match
/// `CHILD_STATUS_CORRECTION_REASONS` in `childAccountCore.ts`; a mismatch would be
/// rejected server-side as `invalid-argument`.
enum ChildStatusCorrectionReason: String, CaseIterable, Identifiable, Sendable {
    case flagSetInError = "flag_set_in_error"
    case childTurned13 = "child_turned_13"

    var id: String { rawValue }

    /// The form that names both numbers: the approval sheet, before consent (SRS L110).
    var localizedTitle: String { localizedTitle(ageLine: nil) }

    /// After consent, with the member's age line ("They turned 14"); `nil` names both numbers.
    /// The raw value `child_turned_13` is what the server stores and never changes.
    func localizedTitle(ageLine: Int?) -> String {
        switch self {
        case .flagSetInError: return "family.child.correction_reason.flag_set_in_error".localized
        case .childTurned13:
            return AgeLinePolicy.memberText(
                "family.child.correction_reason.child_turned_13",
                notKnownKey: "family.child.correction_reason.child_turned_13.not_known",
                ageLine: ageLine
            )
        }
    }
}

// MARK: - Consent capture (FR-31)

/// Draft state of the consent block shown wherever a manager marks someone a child
/// (approval — FR-1, and post-hoc set — FR-2). Both acknowledgments are required before
/// the callable may be sent; the server independently re-checks them.
struct ChildConsentDraft: Equatable, Sendable {
    var consentAcknowledged: Bool = false
    var guardianAffirmed: Bool = false
    /// Optional parent attestation of when the child turns 13, as one `YYYYMM` integer
    /// (owner ruling 2026-08-27: full month + year). `nil` = not supplied. Distinct by
    /// name AND provenance from the gate-derived `ageOutYearMonth` — never conflate.
    var expectedAgeOutYearMonth: Int?

    /// FR-31: consent is captured only when BOTH boxes are checked.
    var isComplete: Bool {
        consentAcknowledged && guardianAffirmed
    }

    /// Owner ruling 2026-08-28 (manager_set → email_plus): flagging an EXISTING member
    /// additionally requires the turns-13 attestation — the only possible age-out
    /// source for someone who never passed the child age gate, and the server refuses
    /// without it. The join-approve flow keeps `isComplete` (there the gate-derived
    /// marker exists and the attestation stays optional).
    var isCompleteForMemberFlag: Bool {
        isComplete && expectedAgeOutYearMonth != nil
    }

    mutating func reset() {
        self = ChildConsentDraft()
    }
}

/// Sanity window for the optional age-out year, mirroring `validateExpectedAgeOutYear`
/// (`childAccountCore.ts`): a child is younger than the age line of their home place, so
/// they reach it within that many years. The window is the same for every place and is as
/// wide as the highest line in `AgeLinePolicy` (14, Quebec, SRS L110); a test holds the
/// three numbers together.
enum ExpectedAgeOutYearOptions {
    static let maxYearsAhead = 14
    static let monthOptions = Array(1...12)

    static func options(currentYear: Int) -> [Int] {
        Array(currentYear...(currentYear + maxYearsAhead))
    }

    /// Compose the `YYYYMM` value from two picker selections; `nil` until both are chosen.
    static func compose(month: Int?, year: Int?) -> Int? {
        guard let month, let year, monthOptions.contains(month) else { return nil }
        return year * 100 + month
    }

    static func month(of yearMonth: Int?) -> Int? {
        guard let yearMonth else { return nil }
        let month = yearMonth % 100
        return monthOptions.contains(month) ? month : nil
    }

    static func year(of yearMonth: Int?) -> Int? {
        yearMonth.map { $0 / 100 }
    }

    /// Mirrors the server's `validateExpectedAgeOutYearMonth` window.
    static func isValid(_ yearMonth: Int?, currentYear: Int) -> Bool {
        guard let yearMonth else { return true }
        guard let month = month(of: yearMonth), monthOptions.contains(month) else {
            return false
        }
        let year = yearMonth / 100
        return year >= currentYear && year <= currentYear + maxYearsAhead
    }
}

// MARK: - Approval declaration (FR-1 / FR-25)

/// What the client knows about a pending requester's existing child flag.
///
/// `unknown` is a real, expected state, not an error: FR-12 denies peer reads of a
/// child's `users/{uid}` doc to anyone outside the child's family, and a pending
/// requester is by definition not a member yet. An unreadable target is therefore
/// treated exactly like a known-child target — the manager must answer explicitly.
enum ChildApprovalTargetState: Equatable, Sendable {
    /// A fresh read confirmed the target is not flagged.
    case notChild
    /// A fresh read (or a server rejection) showed the target is already flagged.
    case alreadyChild
    /// The target's flag could not be resolved this session.
    case unknown

    /// FR-25: sticky targets (and unresolvable ones) demand an explicit yes/no. The
    /// server rejects a silent approval; the UI blocks it first so no raw error shows.
    var requiresExplicitDeclaration: Bool {
        self != .notChild
    }
}

/// Draft state of the correction block shown when a manager clears an EXISTING child flag
/// during approval (FR-25 new-guardian correction).
///
/// COPPA FR-66(b): this branch used to be attestation-free on both sides — the UI asked for
/// nothing and the server required nothing, so a bare "no, not a child" cleared a sticky
/// flag. That was the middle link of a laundering chain (found a family from a throwaway
/// account, arrive from the real flagged account, clear your own flag). The server now
/// demands an enumerated reason AND both acknowledgments, exactly like a capture does, so
/// the UI collects them first — a manager must never walk into a raw server rejection.
struct ChildCorrectionDraft: Equatable, Sendable {
    var reason: ChildStatusCorrectionReason?
    /// "This member is 13 or older, or was marked as a child by mistake."
    var statusAcknowledged: Bool = false
    /// Reuses the SAME guardian sentence as a consent capture (`AFFIRMATION_VERSION`).
    var guardianAffirmed: Bool = false

    var isComplete: Bool {
        reason != nil && statusAcknowledged && guardianAffirmed
    }

    mutating func reset() {
        self = ChildCorrectionDraft()
    }
}

/// Per-request draft of the approval-time child declaration.
struct ChildApprovalDraft: Equatable, Sendable {
    /// `nil` = the manager has not answered. For `.notChild` targets the UI seeds
    /// `false` (no answer: the age group they have stays); for sticky/unknown targets it
    /// stays `nil` until the manager chooses.
    var isChild: Bool?
    var consent = ChildConsentDraft()
    var correction = ChildCorrectionDraft()
    /// SRS L125 v2: with `isChild == false`, the group chosen ("A teen" / "An adult"), or
    /// nil: the seeded no-answer of a requester who is not a child, or today's "not a child"
    /// (an adult) for a child requester.
    var nonChildGroup: ApprovalNonChildGroup?
    /// SRS L125 v2: "When they turn 18" (YYYYMM), asked with "A teen".
    var teenAdultYearMonth: Int?
    /// SRS L125 v2: a teen requester set as an adult: a reason and both boxes.
    var teenCorrection = TeenCorrectionDraft()

    /// The answer the three-choice card shows as chosen.
    func selectedChoice(state: ChildApprovalTargetState) -> MemberAgeGroupChoice? {
        switch isChild {
        case .some(true): return .child
        case .some(false):
            if let nonChildGroup { return nonChildGroup == .teen ? .teen : .adult }
            return state.requiresExplicitDeclaration ? .adult : nil
        case .none: return nil
        }
    }

    static func initial(for state: ChildApprovalTargetState) -> ChildApprovalDraft {
        ChildApprovalDraft(isChild: state.requiresExplicitDeclaration ? nil : false)
    }
}

enum ChildApprovalPolicy {
    /// SRS L102: whether a parent may clear an existing child flag while approving a join
    /// request. ON (owner, 2026-12-17: "The checkboxes would allow the approval sheet to work?
    /// If they do then yes I want them."): for a target marked as a child (`.alreadyChild`)
    /// "No, 13 or older" opens the reason-and-boxes section (FR-25 new-guardian correction,
    /// FR-66(b)) and Approve waits for it to be complete. OFF gives the other behaviour, kept
    /// in the code and tested: "No, 13 or older" cannot be chosen, the correction block is not
    /// shown, and the parent approves as a child or declines ("only Yes or Decline").
    /// The server accepts the correction path either way; this switch only shows or hides it.
    nonisolated static let allowsClearAtApproval = true

    /// Whether the "No, 13 or older" answer may be chosen for a target in `state`.
    static func canChooseNotChild(state: ChildApprovalTargetState) -> Bool {
        canChooseNotChild(state: state, allowsClearAtApproval: allowsClearAtApproval)
    }

    static func canChooseNotChild(
        state: ChildApprovalTargetState,
        allowsClearAtApproval: Bool
    ) -> Bool {
        allowsClearAtApproval || state != .alreadyChild
    }

    /// Whether Approve may be enabled. Mirrors `evaluateApprovalChildDeclaration`:
    /// - explicit declaration required for sticky/unknown targets;
    /// - `isChild == true` is a consent capture and needs both acknowledgments;
    /// - `isChild == false` on an ALREADY-FLAGGED target is the FR-66(b) correction and
    ///   needs a reason plus both acknowledgments.
    ///
    /// `.unknown` targets are deliberately NOT gated on the correction block. The flag could
    /// not be read (FR-12 denies peer reads of a non-family child's doc), so demanding a
    /// correction from every unreadable target would put that ceremony in front of ordinary
    /// adult approvals. If the target does turn out to be flagged, the server rejects and
    /// `FamilyPendingApprovalsViewModel` re-resolves the row to `.alreadyChild` (SRS L102: on
    /// `details.reason` child_clear_evidence_required), which then shows the block on the second
    /// pass, or, while `allowsClearAtApproval` is off, leaves only "Yes, under 13" or Decline.
    static func canApprove(
        state: ChildApprovalTargetState,
        draft: ChildApprovalDraft,
        requesterIsTeen: Bool = false,
        currentYearMonth: Int = TeenDeclarationPolicy.currentYearMonth()
    ) -> Bool {
        canApprove(
            state: state,
            draft: draft,
            allowsClearAtApproval: allowsClearAtApproval,
            requesterIsTeen: requesterIsTeen,
            currentYearMonth: currentYearMonth
        )
    }

    static func canApprove(
        state: ChildApprovalTargetState,
        draft: ChildApprovalDraft,
        allowsClearAtApproval: Bool,
        requesterIsTeen: Bool = false,
        currentYearMonth: Int = TeenDeclarationPolicy.currentYearMonth()
    ) -> Bool {
        guard let isChild = draft.isChild else {
            return isAnswerOptional(state: state, requesterIsTeen: requesterIsTeen)
        }
        if isChild {
            return draft.consent.isComplete
        }
        // SRS L102: with the switch off, "not a child" is never an approvable answer for a
        // flagged target (defensive: the view does not let it be chosen).
        guard canChooseNotChild(state: state, allowsClearAtApproval: allowsClearAtApproval) else {
            return false
        }
        if showsCorrectionBlock(state: state, draft: draft, allowsClearAtApproval: allowsClearAtApproval),
           !draft.correction.isComplete {
            return false
        }
        // SRS L125 v2 (owner 2026-12-23: "work the same as a child"): a teen
        // requester's answer is required, as a child's is; the seeded "no answer" does not
        // approve.
        if requesterGroup(state: state, requesterIsTeen: requesterIsTeen) == .teen, draft.nonChildGroup == nil {
            return false
        }
        // SRS L125 v2: "A teen" needs the month; a teen set as an adult needs its reason
        // and both boxes.
        if showsTeenMonthPicker(state: state, requesterIsTeen: requesterIsTeen, draft: draft),
           !TeenAdultYearMonthOptions.isValid(draft.teenAdultYearMonth, currentYearMonth: currentYearMonth) {
            return false
        }
        if showsTeenCorrectionBlock(state: state, requesterIsTeen: requesterIsTeen, draft: draft),
           !draft.teenCorrection.isComplete {
            return false
        }
        return true
    }

    // MARK: SRS L125 v2: "Is this member a child, a teen, or an adult?"

    /// The requester's present group: the fresh child read (child wins), then the pending
    /// row's `requesterIsTeen` (a teen also when the child flag could not be read: the
    /// server keeps the teen group unless "An adult" carries the teen evidence). An
    /// unreadable flag without the teen mark is `nil` (treated as a child: the answer is
    /// required).
    static func requesterGroup(state: ChildApprovalTargetState, requesterIsTeen: Bool) -> FamilyMemberAgeGroup? {
        switch state {
        case .alreadyChild: return .child
        case .unknown: return requesterIsTeen ? .teen : nil
        case .notChild: return requesterIsTeen ? .teen : .adult
        }
    }

    /// The answers offered. A child, teen (owner 2026-12-23: "the same as a child") or
    /// unreadable requester gets all three: their own group is the answer that keeps it (for
    /// a teen, "A teen" sends no change and asks no month). An adult requester is
    /// not offered "An adult": no answer keeps it. With `allowsClearAtApproval` off, a child
    /// requester's "A teen" and "An adult" stay on screen but cannot be chosen: `canChoose`.
    static func offeredChoices(state: ChildApprovalTargetState, requesterIsTeen: Bool) -> [MemberAgeGroupChoice] {
        switch requesterGroup(state: state, requesterIsTeen: requesterIsTeen) {
        case .adult: return [.child, .teen]
        case .teen, .child, nil: return MemberAgeGroupChoice.allCases
        }
    }

    /// Whether an offered answer may be chosen (SRS L102's switch, for a child requester).
    static func canChoose(_ choice: MemberAgeGroupChoice, state: ChildApprovalTargetState) -> Bool {
        choice == .child || canChooseNotChild(state: state)
    }

    /// Only an adult requester's answer is optional: no answer keeps them an adult. A
    /// teen requester answers, as a child requester does (owner 2026-12-23: "the same
    /// as a child"), and so does one whose child flag could not be read but whose pending row
    /// says teen (the server marks only a requester who is not a child; if it refuses,
    /// the row is read again).
    static func isAnswerOptional(state: ChildApprovalTargetState, requesterIsTeen: Bool) -> Bool {
        requesterGroup(state: state, requesterIsTeen: requesterIsTeen) == .adult
    }

    /// "When they turn 18" is asked with "A teen", except for a teen requester: for
    /// them "A teen" keeps the group and the month the server holds.
    static func showsTeenMonthPicker(
        state: ChildApprovalTargetState,
        requesterIsTeen: Bool,
        draft: ChildApprovalDraft
    ) -> Bool {
        draft.isChild == false && draft.nonChildGroup == .teen
            && requesterGroup(state: state, requesterIsTeen: requesterIsTeen) != .teen
    }

    /// A teen requester set as an adult: a reason and both boxes.
    static func showsTeenCorrectionBlock(
        state: ChildApprovalTargetState,
        requesterIsTeen: Bool,
        draft: ChildApprovalDraft
    ) -> Bool {
        requesterGroup(state: state, requesterIsTeen: requesterIsTeen) == .teen
            && draft.isChild == false && draft.nonChildGroup == .adult
    }

    /// Whether the consent block is shown (the manager said "yes, a child").
    static func showsConsentBlock(draft: ChildApprovalDraft) -> Bool {
        draft.isChild == true
    }

    /// Whether the FR-66(b) correction block is shown — clearing a flag we KNOW is set.
    /// SRS L102: never while `allowsClearAtApproval` is off.
    static func showsCorrectionBlock(
        state: ChildApprovalTargetState,
        draft: ChildApprovalDraft
    ) -> Bool {
        showsCorrectionBlock(state: state, draft: draft, allowsClearAtApproval: allowsClearAtApproval)
    }

    static func showsCorrectionBlock(
        state: ChildApprovalTargetState,
        draft: ChildApprovalDraft,
        allowsClearAtApproval: Bool
    ) -> Bool {
        allowsClearAtApproval && state == .alreadyChild && draft.isChild == false
    }
}

// MARK: - SRS L125 v2: the teen group, set the way a child is set

/// The three answers to "Is this member a child, a teen, or an adult?".
enum MemberAgeGroupChoice: String, CaseIterable, Identifiable, Sendable {
    case child, teen, adult

    var id: String { rawValue }

    var localizedTitle: String { "family.age_group.choice.\(rawValue)".localized }
}

/// The group sent as `ageGroup` (a child is set with `isChild`).
enum ApprovalNonChildGroup: String, Equatable, Sendable {
    case teen, adult
}

/// A family member's present group. The child flag wins over the teen copy.
enum FamilyMemberAgeGroup: String, Equatable, Sendable {
    case child, teen, adult

    static func of(isChild: Bool, isTeen: Bool) -> FamilyMemberAgeGroup {
        if isChild { return .child }
        return isTeen ? .teen : .adult
    }
}

/// The only reasons a parent may set a teen as an adult. Raw values match
/// `TEEN_STATUS_CORRECTION_REASONS` in `childAccountCore.ts`.
enum TeenStatusCorrectionReason: String, CaseIterable, Identifiable, Sendable {
    case flagSetInError = "flag_set_in_error"
    case teenTurned18 = "teen_turned_18"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .flagSetInError: return "family.child.correction_reason.flag_set_in_error".localized
        case .teenTurned18: return "family.teen.correction_reason.teen_turned_18".localized
        }
    }
}

/// A teen requester set as an adult on approval: the same evidence a child's clear carries.
struct TeenCorrectionDraft: Equatable, Sendable {
    var reason: TeenStatusCorrectionReason?
    var statusAcknowledged: Bool = false
    var guardianAffirmed: Bool = false

    var isComplete: Bool {
        reason != nil && statusAcknowledged && guardianAffirmed
    }
}

/// "Set as a teen" and a teen's "Set as an adult" in the family settings. A child's "Set as
/// an adult" is the child correction (`setChildStatus` with `isChild: false`); "Mark as a
/// child" is the child consent (`isChild: true`).
enum FamilyAgeGroupChange: Equatable, Sendable {
    case childToTeen(reason: ChildStatusCorrectionReason, adultYearMonth: Int)
    case setTeen(adultYearMonth: Int)
    case teenToAdult(reason: TeenStatusCorrectionReason)
}

/// The age-group controls offered for a member, by present group, never offering it.
enum FamilyAgeGroupControl: String, Equatable, Sendable {
    case markAsChild, setAsTeen, setAsAdult
}

enum FamilyAgeGroupControlPolicy {
    static func controls(for group: FamilyMemberAgeGroup) -> [FamilyAgeGroupControl] {
        switch group {
        case .child: return [.setAsTeen, .setAsAdult]
        case .teen: return [.markAsChild, .setAsAdult]
        case .adult: return [.markAsChild, .setAsTeen]
        }
    }
}

/// "When they turn 18": mirrors the server's `isValidAdultYearMonth` (a month of 1 to 12,
/// this month or later, at most six years ahead by year).
enum TeenAdultYearMonthOptions {
    static let maxYearsAhead = 6

    static func yearOptions(currentYear: Int) -> [Int] {
        Array(currentYear...(currentYear + maxYearsAhead))
    }

    static func isValid(_ yearMonth: Int?, currentYearMonth: Int) -> Bool {
        guard let yearMonth else { return false }
        let month = yearMonth % 100
        guard (1...12).contains(month) else { return false }
        return yearMonth >= currentYearMonth && yearMonth / 100 <= currentYearMonth / 100 + maxYearsAhead
    }
}

/// Fixed slugs for `.familyChildStatusSet(source:)` (SRS §12). Never a uid, name, or age.
enum FamilyChildStatusAnalyticsSource: String, Sendable {
    case approval
    case familySettings = "family_settings"
}

// MARK: - Callable payloads

/// Pure builders for the four child-status callables. Kept separate from
/// `FamilyRepository` so the exact field names — which must match the server's
/// `data?.…` reads — are pinned by tests. `clientMetadata` is NEVER nested here: the
/// repository appends it as a sibling via `.addingClientMetadata()`
/// (client-metadata-cloud-calls rule).
enum FamilyChildStatusPayload {

    /// F-21 (FR-65): the scope selection and the consent-text version this build showed.
    /// Sent ONLY with a child consent (`isChild: true`); the server equality-gates the
    /// version and validates the selection, and never reads either on an adult or a clear.
    static let consentScopesField = "consentScopes"
    static let consentTextVersionField = "consentTextVersion"

    /// F-21 slice 6: the language the guardian's consent email, confirmation pages and
    /// follow-up notice are written in. Sent beside the scopes, only with a child consent;
    /// the server reads it leniently (anything but "es" / "fr" is English) and stores it on
    /// the consent request.
    static let noticeLanguageField = "noticeLanguage"

    /// Maps an app localization ("es", "es-419", "fr-CA", …) to the notice languages the
    /// server writes in: "en", "es" or "fr". Anything else, or none, is "en".
    static func noticeLanguage(forLocalization localization: String?) -> String {
        let base = localization?
            .lowercased()
            .split(whereSeparator: { $0 == "-" || $0 == "_" })
            .first
            .map(String.init) ?? ""
        switch base {
        case "es": return "es"
        case "fr": return "fr"
        default: return "en"
        }
    }

    /// The localization this build is showing the captain — the one the consent cards were
    /// rendered in — so the guardian's notices match what the captain read.
    static var appLocalization: String? {
        Bundle.main.preferredLocalizations.first
    }

    /// SRS L133: the dates of the Privacy Policy and the Terms of Service this device shows
    /// (a published text's date, else the compiled text's), sent beside the scopes so the
    /// consent record names the text the adult could read. The server reads it leniently
    /// (`resolveConsentPolicyVersions`): a date it cannot accept is replaced by its own.
    static let shownPolicyVersionsField = "shownPolicyVersions"

    private static func addingConsentScopeFields(
        to payload: [String: Any],
        appLocalization: String?,
        shownPolicyVersions: [String: String] = LegalDocumentProvider.shared.shownPolicyVersions
    ) -> [String: Any] {
        var payload = payload
        payload[shownPolicyVersionsField] = shownPolicyVersions
        payload[consentScopesField] = ConsentScopeCatalog.launchSelection.map(\.rawValue)
        payload[consentTextVersionField] = ConsentScopeCatalog.consentTextVersion
        payload[noticeLanguageField] = noticeLanguage(forLocalization: appLocalization)
        return payload
    }

    /// `setFamilyMemberChildStatus` — set branch (FR-2 set-true / FR-4).
    static func setChild(
        familyId: String,
        memberUserId: String,
        consent: ChildConsentDraft,
        appLocalization: String? = FamilyChildStatusPayload.appLocalization
    ) -> [String: Any] {
        var payload: [String: Any] = [
            "familyId": familyId,
            "memberId": memberUserId,
            "isChild": true,
            "consentAcknowledged": consent.consentAcknowledged,
            "guardianAffirmed": consent.guardianAffirmed
        ]
        if let yearMonth = consent.expectedAgeOutYearMonth {
            payload["expectedAgeOutYearMonth"] = yearMonth
        }
        return addingConsentScopeFields(to: payload, appLocalization: appLocalization)
    }

    /// `setFamilyMemberChildStatus` — clear branch (FR-5 correction only).
    static func clearChild(
        familyId: String,
        memberUserId: String,
        correctionReason: ChildStatusCorrectionReason
    ) -> [String: Any] {
        [
            "familyId": familyId,
            "memberId": memberUserId,
            "isChild": false,
            "correctionReason": correctionReason.rawValue
        ]
    }

    /// SRS L125 v2: `setFamilyMemberChildStatus` with `ageGroup` — "Set as a teen" (for a
    /// child: the child correction with the teen record) and "Set as an adult" for a teen.
    static func ageGroupChange(
        familyId: String,
        memberUserId: String,
        change: FamilyAgeGroupChange
    ) -> [String: Any] {
        var payload: [String: Any] = ["familyId": familyId, "memberId": memberUserId]
        switch change {
        case let .childToTeen(reason, adultYearMonth):
            payload["isChild"] = false
            payload["correctionReason"] = reason.rawValue
            payload["ageGroup"] = ApprovalNonChildGroup.teen.rawValue
            payload["adultYearMonth"] = adultYearMonth
        case let .setTeen(adultYearMonth):
            payload["ageGroup"] = ApprovalNonChildGroup.teen.rawValue
            payload["adultYearMonth"] = adultYearMonth
        case let .teenToAdult(reason):
            payload["ageGroup"] = ApprovalNonChildGroup.adult.rawValue
            payload["correctionReason"] = reason.rawValue
        }
        return payload
    }

    /// `requestChildDataDeletion` (FR-30).
    static func requestChildDataDeletion(familyId: String, childUserId: String) -> [String: Any] {
        ["familyId": familyId, "childUserId": childUserId]
    }

    /// `getParentalConsentStatus` (FR-29).
    static func parentalConsentStatus(familyId: String, childUserId: String) -> [String: Any] {
        ["familyId": familyId, "childUserId": childUserId]
    }

    /// `getChildDataInventory` (FR-61).
    static func childDataInventory(familyId: String, childUserId: String) -> [String: Any] {
        ["familyId": familyId, "childUserId": childUserId]
    }

    /// `approveFamilyJoinRequest_CaptainStep` (FR-1/FR-25). The child fields ride the
    /// existing approval payload; an unanswered draft omits `isChild` entirely, which is
    /// legal only for targets the server sees as non-child.
    static func respondToPendingRequest(
        familyId: String,
        requestId: String,
        approve: Bool,
        declaration: ChildApprovalDraft?,
        appLocalization: String? = FamilyChildStatusPayload.appLocalization
    ) -> [String: Any] {
        var payload: [String: Any] = [
            "familyId": familyId,
            "requestId": requestId,
            "response": approve ? "approve" : "decline"
        ]
        guard approve, let declaration, let isChild = declaration.isChild else {
            return payload
        }
        payload["isChild"] = isChild
        guard isChild else {
            // SRS L125 v2: "A teen" names the group and the month, for any requester.
            if declaration.nonChildGroup == .teen, let month = declaration.teenAdultYearMonth {
                payload["ageGroup"] = ApprovalNonChildGroup.teen.rawValue
                payload["adultYearMonth"] = month
            }
            // FR-66(b): a clear now carries the same evidence a capture does. Sent only when
            // the manager actually completed the correction block — for an unflagged target
            // the server treats `isChild: false` as a plain approval and reads none of this.
            if declaration.correction.isComplete, let reason = declaration.correction.reason {
                payload["correctionReason"] = reason.rawValue
                payload["consentAcknowledged"] = declaration.correction.statusAcknowledged
                payload["guardianAffirmed"] = declaration.correction.guardianAffirmed
                return payload
            }
            // SRS L125 v2: a teen requester set as an adult carries the teen reason and the
            // same two acknowledgements (the teen block is shown only for a teen requester).
            if declaration.nonChildGroup == .adult, declaration.teenCorrection.isComplete,
               let reason = declaration.teenCorrection.reason {
                payload["ageGroup"] = ApprovalNonChildGroup.adult.rawValue
                payload["correctionReason"] = reason.rawValue
                payload["consentAcknowledged"] = declaration.teenCorrection.statusAcknowledged
                payload["guardianAffirmed"] = declaration.teenCorrection.guardianAffirmed
            }
            return payload
        }
        payload["consentAcknowledged"] = declaration.consent.consentAcknowledged
        payload["guardianAffirmed"] = declaration.consent.guardianAffirmed
        if let yearMonth = declaration.consent.expectedAgeOutYearMonth {
            payload["expectedAgeOutYearMonth"] = yearMonth
        }
        return addingConsentScopeFields(to: payload, appLocalization: appLocalization)
    }
}

// MARK: - Consent-copy policy links

/// The two legal documents the consent copy cites (FR-31). A parent must be able to read
/// them in place, before affirming.
///
/// The references are markdown links inside the localized full-policy links line
/// (`family.consent_scope.full_policy_links`) rather than separate buttons. Markdown links
/// in a SwiftUI `Text` are real links to VoiceOver (link trait + links rotor), not styled
/// text. The scope cards' per-section links are `ConsentScopePolicyAnchor`, a separate type,
/// so `allCases` here stays exactly terms + privacy.
enum ChildConsentPolicyLink: String, Identifiable, CaseIterable, Sendable {
    case termsOfService = "terms"
    case privacyPolicy = "privacy"

    var id: String { rawValue }

    /// Intercepted by the consent block's `openURL` handler and never sent to the system,
    /// so this scheme deliberately does not overlap the app's real deep-link scheme.
    static let scheme = "rtr-legal"

    var url: URL? {
        URL(string: "\(Self.scheme)://\(rawValue)")
    }

    /// Resolves a tapped link. Returns nil for anything that is not one of ours, so the
    /// handler can fall back to the system.
    static func from(url: URL) -> ChildConsentPolicyLink? {
        guard url.scheme == scheme else { return nil }
        let key = url.host ?? url.path.replacingOccurrences(of: "/", with: "")
        return ChildConsentPolicyLink(rawValue: key)
    }
}

// MARK: - Repository seam

/// The three child-status callables, as a protocol so view models depend on behavior
/// rather than on `FamilyRepository` (and tests drive them without Firebase).
/// `FamilyRepository` is the only production conformer.
@MainActor
protocol FamilyChildStatusManaging: AnyObject {
    func setChildStatus(
        familyId: String,
        memberUserId: String,
        isChild: Bool,
        consentAcknowledged: Bool,
        guardianAffirmed: Bool,
        correctionReason: ChildStatusCorrectionReason?,
        expectedAgeOutYearMonth: Int?
    ) async throws

    /// SRS L125 v2: "Set as a teen" / a teen's "Set as an adult".
    func setAgeGroup(familyId: String, memberUserId: String, change: FamilyAgeGroupChange) async throws

    func requestChildDataDeletion(familyId: String, childUserId: String) async throws

    func getParentalConsentStatus(familyId: String, childUserId: String) async throws -> ParentalConsentStatus

    /// FR-61: the live review inventory. nil means the server answered with an
    /// unparseable shape — the surface degrades, never blocks.
    func getChildDataInventory(familyId: String, childUserId: String) async throws -> ChildDataInventory?

    /// FR-61 ex-member entry: children this account is the recorded guardian for.
    func listGuardedChildren() async throws -> [GuardedChildSummary]
}

// MARK: - Server rejection mapping

/// Recognizes the FR-25 "sticky target approved without an explicit declaration"
/// rejection so the UI can convert it into the explicit-choice state instead of showing
/// a raw server message. Belt-and-braces: the client already blocks this case whenever
/// it could read the target's flag; this covers the unreadable-target race.
///
/// Text matching follows the existing `FriendsFamilyInviteAnalytics` precedent — the
/// server sends no machine-readable `details.reason` for that rejection.
///
/// F-21 (FR-65): the two consent-scope rejections DO carry `details.reason`, on both the
/// approve and the Mark-as-a-child callables. Either one means this build's consent text
/// or scope selection is not what the server records, so the only fix is an app update.
enum FamilyChildApprovalRejection {
    static let consentTextOutdatedReason = "consent_text_outdated"
    static let consentScopesInvalidReason = "consent_scopes_invalid"
    /// The one message both reasons map to.
    static let updateRequiredMessageKey = "family.consent_scope.update_required"

    static func isConsentTextOutdated(_ error: Error) -> Bool {
        failedPreconditionReason(error) == consentTextOutdatedReason
    }

    static func isConsentScopesInvalid(_ error: Error) -> Bool {
        failedPreconditionReason(error) == consentScopesInvalidReason
    }

    static func requiresAppUpdate(_ error: Error) -> Bool {
        isConsentTextOutdated(error) || isConsentScopesInvalid(error)
    }

    /// `details.reason` of a callable `failed-precondition`, the precedent being
    /// `ChildRestrictedModeService.isChildRestrictionRejection`.
    private static func failedPreconditionReason(_ error: Error) -> String? {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain,
              FunctionsErrorCode(rawValue: nsError.code) == .failedPrecondition,
              let details = nsError.userInfo[FunctionsErrorDetailsKey] as? [String: Any] else {
            return nil
        }
        return details["reason"] as? String
    }

    /// SRS L102: `details.reason` on both refusals of the approval-time clear of a child-marked
    /// target (`evaluateApprovalChildDeclaration`): acknowledgments missing (failed-precondition)
    /// or correctionReason missing (invalid-argument).
    static let childClearEvidenceRequiredReason = "child_clear_evidence_required"

    /// SRS L102: `details.reason` on the FR-66(b) seasoning refusal of a complete correction
    /// (`assertGuardianClearSeasoning`: no second adult, and the request came less than 72 hours
    /// after the family). Shown as one translated sentence instead of the English message.
    static let familyTooNewForChildClearReason = "family_too_new_for_child_clear"
    static let familyTooNewMessageKey = "family.child.error.family_too_new"

    static func isFamilyTooNewForChildClear(_ error: Error) -> Bool {
        failedPreconditionReason(error) == familyTooNewForChildClearReason
    }

    static func isChildClearEvidenceRequired(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain else { return false }
        let code = FunctionsErrorCode(rawValue: nsError.code)
        guard code == .failedPrecondition || code == .invalidArgument,
              let details = nsError.userInfo[FunctionsErrorDetailsKey] as? [String: Any] else {
            return false
        }
        return details["reason"] as? String == childClearEvidenceRequiredReason
    }

    /// SRS L125 v2: the teen twins of the two approval refusals above
    /// (`TEEN_CLEAR_EVIDENCE_REQUIRED_REASON`, `FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON`).
    static let teenClearEvidenceRequiredReason = "teen_clear_evidence_required"
    static let familyTooNewForTeenClearReason = "family_too_new_for_teen_clear"

    static func isFamilyTooNewForTeenClear(_ error: Error) -> Bool {
        failedPreconditionReason(error) == familyTooNewForTeenClearReason
    }

    /// SRS L125 v2: the teen refusals the family screens can get. Their sentences live in
    /// the app's one reason table (`CallableServerErrorText.reasonMessageKeys`, pinned to the
    /// server's list by `CallableRefusalReasonParityTests`); one sentence per reason.
    static let teenRefusalReasons: Set<String> = [
        "adult_year_month_invalid",
        "age_group_invalid",
        "member_is_child",
        "member_not_teen",
        // The child correction ("Set as an adult" / "Set as a teen" for a child) sent for a
        // member who is not a child any more.
        "member_not_child",
        "teen_clear_reason_required",
        teenClearEvidenceRequiredReason,
        familyTooNewForTeenClearReason,
        // SRS L126 (owner 2026-12-23): the two refusals the approval and the mark can get
        // since the second Captain: the caller is not an adult; the member is a Captain.
        "manager_not_adult",
        "member_is_captain",
    ]

    /// The sentence key for a teen refusal; nil for any other error (the callers' by-code
    /// sentences apply).
    static func teenRefusalMessageKey(_ error: Error) -> String? {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain,
              let reason = CallableServerErrorText.reason(of: error),
              teenRefusalReasons.contains(reason) else { return nil }
        return CallableServerErrorText.reasonMessageKeys[reason]
    }

    static func isMissingExplicitChildDeclaration(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain,
              FunctionsErrorCode(rawValue: nsError.code) == .failedPrecondition else {
            return false
        }
        let message = (nsError.userInfo[NSLocalizedDescriptionKey] as? String ?? "").lowercased()
        return message.contains("explicitly declare")
    }
}

// MARK: - Membership-loss recovery

/// Every membership-scoped callable — `removeFamilyMember`, `setFamilyMemberChildStatus`,
/// `requestChildDataDeletion`, `getParentalConsentStatus` — answers `not-found`
/// ("Member not found") when the target is no longer in the family.
///
/// That is not a failure the manager can act on: it means the roster on screen is stale
/// (the member was already removed, here or on another device). Treat it as a signal to
/// reconcile locally, never as a raw alert.
enum FamilyMembershipRecoveryPolicy {
    static func isAlreadyRemoved(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain else { return false }
        return FunctionsErrorCode(rawValue: nsError.code) == .notFound
    }
}

// MARK: - Consent history (FR-29)

/// Lifecycle event types returned by `getParentalConsentStatus`. Raw values match
/// `CHILD_CONSENT_EVENT_TYPES` (`childAccountCore.ts`).
enum ParentalConsentEventType: String, Sendable {
    case declared = "AUDIT_CHILD_REGISTRATION_DECLARED"
    case granted = "AUDIT_PARENTAL_CONSENT_GRANTED"
    case corrected = "AUDIT_PARENTAL_CONSENT_CORRECTED"
    case revoked = "AUDIT_PARENTAL_CONSENT_REVOKED"

    var localizedTitle: String {
        switch self {
        case .declared: return "family.child.consent_event.declared".localized
        case .granted: return "family.child.consent_event.granted".localized
        case .corrected: return "family.child.consent_event.corrected".localized
        case .revoked: return "family.child.consent_event.revoked".localized
        }
    }
}

/// One curated consent row. The callable already strips everything uid-bearing or
/// PII-bearing; this mirror keeps only what the parent-facing surface renders.
struct ParentalConsentRecord: Identifiable, Equatable, Sendable {
    let id: String
    let eventType: ParentalConsentEventType?
    let rawEventType: String
    let createdAt: Date?
    let correctionReason: String?
    let guardianAffirmed: Bool?
    let expectedAgeOutYearMonth: Int?

    var localizedTitle: String {
        eventType?.localizedTitle ?? "family.child.consent_event.unknown".localized
    }

    /// Only the enumerated correction reasons are surfaced; unknown server slugs are
    /// dropped rather than shown untranslated.
    var localizedCorrectionReason: String? { localizedCorrectionReason(ageLine: nil) }

    /// SRS L110: on the parent's review, with the child's age line when it is known.
    func localizedCorrectionReason(ageLine: Int?) -> String? {
        ChildStatusCorrectionReason(rawValue: correctionReason ?? "")?.localizedTitle(ageLine: ageLine)
    }
}

/// Parsed `getParentalConsentStatus` response.
struct ParentalConsentStatus: Equatable, Sendable {
    var records: [ParentalConsentRecord]
    /// F-21 (FR-103): where the child's scope record stands. nil when the server sent no
    /// status, one this build does not know, or a `live` status without a usable vector —
    /// the screen then shows the "can't be loaded" line rather than guessing.
    var scopeStatus: ConsentScopeStatus? = nil
    /// The recorded state per scope, keyed by raw scope id. Filled only when
    /// `scopeStatus` is `live`; unknown ids and malformed entries are dropped.
    var currentScopes: [String: ConsentScopeGrantState] = [:]

    /// Tolerant parser: an unexpected shape yields an empty history rather than an
    /// error, because consent history is a SHOULD (FR-29) layered on the MUST surface.
    static func parse(_ data: Any?) -> ParentalConsentStatus {
        guard let dict = data as? [String: Any] else {
            return ParentalConsentStatus(records: [])
        }
        let scopes = parseScopeRecord(dict)
        guard let rows = dict["records"] as? [[String: Any]] else {
            return ParentalConsentStatus(
                records: [],
                scopeStatus: scopes.status,
                currentScopes: scopes.currentScopes
            )
        }
        let records = rows.enumerated().compactMap { index, row -> ParentalConsentRecord? in
            guard let rawEventType = row["eventType"] as? String, !rawEventType.isEmpty else {
                return nil
            }
            let millis = (row["createdAtMillis"] as? NSNumber)?.doubleValue
            return ParentalConsentRecord(
                id: "\(index)-\(rawEventType)-\(millis.map { String($0) } ?? "nil")",
                eventType: ParentalConsentEventType(rawValue: rawEventType),
                rawEventType: rawEventType,
                createdAt: millis.map { Date(timeIntervalSince1970: $0 / 1000) },
                correctionReason: row["reason"] as? String,
                guardianAffirmed: row["guardianAffirmed"] as? Bool,
                expectedAgeOutYearMonth: (row["expectedAgeOutYearMonth"] as? NSNumber)?.intValue
            )
        }
        return ParentalConsentStatus(
            records: records,
            scopeStatus: scopes.status,
            currentScopes: scopes.currentScopes
        )
    }

    /// `scopeStatus` + `currentScopes`. A live record must carry a granted core (the
    /// server never commits one without it); anything less parses as unavailable.
    private static func parseScopeRecord(
        _ dict: [String: Any]
    ) -> (status: ConsentScopeStatus?, currentScopes: [String: ConsentScopeGrantState]) {
        guard let raw = dict["scopeStatus"] as? String,
              let status = ConsentScopeStatus(rawValue: raw) else {
            return (nil, [:])
        }
        guard status == .live else { return (status, [:]) }
        guard let rawScopes = dict["currentScopes"] as? [String: Any] else { return (nil, [:]) }
        var currentScopes: [String: ConsentScopeGrantState] = [:]
        for scope in ConsentScopeId.allCases {
            guard let entry = rawScopes[scope.rawValue] as? [String: Any],
                  let rawState = entry["state"] as? String,
                  let state = ConsentScopeGrantState(rawValue: rawState) else { continue }
            currentScopes[scope.rawValue] = state
        }
        guard currentScopes[ConsentScopeId.core.rawValue] == .granted else { return (nil, [:]) }
        return (.live, currentScopes)
    }
}

// MARK: - FR-61: live parental review inventory

/// One trip the child participated in, as the server summarized it. Enumerated
/// positionally in the view (the server response carries no per-trip id on purpose).
struct ChildInventoryTripSummary: Equatable, Sendable {
    var tripName: String?
    var status: String?
    var createdAt: Date?
    var endedAt: Date?
    var authoredEventCountsByKind: [String: Int]
    var attributedEventCount: Int
    var anyLocationPayload: Bool
}

/// FR-61: the server-assembled inventory of everything held for one child.
/// Tolerant parser in the `ParentalConsentStatus.parse` style: a malformed section
/// degrades to its empty default; only a missing top-level shape yields nil
/// (renders the "unavailable" row, never blocks the review surface).
struct ChildDataInventory: Equatable, Sendable {
    struct Profile: Equatable, Sendable {
        var userName: String?
        var avatarId: String?
        /// The badge shown with the avatar; nil when the child picked none.
        var equippedBadgeId: String?
        /// The ring, the avatar color and the license style; nil when the child picked none.
        var equippedRingId: String?
        var equippedAvatarVariantId: String?
        var equippedLicenseCosmeticId: String?
        var ageOutYearMonth: Int?
        /// SRS L110: the saved home state or province (a region id, or "other"); nil when
        /// the server holds none.
        var homeRegionId: String?
        var createdAt: Date?
        var lastDateLoggedIn: Date?

        /// The badge's name in the app's language, or its stored id when this build does not know it.
        var badgeName: String? {
            equippedBadgeId.map { UserBadgeCatalog.definition(byId: $0)?.localizedName ?? $0 }
        }

        var ringName: String? {
            equippedRingId.map { AvatarRingCatalog.definition(byId: $0)?.localizedName ?? $0 }
        }

        var avatarVariantName: String? {
            equippedAvatarVariantId.map { AvatarVariantCatalog.definition(byId: $0)?.localizedName ?? $0 }
        }

        var licenseStyleName: String? {
            equippedLicenseCosmeticId.map { id in
                LicenseCosmetic.catalog.first { $0.id == id }?.localizedName ?? id
            }
        }

        struct PickRow: Equatable, Sendable, Identifiable {
            let labelKey: String
            let value: String
            var id: String { labelKey }
        }

        /// What the child picked to show on their profile, for the screen and the export.
        var pickRows: [PickRow] {
            let picks: [(String, String?)] = [
                ("family.child.inventory.badge", badgeName),
                ("family.child.inventory.ring", ringName),
                ("family.child.inventory.avatar_variant", avatarVariantName),
                ("family.child.inventory.license_style", licenseStyleName),
            ]
            return picks.compactMap { key, value in value.map { PickRow(labelKey: key, value: $0) } }
        }
    }

    struct PrivateData: Equatable, Sendable {
        var hasEmail = false
        var hasPhoneNumber = false
        var pushTokenPresent = false
        var guardianshipGrantedAt: Date?
        var guardianshipEndedAt: Date?
        var guardianshipEndedReason: String?
    }

    struct SearchIndexes: Equatable, Sendable {
        var usernameIndexed = false
        var emailIndexed = false
        // N3 (owner 2026-11-18): no phone lookup index exists, so none is reported.
        var anyIndexed: Bool { usernameIndexed || emailIndexed }
    }

    struct Gameplay: Equatable, Sendable {
        var sessionCount = 0
        var truncated = false
        var trips: [ChildInventoryTripSummary] = []
        var authoredEventTotal = 0
        var attributedEventTotal = 0
        var anyLocationPayloadExists = false
        var tripInvitesSent = 0
        var tripInvitesReceived = 0
        var shareCodesCreated = 0
        var pendingNotifyBufferCount = 0
    }

    var accountExists: Bool
    var viaGuardianship: Bool
    var generatedAt: Date?
    var profile: Profile?
    var privateData: PrivateData?
    var searchIndexes: SearchIndexes?
    var friendEdgeCount = 0
    var membershipPresent = false
    var membershipRole: String?
    var totalXp: Int?
    var level: Int?
    var xpGrantCount = 0
    var achievementCount = 0
    var statsTotals: [String: Int] = [:]
    var rateLimitCounterCount = 0
    var gameplay: Gameplay?
    var revenueCatConfigured = false

    private static func date(fromMillis value: Any?) -> Date? {
        guard let millis = (value as? NSNumber)?.doubleValue else { return nil }
        return Date(timeIntervalSince1970: millis / 1000)
    }

    private static func int(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }

    static func parse(_ data: Any?) -> ChildDataInventory? {
        guard let dict = data as? [String: Any],
              let sections = dict["sections"] as? [String: Any] else {
            return nil
        }

        var inventory = ChildDataInventory(
            accountExists: dict["accountExists"] as? Bool ?? false,
            viaGuardianship: dict["viaGuardianship"] as? Bool ?? false,
            generatedAt: date(fromMillis: dict["generatedAtMillis"])
        )

        if let profile = sections["user_profile"] as? [String: Any],
           profile["present"] as? Bool == true {
            inventory.profile = Profile(
                userName: profile["userName"] as? String,
                avatarId: profile["avatarId"] as? String,
                equippedBadgeId: profile["equippedBadgeId"] as? String,
                equippedRingId: profile["equippedRingId"] as? String,
                equippedAvatarVariantId: profile["equippedAvatarVariantId"] as? String,
                equippedLicenseCosmeticId: profile["equippedLicenseCosmeticId"] as? String,
                ageOutYearMonth: int(profile["ageOutYearMonth"]),
                // The server returns the profile field under its own name.
                homeRegionId: profile[HomeRegion.profileFieldKey] as? String,
                createdAt: date(fromMillis: profile["createdAtMillis"]),
                lastDateLoggedIn: date(fromMillis: profile["lastDateLoggedInMillis"])
            )
        }

        if let priv = sections["private_subcollection"] as? [String: Any],
           priv["present"] as? Bool == true {
            var privateData = PrivateData(
                pushTokenPresent: priv["pushTokenPresent"] as? Bool ?? false
            )
            if let contact = priv["contact"] as? [String: Any] {
                privateData.hasEmail = contact["hasEmail"] as? Bool ?? false
                privateData.hasPhoneNumber = contact["hasPhoneNumber"] as? Bool ?? false
            }
            if let guardianship = priv["guardianship"] as? [String: Any] {
                privateData.guardianshipGrantedAt = date(fromMillis: guardianship["grantedAtMillis"])
                privateData.guardianshipEndedAt = date(fromMillis: guardianship["endedAtMillis"])
                privateData.guardianshipEndedReason = guardianship["endedReason"] as? String
            }
            inventory.privateData = privateData
        }

        if let search = sections["search_indexes"] as? [String: Any] {
            inventory.searchIndexes = SearchIndexes(
                usernameIndexed: search["usernameIndexed"] as? Bool ?? false,
                emailIndexed: search["emailIndexed"] as? Bool ?? false
            )
        }

        if let friends = sections["friend_edges"] as? [String: Any] {
            inventory.friendEdgeCount = int(friends["edgeCount"]) ?? 0
        }

        if let membership = sections["family_membership"] as? [String: Any] {
            inventory.membershipPresent = membership["present"] as? Bool ?? false
            inventory.membershipRole = membership["role"] as? String
        }

        if let progression = sections["progression"] as? [String: Any] {
            inventory.totalXp = int(progression["totalXp"])
            inventory.level = int(progression["level"])
            inventory.xpGrantCount = int(progression["xpGrantCount"]) ?? 0
        }

        if let achievements = sections["achievements"] as? [String: Any] {
            inventory.achievementCount = int(achievements["unlockedCount"]) ?? 0
        }

        if let stats = sections["public_lifetime_stats"] as? [String: Any],
           let totals = stats["totals"] as? [String: Any] {
            inventory.statsTotals = totals.compactMapValues { int($0) }
        }

        if let rateLimits = sections["invite_rate_limits"] as? [String: Any] {
            inventory.rateLimitCounterCount = int(rateLimits["counterCount"]) ?? 0
        }

        if let gameplay = sections["gameplay_residue"] as? [String: Any] {
            var section = Gameplay(
                sessionCount: int(gameplay["sessionCount"]) ?? 0,
                truncated: gameplay["truncated"] as? Bool ?? false,
                authoredEventTotal: int(gameplay["authoredEventTotal"]) ?? 0,
                attributedEventTotal: int(gameplay["attributedEventTotal"]) ?? 0,
                anyLocationPayloadExists: gameplay["anyLocationPayloadExists"] as? Bool ?? false,
                tripInvitesSent: int(gameplay["tripInvitesSent"]) ?? 0,
                tripInvitesReceived: int(gameplay["tripInvitesReceived"]) ?? 0,
                shareCodesCreated: int(gameplay["shareCodesCreated"]) ?? 0,
                pendingNotifyBufferCount: int(gameplay["pendingNotifyBufferCount"]) ?? 0
            )
            let rows = gameplay["trips"] as? [[String: Any]] ?? []
            section.trips = rows.map { row in
                ChildInventoryTripSummary(
                    tripName: row["tripName"] as? String,
                    status: row["status"] as? String,
                    createdAt: date(fromMillis: row["createdAtMillis"]),
                    endedAt: date(fromMillis: row["endedAtMillis"]),
                    authoredEventCountsByKind:
                        (row["authoredEventCountsByKind"] as? [String: Any])?
                            .compactMapValues { int($0) } ?? [:],
                    attributedEventCount: int(row["attributedEventCount"]) ?? 0,
                    anyLocationPayload: row["anyLocationPayload"] as? Bool ?? false
                )
            }
            inventory.gameplay = section
        }

        if let revenueCat = sections["revenuecat_vendor"] as? [String: Any] {
            inventory.revenueCatConfigured = revenueCat["configured"] as? Bool ?? false
        }

        return inventory
    }
}

/// FR-61 ex-member entry point: one child this account is the recorded guardian for.
struct GuardedChildSummary: Equatable, Sendable, Identifiable {
    let childUserId: String
    let familyId: String
    let childUserName: String?
    let accountExists: Bool
    let grantedAt: Date?
    let endedAt: Date?
    let endedReason: String?

    var id: String { childUserId }

    static func parseList(_ data: Any?) -> [GuardedChildSummary] {
        guard let dict = data as? [String: Any],
              let rows = dict["children"] as? [[String: Any]] else {
            return []
        }
        return rows.compactMap { row in
            guard let childUserId = row["childUserId"] as? String, !childUserId.isEmpty,
                  let familyId = row["familyId"] as? String else {
                return nil
            }
            func date(_ value: Any?) -> Date? {
                guard let millis = (value as? NSNumber)?.doubleValue else { return nil }
                return Date(timeIntervalSince1970: millis / 1000)
            }
            return GuardedChildSummary(
                childUserId: childUserId,
                familyId: familyId,
                childUserName: row["childUserName"] as? String,
                accountExists: row["accountExists"] as? Bool ?? false,
                grantedAt: date(row["grantedAtMillis"]),
                endedAt: date(row["endedAtMillis"]),
                endedReason: row["endedReason"] as? String
            )
        }
    }
}

// MARK: - Manage-control gating (FR-2/FR-20/FR-30)

/// Mirrors the server's target rules so a disabled control is never a surprise:
/// managers only, never yourself, never the creator.
enum FamilyChildManagePolicy {
    static func canManageChildStatus(
        isCaptainOrCreator: Bool,
        currentUserId: String?,
        memberUserId: String,
        familyCreatorId: String?,
        memberRole: FamilyMember.FamilyRole
    ) -> Bool {
        guard isCaptainOrCreator else { return false }
        guard let currentUserId, !currentUserId.isEmpty else { return false }
        guard memberUserId != currentUserId else { return false }
        guard memberUserId != familyCreatorId else { return false }
        // SRS L126 (2026-12-23): a Captain is an adult by the creator's word; the server
        // refuses a child or teen mark on one (`member_is_captain`). The role comes back first.
        return memberRole != .creator && memberRole != .captain
    }
}

/// Mirrors the server's `canRemoveFamilyMember` (functions/src/familyMemberRemovalPolicy.ts)
/// so the Remove control appears exactly where the callable would allow it: creators remove
/// anyone, captains remove non-captains. One server cell is deliberately NOT surfaced:
/// self-removal (Leave Family is its own surface). A captain removing the creator was
/// allowed by the server until SRS L126 (2026-12-23) and never offered here; the server now
/// refuses it too.
enum FamilyMemberRemovalPolicy {
    static func canRemove(
        actorIsCreator: Bool,
        actorIsCaptainOrCreator: Bool,
        currentUserId: String?,
        memberUserId: String,
        familyCreatorId: String?,
        memberRole: FamilyMember.FamilyRole
    ) -> Bool {
        guard actorIsCreator || actorIsCaptainOrCreator else { return false }
        guard let currentUserId, !currentUserId.isEmpty else { return false }
        guard memberUserId != currentUserId else { return false }
        if actorIsCreator { return true }
        guard memberUserId != familyCreatorId else { return false }
        return memberRole != .creator && memberRole != .captain
    }
}
