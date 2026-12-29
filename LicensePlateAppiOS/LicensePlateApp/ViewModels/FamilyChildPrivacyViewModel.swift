//
//  FamilyChildPrivacyViewModel.swift
//  LicensePlateApp
//
//  COPPA F-8 (FR-29 → FR-61): state for the "Child privacy" review surface.
//
//  FR-61 supersedes FR-29's static category list: the held-data section renders the
//  LIVE inventory from the guardianship-gated `getChildDataInventory` callable, with a
//  share-sheet export. Consent history stays the second half. Either load failing
//  degrades to an explanatory row — the parent's review right is never blocked on the
//  other half.
//
//  F-21 (FR-103): the same consent-status call also says what a parent agreed to; the
//  read-only scope section is derived from it here (`scopeSection`).
//

import Foundation
import Combine

@MainActor
final class FamilyChildPrivacyViewModel: ObservableObject {
    enum HistoryState: Equatable {
        case idle
        case loading
        /// The whole response: the history rows and the scope record.
        case loaded(ParentalConsentStatus)
        case unavailable
    }

    enum InventoryState: Equatable {
        case idle
        case loading
        case loaded(ChildDataInventory)
        case unavailable
    }

    @Published private(set) var historyState: HistoryState = .idle
    @Published private(set) var inventoryState: InventoryState = .idle
    /// FR-61 export: a real temp FILE (so the share sheet shows a sensible default
    /// name) written once both halves settle; nil until the inventory loads.
    @Published private(set) var exportFileURL: URL?

    private let loadConsentHistory: (String) async throws -> ParentalConsentStatus
    private let loadInventory: (String) async throws -> ChildDataInventory?

    init(
        loadConsentHistory: @escaping (String) async throws -> ParentalConsentStatus,
        loadInventory: @escaping (String) async throws -> ChildDataInventory?
    ) {
        self.loadConsentHistory = loadConsentHistory
        self.loadInventory = loadInventory
    }

    func load(childUserId: String, displayName: String) async {
        guard historyState == .idle, inventoryState == .idle else { return }
        historyState = .loading
        inventoryState = .loading

        async let history: Void = loadHistory(childUserId: childUserId)
        async let inventory: Void = loadLiveInventory(childUserId: childUserId)
        _ = await (history, inventory)

        buildExportFile(displayName: displayName)
    }

    /// Owner finding 2026-08-29: a process-level callable wedge (Bug B class) shows as
    /// "unavailable" with reinstall as the only visible way out — give the row a real
    /// retry instead. Resets both halves and reloads.
    func retry(childUserId: String, displayName: String) async {
        historyState = .idle
        inventoryState = .idle
        exportFileURL = nil
        await load(childUserId: childUserId, displayName: displayName)
    }

    private func loadHistory(childUserId: String) async {
        do {
            let status = try await loadConsentHistory(childUserId)
            historyState = .loaded(status)
        } catch {
            historyState = .unavailable
        }
    }

    private func loadLiveInventory(childUserId: String) async {
        do {
            if let inventory = try await loadInventory(childUserId) {
                inventoryState = .loaded(inventory)
            } else {
                inventoryState = .unavailable
            }
        } catch {
            inventoryState = .unavailable
        }
    }

    /// Newest first — the current consent state is what a parent looks for.
    var recordsNewestFirst: [ParentalConsentRecord] {
        guard case .loaded(let status) = historyState else { return [] }
        return status.records.sorted { lhs, rhs in
            (lhs.createdAt ?? .distantPast) > (rhs.createdAt ?? .distantPast)
        }
    }

    /// F-21: the "What a parent agreed to" section. nil while the status call is in
    /// flight; a failed call gives the unavailable line.
    var scopeSection: ChildConsentScopeSection? {
        switch historyState {
        case .idle, .loading:
            return nil
        case .unavailable:
            return ChildConsentScopeSection(status: nil, currentScopes: [:])
        case .loaded(let status):
            return ChildConsentScopeSection(
                status: status.scopeStatus,
                currentScopes: status.currentScopes
            )
        }
    }

    var loadedInventory: ChildDataInventory? {
        guard case .loaded(let inventory) = inventoryState else { return nil }
        return inventory
    }

    /// SRS L110: the child's age line from the home place the inventory carries; `nil` while
    /// it loads, when it failed, or when no place is saved, and the texts name both numbers.
    var childAgeLine: Int? {
        AgeLinePolicy.ageLine(forSavedHomeRegionId: loadedInventory?.profile?.homeRegionId)
    }

    /// FR-61 export: available once the inventory loaded and the status call settled
    /// (parent-initiated share, so FR-79's child share-gating does not apply).
    func exportText(childDisplayName: String) -> String? {
        guard let inventory = loadedInventory, scopeSection != nil else { return nil }
        return ChildDataInventoryExportBuilder.text(
            childDisplayName: childDisplayName,
            inventory: inventory,
            scopeSection: scopeSection,
            consentRecords: recordsNewestFirst
        )
    }

    /// Owner finding 2026-08-29: the share sheet should carry a default file name.
    /// Writes the export as a named .txt in the temp directory; a write failure just
    /// leaves `exportFileURL` nil and the toolbar falls back to sharing raw text.
    private func buildExportFile(displayName: String) {
        guard let text = exportText(childDisplayName: displayName) else {
            exportFileURL = nil
            return
        }
        let fileName = ChildDataInventoryExportBuilder.exportFileName(
            childDisplayName: displayName
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportFileURL = url
        } catch {
            exportFileURL = nil
        }
    }
}

/// F-21 (FR-103): what the Child privacy screen shows under "What a parent agreed to".
/// Read-only: the cards are `ConsentScopeCardPolicy`'s manage mode, so nothing here can
/// offer a change.
struct ChildConsentScopeSection: Equatable {
    /// nil when the status could not be loaded or was not understood.
    let status: ConsentScopeStatus?
    /// Raw scope id → recorded state; only meaningful when `status` is `live`.
    let currentScopes: [String: ConsentScopeGrantState]

    /// The card mode for `ConsentScopeCardList`; nil when unavailable.
    var mode: ConsentScopeCardPolicy.Mode? {
        status.map { .manage(status: $0, currentScopes: currentScopes) }
    }

    /// Non-empty only when the record is live.
    var cards: [ConsentScopeCardModel] {
        mode.map { ConsentScopeCardPolicy.cards(mode: $0) } ?? []
    }

    /// The footer when live; otherwise the line shown in place of the cards.
    var lineKey: String {
        status.map { ConsentScopeCardPolicy.statusLineKey(for: $0) }
            ?? ConsentScopeCardPolicy.manageUnavailableKey
    }
}

/// Pure, testable builder for the readable export. Every label goes through the same
/// localization keys the screen renders, so the shared file can never say something the
/// parent did not see.
enum ChildDataInventoryExportBuilder {
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static func line(_ key: String, _ value: String) -> String {
        "\(key.localized): \(value)"
    }

    /// Localized default file name for the share sheet ("<name> privacy summary.txt"),
    /// with path-hostile characters stripped from the display name.
    static func exportFileName(childDisplayName: String) -> String {
        let safeName = childDisplayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return "family.child.inventory.export_filename".localized(safeName)
    }

    private static func yesNo(_ value: Bool) -> String {
        (value ? "family.child.inventory.value_yes" : "family.child.inventory.value_no").localized
    }

    static func text(
        childDisplayName: String,
        inventory: ChildDataInventory,
        scopeSection: ChildConsentScopeSection?,
        consentRecords: [ParentalConsentRecord]
    ) -> String {
        var lines: [String] = []
        lines.append("family.child.inventory.export_title".localized(childDisplayName))
        if let generatedAt = inventory.generatedAt {
            lines.append(line("family.child.inventory.generated_at", dateFormatter.string(from: generatedAt)))
        }
        lines.append("")

        if let profile = inventory.profile {
            lines.append("family.child.inventory.profile_title".localized)
            lines.append(line("family.child.inventory.username", profile.userName ?? "—"))
            lines.append(line("family.child.inventory.avatar", profile.avatarId ?? "—"))
            if let badgeName = profile.badgeName {
                lines.append(line("family.child.inventory.badge", badgeName))
            }
            if let ageOut = profile.ageOutYearMonth {
                let label = AgeLinePolicy.memberText(
                    "family.child.inventory.age_out",
                    notKnownKey: "family.child.inventory.age_out.not_known",
                    ageLine: AgeLinePolicy.ageLine(forSavedHomeRegionId: profile.homeRegionId)
                )
                lines.append("\(label): \(ageOut)")
            }
            if let homeRegionId = profile.homeRegionId {
                lines.append(
                    line("family.child.inventory.home_region", HomeRegion.displayName(forId: homeRegionId))
                )
            }
            lines.append("")
        }

        lines.append("family.child.inventory.identifiers_title".localized)
        let privateData = inventory.privateData ?? ChildDataInventory.PrivateData()
        lines.append(line("family.child.inventory.has_email", yesNo(privateData.hasEmail)))
        lines.append(line("family.child.inventory.has_phone", yesNo(privateData.hasPhoneNumber)))
        lines.append(line("family.child.inventory.push_token", yesNo(privateData.pushTokenPresent)))
        lines.append(
            line(
                "family.child.inventory.searchable",
                yesNo(inventory.searchIndexes?.anyIndexed ?? false)
            )
        )
        lines.append("")

        lines.append("family.child.inventory.gameplay_title".localized)
        let gameplay = inventory.gameplay ?? ChildDataInventory.Gameplay()
        lines.append(line("family.child.inventory.trip_count", String(gameplay.sessionCount)))
        lines.append(line("family.child.inventory.event_count", String(gameplay.authoredEventTotal)))
        lines.append(
            line("family.child.inventory.location_payloads", yesNo(gameplay.anyLocationPayloadExists))
        )
        for trip in gameplay.trips {
            let name = trip.tripName ?? "family.child.inventory.unnamed_trip".localized
            let events = trip.authoredEventCountsByKind.values.reduce(0, +)
            lines.append("• \(name) — \("family.child.inventory.trip_events".localized(String(events)))")
        }
        if gameplay.truncated {
            lines.append("family.child.inventory.trips_truncated".localized)
        }
        lines.append("")

        lines.append("family.child.inventory.progress_title".localized)
        lines.append(line("family.child.inventory.total_xp", String(inventory.totalXp ?? 0)))
        lines.append(line("family.child.inventory.achievements", String(inventory.achievementCount)))
        lines.append(line("family.child.inventory.friend_links", String(inventory.friendEdgeCount)))
        lines.append("")

        lines.append("family.child.inventory.vendors_title".localized)
        lines.append("family.child.inventory.vendor_revenuecat".localized)
        lines.append("family.child.inventory.vendor_analytics".localized)
        lines.append("")

        // F-21: one "name: state" line per card when live, otherwise the status line.
        if let scopeSection {
            lines.append(ConsentScopeCardPolicy.manageTitleKey.localized)
            let cards = scopeSection.cards
            if cards.isEmpty {
                lines.append(scopeSection.lineKey.localized)
            } else {
                for card in cards {
                    lines.append(line(card.nameKey, card.stateKey.localized))
                }
            }
            lines.append("")
        }

        if !consentRecords.isEmpty {
            lines.append("family.child.privacy_consent_title".localized)
            for record in consentRecords {
                let date = record.createdAt.map { dateFormatter.string(from: $0) } ?? "—"
                lines.append("• \(record.localizedTitle) — \(date)")
            }
        }

        return lines.joined(separator: "\n")
    }
}
