//
//  TripSummaryView.swift
//  LicensePlateApp
//
//  Step 07 — Rich trip summary: progress, participant contributions, per-game summary, first discoveries.
//

import SwiftUI
import MapKit
import Photos
import UIKit

struct TripSummaryView: View {
    let summary: TripSummary
    let currentUserId: String?
    var shouldShowAd = false
    var onShare: ((UIImage) -> Void)?
    /// A child session's share: the card reached the photo library.
    var onCardSavedToPhotos: (() -> Void)?
    var onDismiss: (() -> Void)?

    @State private var participantDisplayNames: [String: String] = [:]
    @State private var showAllDiscoveryHighlights = false
    @State private var isPreparingShare = false
    /// F-35(d) (owner-ruled 2026-09-01): a child session's share tap saves the card
    /// to Photos instead of opening the share sheet — the child keeps the card, the
    /// session never leaves the app.
    @State private var showsChildShareSaved = false
    @State private var showsChildShareSaveFailed = false

    /// FR-101(a) (v4 F-61): the child-restriction signal for the route section's
    /// STRUCTURAL gate — same live projection the FR-75a resolver reads.
    @ObservedObject private var childPostures = ChildSessionPostureCoordinator.shared

    /// Discovery highlight rows stack the place name over "Found by" at accessibility text sizes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let dateFormatter = TripSummaryDateRangeFormatter.mediumDateFormatter()

    /// Collapsed row count for discovery highlights (expand via control below).
    private var discoveryHighlightsCollapsedLimit: Int { 20 }

    var body: some View {
        AppBackgroundView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    headerSection
                    statsSection
                    if shouldShowAd {
                        AdBannerView(surface: .tripSummary)
                    }
                    recapIncompleteBanner
                    if !summary.rankedParticipants.isEmpty {
                        participantsSection
                    }
                    if !summary.games.isEmpty {
                        gamesSection
                    }
                    if let projection = summary.discoveryProjection, !projection.targetSummaries.isEmpty {
                        firstDiscoveriesSection(projection: projection)
                    }
                    if !summary.xpRecapLines.isEmpty {
                        xpRecapSection
                    }
                    // FR-101(a) (v4 F-61): structurally gated, not data-presence
                    // gated — a child-restricted session renders no route section
                    // regardless of stored rows (rows recorded before an under-13
                    // answer, or on a device whose posture later flipped).
                    if TripRouteRecapPolicy.showsRouteSection(
                        locationMetadata: summary.locationMetadata,
                        isChildRestricted: childPostures.isLocationRestrictedForCurrentFlow
                    ) {
                        routeRecapSection
                    }
                }
                .padding()
            }
        }
        .navigationTitle(summary.tripName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onDismiss != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close".localized) {
                        FeedbackService.shared.buttonTap()
                        onDismiss?()
                    }
                    .foregroundStyle(Color.Theme.primaryBlue)
                }
            }
            if onShare != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        handleShareButtonTap()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(isPreparingShare)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityLabel("trip_summary.share.a11y_label".localized)
                    .accessibilityHint(
                        childPostures.suppressesUnmanagedExits
                            ? "trip_summary.share.child_save.a11y_hint".localized
                            : "trip_summary.share.a11y_hint".localized
                    )
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Trip summary".localized)
        // F-35(d), owner-ruled 2026-09-01: a child session's share saves the card to
        // Photos and never opens the share sheet (FR-100 owns what the card contains —
        // it is already PI-free; this owns where a child session can send it: nowhere
        // outside the device). The share sheet cannot be reliably restricted to
        // Save Image only — its exclusion list cannot name third-party extensions —
        // so the child path calls the Photos add-only API directly instead.
        .alert(
            "trip_summary.share.child_save.saved_title".localized,
            isPresented: $showsChildShareSaved
        ) {
            Button("OK".localized, role: .cancel) {}
        } message: {
            Text("trip_summary.share.child_save.saved_message".localized)
        }
        .alert(
            "trip_summary.share.child_save.failed_title".localized,
            isPresented: $showsChildShareSaveFailed
        ) {
            Button("OK".localized, role: .cancel) {}
        } message: {
            Text("trip_summary.share.child_save.failed_message".localized)
        }
        .task { await loadParticipantDisplayNames() }
    }

    private func handleShareButtonTap() {
        FeedbackService.shared.buttonTap()
        guard !childPostures.suppressesUnmanagedExits else {
            saveCardToPhotosForChildSession()
            return
        }
        shareTripSummary()
    }

    /// F-35(d): the child-session share path. Renders the SAME card the adult flow
    /// renders (`.export` identity strictness, no location) and writes it to the photo
    /// library with ADD-ONLY access — the app can save the card but read nothing back,
    /// and the session never leaves the app. Silent analytics-wise (FR-21: no event
    /// that fires only for child sessions).
    private func saveCardToPhotosForChildSession() {
        guard !isPreparingShare else { return }
        isPreparingShare = true
        guard let image = TripSummaryShareImageRenderer.render(
            summary: summary,
            currentUserId: currentUserId,
            participantDisplayNames: participantDisplayNames
        ) else {
            isPreparingShare = false
            showsChildShareSaveFailed = true
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in
                    isPreparingShare = false
                    showsChildShareSaveFailed = true
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { success, _ in
                Task { @MainActor in
                    isPreparingShare = false
                    if success {
                        showsChildShareSaved = true
                        onCardSavedToPhotos?()
                    } else {
                        showsChildShareSaveFailed = true
                    }
                }
            }
        }
    }

    private func shareTripSummary() {
        guard !isPreparingShare else { return }
        isPreparingShare = true
        defer { isPreparingShare = false }
        guard let image = TripSummaryShareImageRenderer.render(
            summary: summary,
            currentUserId: currentUserId,
            participantDisplayNames: participantDisplayNames
        ) else { return }
        onShare?(image)
    }

    /// Collects all participant IDs from the summary and fetches display names from UserRepository.
    private func loadParticipantDisplayNames() async {
        var ids: Set<String> = Set(summary.rankedParticipants.map(\.contribution.participantId))
        if let projection = summary.discoveryProjection {
            for target in projection.targetSummaries {
                if let first = target.firstFinderParticipantId { ids.insert(first) }
                ids.formUnion(target.allFinderParticipantIds)
            }
        }
        participantDisplayNames = await UserRepository.shared.displayNames(forUserIds: ids)
        // FR-100 (v4 F-60): the share card's identity policy only names participants
        // with a THIS-SESSION server resolution; the cache-first hydration above never
        // creates one, so resolve them here — before the share button can render.
        await UserRepository.shared.resolveChildAccountFlags(forUserIds: ids)
    }

    /// Region or discovery display name for a target id (e.g. "us-ca" -> "California").
    private func regionName(for targetId: String) -> String {
        PlateRegion.displayName(forId: targetId)
    }

    private func displayName(for participantId: String) -> String {
        let name = ParticipantDisplayName.resolved(
            participantDisplayNames[participantId],
            participantId: participantId
        )
        return ParticipantDisplayName.decorated(
            name,
            userId: participantId,
            currentUserId: currentUserId
        )
    }

    private func decoratedParticipantDisplayNames(for participantIds: [String]) -> [String: String] {
        var names: [String: String] = [:]
        for participantId in participantIds {
            names[participantId] = displayName(for: participantId)
        }
        return names
    }

    /// Resolved "found by" label using display names when available.
    private func foundByLabel(for target: TargetDiscoverySummary) -> String {
        if let firstId = target.firstFinderParticipantId, target.allFinderParticipantIds.count == 1 {
            return "Found by %@".localized(displayName(for: firstId))
        }
        if target.allFinderParticipantIds.count > 1 {
            let mode: GameMode? = {
                guard let gid = target.gameInstanceId else { return nil }
                return summary.games.first(where: { $0.gameInstanceId == gid })?.gameMode
            }()
            let effectiveMode = mode ?? .collaborative
            if GameModeRulesEngine.displayFirstFinderProminently(mode: effectiveMode),
               let firstId = target.firstFinderParticipantId {
                return "Found by %@".localized(displayName(for: firstId))
            }
            if effectiveMode == .competitive {
                return "%d finders".localized(target.allFinderParticipantIds.count)
            }
            return ParticipantDiscoveryResolver.collaborativeMultiFinderDisplayLabel(
                orderedParticipantIds: target.allFinderParticipantIds,
                displayNames: decoratedParticipantDisplayNames(for: target.allFinderParticipantIds)
            )
        }
        return target.summaryLabel
    }

    /// Secondary line when the same region can appear for more than one game on this trip.
    private func gameContextLabel(for target: TargetDiscoverySummary) -> String? {
        guard summary.gameCount > 1, let gid = target.gameInstanceId,
              let item = summary.games.first(where: { $0.gameInstanceId == gid }) else { return nil }
        return gameTypeTitle(item.definitionId)
    }

    private func gameTypeTitle(_ definitionId: String) -> String {
        GameType(rawValue: definitionId)?.displayName
            ?? definitionId.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(summary.tripName)
                .font(.system(.title2, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            VStack(alignment: .leading, spacing: 2) {
                if let start = TripSummaryDateRangeFormatter.startDateLine(
                    startedAt: summary.startedAt,
                    formatter: dateFormatter
                ) {
                    Text(start)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
                if let end = TripSummaryDateRangeFormatter.endDateLine(
                    endedAt: summary.endedAt,
                    formatter: dateFormatter
                ) {
                    Text(end)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                TripSummaryDateRangeFormatter.accessibilityLabel(
                    startedAt: summary.startedAt,
                    endedAt: summary.endedAt,
                    formatter: dateFormatter
                ) ?? ""
            )
            .accessibilityHidden(
                TripSummaryDateRangeFormatter.accessibilityLabel(
                    startedAt: summary.startedAt,
                    endedAt: summary.endedAt,
                    formatter: dateFormatter
                ) == nil
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .accessibilityElement(children: .combine)
    }

    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Overview".localized)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            VStack(alignment: .leading, spacing: 4) {
                Text("Trip participation: %@".localized(summary.tripMode.localizedDisplayName))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .accessibilityLabel("Trip participation".localized + ", " + summary.tripMode.localizedDisplayName)
                Text("Trip status: %@".localized(tripStatusLabel(summary.status)))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .accessibilityLabel("Trip status".localized + ", " + tripStatusLabel(summary.status))
            }
            HStack(spacing: 24) {
                statItem(value: "\(summary.participantCount)", label: "Participants".localized)
                statItem(value: "\(summary.gameCount)", label: "Games".localized)
                statItem(value: "\(summary.totalDiscoveryCount)", label: "Discoveries".localized)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(overviewAccessibilityLabel)
    }

    @ViewBuilder
    private var recapIncompleteBanner: some View {
        if summary.unassignedDiscoveryCount > 0 {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "info.circle.fill")
                    .font(.system(.title3))
                    .foregroundStyle(Color.Theme.primaryBlue.opacity(0.75))
                    .accessibilityHidden(true)
                Text("Some discoveries are not tied to a game on this recap.".localized)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.Theme.cardBackground)
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Some discoveries are not tied to a game on this recap.".localized)
        }
    }

    private var overviewAccessibilityLabel: String {
        let counts = "trip_summary.a11y.counts".localized(
            summary.participantCount, summary.gameCount, summary.totalDiscoveryCount
        )
        return [
            "Overview".localized,
            summary.tripMode.localizedDisplayName,
            tripStatusLabel(summary.status),
            counts
        ].joined(separator: ", ")
    }

    private func tripStatusLabel(_ status: TripSessionState) -> String {
        switch status {
        case .created: return "Created".localized
        case .active: return "Active".localized
        case .ended: return "Ended".localized
        case .cancelled: return "Cancelled".localized
        }
    }

    private func statItem(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(.title3, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            Text(label)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
        }
    }

    private func xpRecapLineAccessibility(_ line: XpFeedProjection) -> String {
        var parts: [String] = [line.title]
        if let s = line.subtitle, !s.isEmpty { parts.append(s) }
        parts.append(line.xpDisplayText)
        return parts.joined(separator: ", ")
    }

    private var xpRecapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("tripSummary.xp_recap.title".localized)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
                .accessibilityAddTraits(.isHeader)
            Text("tripSummary.xp_recap.subtitle".localized)
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(summary.xpRecapLines) { line in
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.title)
                        .font(.system(.subheadline, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    if let sub = line.subtitle, !sub.isEmpty {
                        Text(sub)
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                    Text(line.xpDisplayText)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    Text(line.state == .provisional ? "tripSummary.xp_recap.state.provisional".localized : "tripSummary.xp_recap.state.final".localized)
                        .font(.system(.caption2, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown.opacity(0.85))
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(xpRecapLineAccessibility(line))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
    }

    private var participantsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Participant contributions".localized)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            if summary.gameCount > 1 {
                Text("Scores and finds combine all games on this trip.".localized)
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Scores and finds combine all games on this trip.".localized)
            }
            ForEach(summary.rankedParticipants) { row in
                let c = row.contribution
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if summary.hasCompetitiveGame {
                        Text("Rank #%d".localized(row.rank))
                            .font(.system(.caption, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.Theme.primaryBlue)
                            .frame(minWidth: 56, alignment: .leading)
                        if row.isTiedOnScore {
                            Text("Tied".localized)
                                .font(.system(.caption2, design: .rounded))
                                .foregroundStyle(Color.Theme.softBrown)
                        }
                    }
                    Text(displayName(for: c.participantId))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Color.Theme.primaryBlue)
                    Spacer(minLength: 4)
                    if summary.hasCompetitiveGame {
                        Text("%d first finds".localized(c.firstFindCount))
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                    Text("%d found".localized(c.discoveryCount))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    Text(String(format: "%.1f", c.weightedScore))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(participantRowAccessibilityLabel(row: row))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
    }

    private func participantRowAccessibilityLabel(row: RankedParticipantContribution) -> String {
        let c = row.contribution
        let name = displayName(for: c.participantId)
        var parts: [String] = [name]
        if summary.hasCompetitiveGame {
            parts.append("Rank #%d".localized(row.rank))
            if row.isTiedOnScore { parts.append("Tied".localized) }
            parts.append("%d first finds".localized(c.firstFindCount))
        }
        parts.append("%d found".localized(c.discoveryCount))
        parts.append(String(format: "%.1f", c.weightedScore))
        return parts.joined(separator: ", ")
    }

    private var gamesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Games".localized)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            ForEach(summary.games, id: \.gameInstanceId) { game in
                VStack(alignment: .leading, spacing: 6) {
                    Text(gameTypeTitle(game.definitionId))
                        .font(.system(.subheadline, design: .rounded))
                        .fontWeight(.medium)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    Text("%d discoveries".localized(game.discoveryCount))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    if let progress = game.progressDescription {
                        Text(progress)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                    Text("Game mode: %@".localized(game.gameMode.localizedDisplayName))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        .accessibilityLabel("Game mode".localized + ", " + game.gameMode.localizedDisplayName)
                    if let teams = game.teamSummary {
                        Text("Teams: %@".localized(teams))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                            .accessibilityLabel("Teams".localized + ", " + teams)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.Theme.background)
                )
                .accessibilityElement(children: .combine)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
    }

    private func firstDiscoveriesSection(projection: DiscoveryCreditProjection) -> some View {
        let summaries = projection.targetSummaries
        let limit = discoveryHighlightsCollapsedLimit
        let isTruncating = summaries.count > limit && !showAllDiscoveryHighlights
        let visible: [TargetDiscoverySummary] = isTruncating ? Array(summaries.prefix(limit)) : summaries

        return VStack(alignment: .leading, spacing: 12) {
            Text("Discovery highlights".localized)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
                .accessibilityAddTraits(.isHeader)
            if summary.gameCount > 1 {
                Text("Scores and finds combine all games on this trip.".localized)
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Scores and finds combine all games on this trip.".localized)
            }
            ForEach(visible) { target in
                VStack(alignment: .leading, spacing: 2) {
                    // Long shown names ("Terre-Neuve-et-Labrador") wrap to two lines, then end in
                    // "…". Name and "Found by" keep the same layout priority, so neither is
                    // squeezed to nothing; at accessibility sizes they stack, each full width.
                    let stacked = dynamicTypeSize.isAccessibilitySize
                    let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                         : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Text(regionName(for: target.targetId))
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                        if !stacked { Spacer() }
                        Text(foundByLabel(for: target))
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                    if let gameLabel = gameContextLabel(for: target) {
                        Text(gameLabel)
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown.opacity(0.9))
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(discoveryHighlightAccessibilityLabel(for: target))
            }
            if summaries.count > limit {
                Button {
                    FeedbackService.shared.buttonTap()
                    showAllDiscoveryHighlights.toggle()
                } label: {
                    Text(
                        isTruncating
                            ? "Show all discovery highlights".localized
                            : "Show fewer discovery highlights".localized
                    )
                    .font(.system(.subheadline, design: .rounded))
                    .fontWeight(.medium)
                    .foregroundStyle(Color.Theme.primaryBlue)
                }
                .accessibilityHint(
                    isTruncating
                        ? "More discovery highlights are hidden. Expand to show all.".localized
                        : "Collapses the discovery highlights list.".localized
                )
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
    }

    private func discoveryHighlightAccessibilityLabel(for target: TargetDiscoverySummary) -> String {
        var parts: [String] = [regionName(for: target.targetId), foundByLabel(for: target)]
        if let gameLabel = gameContextLabel(for: target) {
            parts.append("Game".localized + ": " + gameLabel)
        }
        return parts.joined(separator: ", ")
    }

    /// GPS Step 9 — static route recap: simplified polyline on a map plus distance/duration.
    private var routeRecapSection: some View {
        let coordinates = TripRouteSummaryBuilder.coordinates(from: summary.locationMetadata)
        let statsText = routeStatsText
        return VStack(alignment: .leading, spacing: 12) {
            Text("Trip route".localized)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            if coordinates.count >= 2 {
                Map(initialPosition: .region(routeRegion(for: coordinates)), interactionModes: []) {
                    MapPolyline(coordinates: coordinates)
                        .stroke(Color.Theme.primaryBlue, lineWidth: 4)
                }
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            }
            if let statsText {
                Text(statsText)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(routeAccessibilityLabel)
    }

    private var routeStatsText: String? {
        var parts: [String] = []
        if let meters = TripRouteSummaryBuilder.distanceMeters(from: summary.locationMetadata) {
            let formatter = MeasurementFormatter()
            formatter.unitOptions = .naturalScale
            formatter.numberFormatter.maximumFractionDigits = 1
            parts.append(formatter.string(from: Measurement(value: meters, unit: UnitLength.meters)))
        }
        if let seconds = TripRouteSummaryBuilder.durationSeconds(from: summary.locationMetadata), seconds > 0 {
            let formatter = DateComponentsFormatter()
            formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
            formatter.unitsStyle = .abbreviated
            if let duration = formatter.string(from: seconds) {
                parts.append(duration)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var routeAccessibilityLabel: String {
        if let statsText = routeStatsText {
            return "\("Trip route".localized), \(statsText)"
        }
        return "Trip route".localized
    }

    private func routeRegion(for coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        let minLat = latitudes.min() ?? 0
        let maxLat = latitudes.max() ?? 0
        let minLon = longitudes.min() ?? 0
        let maxLon = longitudes.max() ?? 0
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.4, 0.05),
                longitudeDelta: max((maxLon - minLon) * 1.4, 0.05)
            )
        )
    }
}

#Preview("Solo summary") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummarySolo(), currentUserId: nil, onDismiss: nil)
    }
}

// F-35(d): the coordinator's fail-closed default posture (`.unresolved`) suppresses
// unmanaged exits, so this preview's share button takes the save-to-Photos path.
// Existing previews never pass `onShare`, so none exercised the button at all.
#Preview("Solo summary — share, child session") {
    NavigationStack {
        TripSummaryView(
            summary: PreviewSummaryFixtures.tripSummarySolo(),
            currentUserId: nil,
            onShare: { _ in },
            onDismiss: nil
        )
    }
}

#Preview("Solo summary with ad") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummarySolo(), currentUserId: nil, shouldShowAd: true, onDismiss: nil)
    }
}

#Preview("Multi-game summary") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryMultiGame(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Discovery highlights — same region, two games") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryDuplicateRegionAcrossGames(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Collaborative — two finders, one region") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryCollaborativeTwoFindersOneRegion(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Competitive — tied standings") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryCompetitiveTied(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Competitive — XP recap with server placement") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryCompetitiveWithXpRecap(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Collaborative — three finders, one region") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryCollaborativeThreeFindersOneRegion(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Discovery highlights — show all control") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryManyDiscoveryHighlights(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Discovery highlights — long French place name") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryLongShownName(), currentUserId: nil, onDismiss: nil)
    }
}

#Preview("Discovery highlights — long French place name, accessibility size") {
    NavigationStack {
        TripSummaryView(summary: PreviewSummaryFixtures.tripSummaryLongShownName(), currentUserId: nil, onDismiss: nil)
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}
