//
//  ItemPickerLayoutTests.swift
//  LicensePlateAppTests
//
//  Every card of a picker is as tall as the others, at every text size (owner 2026-12-29).
//

import SwiftUI
import Testing
import UIKit
@testable import LicensePlateApp

@MainActor
struct ItemPickerLayoutTests {

    private final class Heights { var values: [Int: CGFloat] = [:] }

    /// Cards of very different content, laid out in the grid at a phone's width.
    private func cellHeights(columnWidth: CGFloat?, contentHeights: [CGFloat]) -> [CGFloat] {
        let heights = Heights()
        let grid = EqualHeightGrid(minimumColumnWidth: columnWidth, spacing: 12) {
            ForEach(Array(contentHeights.enumerated()), id: \.offset) { index, height in
                Color.clear
                    .frame(height: height)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights.values[index] = $0 }
            }
        }
        let host = UIHostingController(rootView: grid)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 2000))
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        window.isHidden = true
        return contentHeights.indices.compactMap { heights.values[$0] }
    }

    @Test func allCellsAreAsTallAsTheTallest() {
        #expect(cellHeights(columnWidth: 120, contentHeights: [40, 90, 60, 20]) == [90, 90, 90, 90])
        #expect(cellHeights(columnWidth: nil, contentHeights: [40, 90, 60]) == [90, 90, 90])
    }

    /// The grid is exactly its rows of the tallest card, so no name or lock text is cut off.
    @Test(arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility5])
    func theGridHasRoomForTheTallestCard(size: DynamicTypeSize) throws {
        let grants = UserBadgeTests.grants(rank: 1)
        let tiles = [
            ItemPickerTile(id: "a", name: "Acier", isPicked: true, lock: nil),
            ItemPickerTile(id: "b", name: "Capitaine de la famille", isPicked: false, lock: nil),
            ItemPickerTile(
                id: "c", name: "Explorateur de la première heure", isPicked: false,
                lock: ItemLock(item: .init(kind: .ring, id: "navy_double"), grants: grants)
            ),
        ]
        let width: CGFloat = 343
        let columns: CGFloat = size.isAccessibilitySize ? 1 : 2
        let cardWidth = (width - 12 * (columns - 1)) / columns
        func height(_ view: some View, width: CGFloat) -> CGFloat {
            UIHostingController(rootView: view.dynamicTypeSize(size))
                .sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
        }
        let cards = tiles.map { tile in
            height(
                ItemPickerTileView(tile: tile, onTap: {}) { Color.clear.frame(width: 64, height: 64) }
                    .fixedSize(horizontal: false, vertical: true),
                width: cardWidth
            )
        }
        let tallest = try #require(cards.max())
        #expect(tallest > (cards.min() ?? 0), "the cards ask for different heights")
        let rows = (3 / columns).rounded(.up)
        let grid = height(
            ItemPickerGrid(tiles: tiles, onTap: { _ in }) { _ in Color.clear.frame(width: 64, height: 64) },
            width: width
        )
        #expect(abs(grid - (rows * tallest + (rows - 1) * 12)) < 2)
    }
}
