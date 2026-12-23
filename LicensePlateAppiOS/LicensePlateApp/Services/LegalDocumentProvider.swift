//
//  LegalDocumentProvider.swift
//  LicensePlateApp
//
//  SRS L133 — the Privacy Policy, the Terms of Service and the Safe Driving text can be
//  replaced by a newer document published in Remote Config, without a new build.
//
//  The text compiled into the app stays the fallback: a published document is shown only
//  when it is newer than the compiled text and complete in all three languages. Remote
//  Config keeps the last activated value on the device, so a document fetched once is
//  shown offline too. (The retention text is section 9 of the Privacy Policy and travels
//  with that document.)
//

import Foundation

/// The three customer texts a published document can replace.
enum LegalDocumentKind: String, CaseIterable {
    case privacyPolicy
    case termsOfService
    case safeDriving

    var remoteConfigKey: RemoteConfigService.Key {
        switch self {
        case .privacyPolicy: return .legalPrivacyPolicyV1
        case .termsOfService: return .legalTermsOfServiceV1
        case .safeDriving: return .legalSafeDrivingV1
        }
    }

    /// The day the text compiled into this build last changed. For the two policies this is
    /// the server's `CONSENT_POLICY_VERSIONS` label (`legalDocumentVersions.test.ts` holds
    /// the two together); the Safe Driving text has no server label.
    var compiledVersion: String {
        switch self {
        case .privacyPolicy: return "2026-12-23"
        case .termsOfService: return "2026-12-20"
        case .safeDriving: return "2026-12-03"
        }
    }

    /// The name the server stores this policy's date under at consent
    /// (`CONSENT_POLICY_VERSIONS`). `nil`: no part of the consent record.
    var consentRecordKey: String? {
        switch self {
        case .privacyPolicy: return "privacyPolicy"
        case .termsOfService: return "termsOfService"
        case .safeDriving: return nil
        }
    }

    /// The places other screens jump to. A published document must carry every one of
    /// them, in every language, or it is not used.
    var requiredAnchors: [String] {
        switch self {
        case .privacyPolicy:
            return [LegalDocumentAnchor.privacyChildren]
                + ConsentScopePolicyAnchor.allCases.map(\.rawValue)
        case .termsOfService:
            return [LegalDocumentAnchor.termsEligibility]
        case .safeDriving:
            return []
        }
    }

    /// The two policies show a "Last updated" line under the title.
    var showsLastUpdated: Bool {
        self != .safeDriving
    }
}

/// Anchors a published document uses for the two sections the consent block opens by
/// title in the compiled text (Privacy Policy section 12, Terms section 2).
enum LegalDocumentAnchor {
    static let privacyChildren = "children"
    static let termsEligibility = "eligibility"
}

struct LegalDocumentSection: Decodable, Equatable, Identifiable {
    let id: String
    /// A jump target (`LegalDocumentKind.requiredAnchors`); most sections have none.
    let anchor: String?
    let title: String
    let body: String
    /// Shown as a bullet list under the body (the Safe Driving text has one).
    let bullets: [String]

    /// What `ScrollViewReader` scrolls to.
    var scrollId: String { anchor ?? id }

    /// The body with its bullets as "• " lines, for the two policies' plain paragraphs.
    var bodyWithBullets: String {
        ([body].filter { !$0.isEmpty } + bullets.map { "• " + $0 }).joined(separator: "\n")
    }

    private enum CodingKeys: String, CodingKey {
        case id, anchor, title, body, bullets
    }

    init(id: String, anchor: String? = nil, title: String = "", body: String = "", bullets: [String] = []) {
        self.id = id
        self.anchor = anchor
        self.title = title
        self.body = body
        self.bullets = bullets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        anchor = try container.decodeIfPresent(String.self, forKey: .anchor)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        bullets = try container.decodeIfPresent([String].self, forKey: .bullets) ?? []
    }
}

/// One language of a document.
struct LegalDocumentText: Decodable, Equatable {
    /// The whole line as shown, for example "Last updated: December 30, 2026".
    let lastUpdated: String?
    let sections: [LegalDocumentSection]
}

struct LegalDocument: Decodable, Equatable {
    /// The day this text was published, `YYYY-MM-DD`. One change a day at most (owner
    /// 2026-12-23), so the date names the text.
    let version: String
    /// The oldest version a consent may rest on. READ AND KEPT, NOT ACTED ON: the app
    /// work is after release (SRS L133).
    let minimumConsentVersion: String?
    /// The owner's switch that a new consent is needed. READ AND KEPT, NOT ACTED ON: the
    /// app work is after release (SRS L133).
    let reconsentRequired: Bool?
    /// Keyed "en", "es", "fr".
    let languages: [String: LegalDocumentText]
}

/// Decides whether a published document may replace the compiled text. Pure.
enum LegalDocumentPolicy {
    static let requiredLanguages = ["en", "es", "fr"]

    /// The document to show, or `nil` to keep the compiled text. A document that fails any
    /// check is dropped whole: half a policy is never shown.
    static func accepted(json: String, kind: LegalDocumentKind) -> LegalDocument? {
        guard !json.isEmpty,
              let data = json.data(using: .utf8),
              let document = try? JSONDecoder().decode(LegalDocument.self, from: data) else {
            return nil
        }
        // Plain dates compare as text. Only a text newer than the compiled one replaces it,
        // so a build that carries a newer policy is never set back by an old document.
        guard isPlainDate(document.version), document.version > kind.compiledVersion else {
            return nil
        }
        if let minimum = document.minimumConsentVersion {
            guard isPlainDate(minimum), minimum <= document.version else { return nil }
        }
        for language in requiredLanguages {
            guard let text = document.languages[language], isComplete(text, kind: kind) else {
                return nil
            }
        }
        return document
    }

    static func isComplete(_ text: LegalDocumentText, kind: LegalDocumentKind) -> Bool {
        guard !text.sections.isEmpty else { return false }
        if kind.showsLastUpdated, isBlank(text.lastUpdated ?? "") { return false }
        var scrollIds = Set<String>()
        for section in text.sections {
            guard !isBlank(section.id), scrollIds.insert(section.scrollId).inserted else {
                return false
            }
            let hasText = !isBlank(section.title) || !isBlank(section.body)
                || section.bullets.contains { !isBlank($0) }
            guard hasText, !section.bullets.contains(where: isBlank) else { return false }
        }
        let anchors = Set(text.sections.compactMap(\.anchor))
        return kind.requiredAnchors.allSatisfy(anchors.contains)
    }

    /// `YYYY-MM-DD` and a real day.
    static func isPlainDate(_ value: String) -> Bool {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard value.utf8.count == 10, parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return false
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components) else { return false }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        return back.year == year && back.month == month && back.day == day
    }

    /// "es-419", "fr-CA", "fr_CA" … → "es", "fr"; anything else is "en".
    static func languageKey(forLocalization localization: String?) -> String {
        let base = localization?
            .lowercased()
            .split(whereSeparator: { $0 == "-" || $0 == "_" })
            .first
            .map(String.init) ?? ""
        return requiredLanguages.contains(base) ? base : "en"
    }

    private static func isBlank(_ value: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Holds the published documents `RemoteConfigService` hands over (the last activated
/// values at launch, then again after each fetch) and answers what to show.
final class LegalDocumentProvider: @unchecked Sendable {
    static let shared = LegalDocumentProvider()

    private let lock = NSLock()
    private var documents: [LegalDocumentKind: LegalDocument] = [:]

    init() {}

    /// Replaces what is held for `kind`. An empty or refused value puts the compiled text back.
    func refresh(kind: LegalDocumentKind, json: String) {
        let document = LegalDocumentPolicy.accepted(json: json, kind: kind)
        lock.lock()
        documents[kind] = document
        lock.unlock()
    }

    /// The published document in use, or `nil` when the compiled text is shown.
    func document(for kind: LegalDocumentKind) -> LegalDocument? {
        lock.lock()
        defer { lock.unlock() }
        return documents[kind]
    }

    /// The published text in the app's language, or `nil` when the compiled text is shown.
    func text(
        for kind: LegalDocumentKind,
        localization: String? = LocalizationHelper.runningLocalization
    ) -> LegalDocumentText? {
        document(for: kind)?.languages[LegalDocumentPolicy.languageKey(forLocalization: localization)]
    }

    /// The date of the text this device shows for `kind` right now.
    func shownVersion(for kind: LegalDocumentKind) -> String {
        document(for: kind)?.version ?? kind.compiledVersion
    }

    /// The policy dates sent with a parent's consent, so the record names the text the
    /// adult could read on this device (`shownPolicyVersions`, read by the server).
    var shownPolicyVersions: [String: String] {
        var versions: [String: String] = [:]
        for kind in LegalDocumentKind.allCases {
            guard let key = kind.consentRecordKey else { continue }
            versions[key] = shownVersion(for: kind)
        }
        return versions
    }

    /// Kept for the after-release work (SRS L133); nothing reads these yet.
    func reconsentRequired(for kind: LegalDocumentKind) -> Bool {
        document(for: kind)?.reconsentRequired ?? false
    }

    func minimumConsentVersion(for kind: LegalDocumentKind) -> String? {
        document(for: kind)?.minimumConsentVersion
    }
}
