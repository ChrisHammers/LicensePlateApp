//
//  LicensePlateRegionRowPreviews.swift
//  LicensePlateApp
//
//  Focused row previews kept out of `LicensePlateGameView.swift` so the canvas
//  can render row states without timing out on the full game screen file.
//

import Foundation
import SwiftUI

#Preview("Region row states") {
    LicensePlateRowStatesPreview()
}

#Preview("Region row states - Dark") {
    LicensePlateRowStatesPreview()
        .preferredColorScheme(.dark)
}

#Preview("Region row states - Dynamic Type") {
    LicensePlateRowStatesPreview()
        .dynamicTypeSize(.accessibility3)
}

private struct LicensePlateRowStatesPreview: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                rowCard(
                    title: "Not found",
                    presentation: LicensePlateRowPreviewData.notFound
                )
                rowCard(
                    title: "Found (plain)",
                    presentation: LicensePlateRowPreviewData.foundPlain
                )
                rowCard(
                    title: "Pending resolution",
                    presentation: LicensePlateRowPreviewData.pendingResolution
                )
                rowCard(
                    title: "Status badge: First finder",
                    presentation: LicensePlateRowPreviewData.firstFinder
                )
                rowCard(
                    title: "Status badge: Accepted late",
                    presentation: LicensePlateRowPreviewData.acceptedLate
                )
                rowCard(
                    title: "Disabled row",
                    presentation: LicensePlateRowPreviewData.notFound,
                    isDisabled: true
                )
                rowCard(
                    title: "Long shown name (Spanish) with a badge",
                    presentation: LicensePlateRowPreviewData.acceptedLate,
                    region: LicensePlateRowPreviewData.longSpanishName
                )
                rowCard(
                    title: "Long shown name (French) with a badge",
                    presentation: LicensePlateRowPreviewData.firstFinder,
                    region: LicensePlateRowPreviewData.longFrenchName
                )
            }
            .padding()
        }
        .background(Color.Theme.background)
    }

    @ViewBuilder
    private func rowCard(
        title: String,
        presentation: RegionPlateRowPresentation,
        region: PlateRegion = LicensePlateRowPreviewData.texas,
        isDisabled: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            RegionCellView(
                region: region,
                presentation: presentation,
                isSelectedFallback: false,
                toggleAction: {},
                isDisabled: isDisabled
            )
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.Theme.cardBackground)
            )
        }
    }
}

private enum LicensePlateRowPreviewData {
    static let texas = PlateRegion.all.first { $0.id == "us-tx" } ?? PlateRegion.all[0]

    /// Preview-only regions: an id with no "region.<id>" key shows its `name`, so these render
    /// the longest Spanish and French shown names (SRS L11) whatever the canvas language is.
    static let longSpanishName = PlateRegion(id: "preview-es-long", name: "Islas Vírgenes de EE. UU.", country: .unitedStates)
    static let longFrenchName = PlateRegion(id: "preview-fr-long", name: "Terre-Neuve-et-Labrador", country: .canada)

    static let notFound = makePresentation(
        isVisuallyFound: false
    )

    static let foundPlain = makePresentation(
        isVisuallyFound: true,
        orderedFinders: [finderAlex],
        findersAccessibilityValue: "Alex found this region first."
    )

    static let pendingResolution = makePresentation(
        isVisuallyFound: true,
        showPendingBadge: true,
        detailLine: "xp.row.detail.pending_resolution".localized,
        detailStyle: .pending,
        orderedFinders: [finderAlex],
        findersAccessibilityValue: "Alex found this region first."
    )

    static let firstFinder = makePresentation(
        isVisuallyFound: true,
        detailLine: "First finder".localized,
        detailStyle: .firstFinder,
        orderedFinders: [finderAlex],
        findersAccessibilityValue: "Alex found this region first."
    )

    static let acceptedLate = makePresentation(
        isVisuallyFound: true,
        detailLine: "xp.discovery.badge.accepted_late".localized,
        detailStyle: .acceptedLate,
        orderedFinders: [finderMorgan, finderAlex],
        findersAccessibilityValue: "Morgan found this region first. Alex found it second."
    )

    private static let finderAlex = FinderAvatarPresentation(
        participantId: "user-alex",
        displayName: "Alex",
        avatarId: "navigator_raccoon",
        legacyFallbackImageName: nil,
        foundAt: Date(timeIntervalSince1970: 100)
    )

    private static let finderMorgan = FinderAvatarPresentation(
        participantId: "user-morgan",
        displayName: "Morgan",
        avatarId: "scout_otter",
        legacyFallbackImageName: nil,
        foundAt: Date(timeIntervalSince1970: 90)
    )

    private static func makePresentation(
        isVisuallyFound: Bool,
        showPendingBadge: Bool = false,
        detailLine: String? = nil,
        detailStyle: RegionPlateRowStatusStyle? = nil,
        orderedFinders: [FinderAvatarPresentation] = [],
        findersAccessibilityValue: String? = nil
    ) -> RegionPlateRowPresentation {
        var valueParts: [String] = [isVisuallyFound ? "Found".localized : "Not found".localized]
        if showPendingBadge {
            valueParts.append("xp.row.a11y.pending_competitive".localized)
        }
        if let detailLine, !detailLine.isEmpty {
            valueParts.append(detailLine)
        }
        if let findersAccessibilityValue, !findersAccessibilityValue.isEmpty {
            valueParts.append(findersAccessibilityValue)
        }

        return RegionPlateRowPresentation(
            regionId: texas.id,
            isVisuallyFound: isVisuallyFound,
            showPendingBadge: showPendingBadge,
            detailLine: detailLine,
            detailStyle: detailStyle,
            orderedFinders: orderedFinders,
            findersAccessibilityValue: findersAccessibilityValue,
            accessibilityLabel: texas.displayName,
            accessibilityValue: valueParts.joined(separator: ", ")
        )
    }
}
