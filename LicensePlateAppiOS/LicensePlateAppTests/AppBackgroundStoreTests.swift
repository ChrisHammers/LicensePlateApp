//
//  AppBackgroundStoreTests.swift
//  LicensePlateAppTests
//
//  The background belongs to the player: two players on one phone never see each other's, and one
//  that is not earned never stays.
//

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import LicensePlateApp

@MainActor
struct AppBackgroundStoreTests {

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "app-background-\(UUID().uuidString)")!
    }

    /// The shipped catalog: rank 6 gives Blue Paths.
    private func grants(rank: Int, known: Bool = true) -> ProgressionItemGrants {
        UserBadgeTests.grants(rank: rank, known: known)
    }

    // MARK: - Registry

    @Test func everyBackgroundHasANameAndItsArt() {
        for style in AppBackgroundStyle.allCases {
            #expect(!style.localizedName.isEmpty)
            #expect(ProgressionItemRegistry.exists(kind: .background, id: style.rawValue))
            for scheme in [ColorScheme.light, .dark] {
                let name = AppPreferences.backgroundImageName(style: style, colorScheme: scheme)
                #expect((name == nil) == (style == .none))
                if let name { #expect(UIImage(named: name) != nil, "\(name)") }
            }
        }
        #expect(!ProgressionItemRegistry.exists(kind: .background, id: "nope"))
        #expect(AppBackgroundStyle.fallback.isFree)
    }

    @Test func freeBackgroundsAreEveryonesAndTheEarnedOneNeedsItsRank() {
        for style in AppBackgroundStyle.allCases where style != .bluePaths {
            #expect(style.isOwned(grants: .empty), "\(style)")
        }
        #expect(!AppBackgroundStyle.bluePaths.isOwned(grants: grants(rank: 5)))
        #expect(AppBackgroundStyle.bluePaths.isOwned(grants: grants(rank: 6)))
    }

    // MARK: - Per player

    @Test func eachPlayerHasTheirOwnBackground() {
        let defaults = makeDefaults()
        let store = AppBackgroundStore(defaults: defaults)
        #expect(!store.select(.characters, grants: .empty), "nobody is active")

        store.setActiveUser("a")
        #expect(store.select(.bluePaths, grants: grants(rank: 6)))
        store.setActiveUser("b")
        #expect(store.selected == .fallback)
        #expect(store.select(.none, grants: .empty))
        store.setActiveUser("a")
        #expect(store.selected == .bluePaths)
        store.setActiveUser(nil)
        #expect(store.selected == .fallback)

        // A relaunch.
        let relaunched = AppBackgroundStore(defaults: defaults)
        relaunched.setActiveUser("b")
        #expect(relaunched.selected == .none)
    }

    @Test func aBackgroundThatIsNotTheirsIsRefused() {
        let store = AppBackgroundStore(defaults: makeDefaults())
        store.setActiveUser("a")
        #expect(!store.select(.bluePaths, grants: grants(rank: 5)))
        #expect(store.selected == .fallback)
    }

    @Test func aStoredBackgroundIsDroppedOnlyOnceProgressionIsKnown() {
        let store = AppBackgroundStore(defaults: makeDefaults())
        store.setActiveUser("a")
        store.select(.bluePaths, grants: grants(rank: 6))
        store.reconcile(userId: "a", grants: grants(rank: 1, known: false))
        store.reconcile(userId: "b", grants: grants(rank: 1))
        #expect(store.selected == .bluePaths)
        store.reconcile(userId: "a", grants: grants(rank: 1))
        #expect(store.selected == .fallback)
    }

    @Test func resetForgetsThePlayersChoice() {
        let store = AppBackgroundStore(defaults: makeDefaults())
        store.setActiveUser("a")
        store.select(.characters, grants: .empty)
        store.reset(userId: "a")
        #expect(store.selected == .fallback)
    }

    @Test func theChoiceFollowsAGuestWhoSignsUp() {
        let store = AppBackgroundStore(defaults: makeDefaults())
        store.setActiveUser("guest")
        store.select(.characters, grants: .empty)
        // Either order: the id may change before or after the move.
        store.setActiveUser("account")
        #expect(store.selected == .fallback)
        store.rebind(from: "guest", to: "account")
        #expect(store.selected == .characters)
        store.setActiveUser("guest")
        #expect(store.selected == .fallback)
    }

    @Test func anAccountsOwnChoiceWinsOverTheGuests() {
        let store = AppBackgroundStore(defaults: makeDefaults())
        store.setActiveUser("account")
        store.select(.none, grants: .empty)
        store.setActiveUser("guest")
        store.select(.characters, grants: .empty)
        store.rebind(from: "guest", to: "account")
        store.setActiveUser("account")
        #expect(store.selected == .none)
    }

    // MARK: - Picker

    @Test func thePickerShowsOwnedLockedAndPicked() throws {
        let analytics = ItemPickerAnalyticsSpy()
        let store = AppBackgroundStore(defaults: makeDefaults())
        store.setActiveUser("a")
        let viewModel = AppBackgroundPickerViewModel(store: store, analytics: analytics)
        viewModel.refresh(grants: grants(rank: 5), userId: "a")

        #expect(viewModel.tiles.map(\.id) == ["none", "paths", "characters", "paths_blue"])
        #expect(viewModel.tiles.filter(\.isPicked).map(\.id) == ["paths"])
        let blue = try #require(viewModel.tiles.last)
        #expect(blue.lock?.label == grants(rank: 5).lockText(for: AppBackgroundStyle.bluePaths.itemRef).label)
        #expect(blue.lock?.analyticsSource == "rank")

        viewModel.tap(blue)
        #expect(viewModel.explained == blue)
        #expect(store.selected == .paths)

        viewModel.refresh(grants: grants(rank: 6), userId: "a")
        viewModel.tap(try #require(viewModel.tiles.last))
        #expect(store.selected == .bluePaths)
        #expect(viewModel.tiles.filter(\.isPicked).map(\.id) == ["paths_blue"])
        #expect(analytics.names == ["background_locked_tapped", "background_selected"])
    }

    @Test func thePickedBackgroundStaysUsableUntilProgressionIsKnown() throws {
        let store = AppBackgroundStore(defaults: makeDefaults())
        store.setActiveUser("a")
        store.select(.bluePaths, grants: grants(rank: 6))
        let viewModel = AppBackgroundPickerViewModel(store: store, analytics: ItemPickerAnalyticsSpy())
        viewModel.refresh(grants: grants(rank: 1, known: false), userId: "a")
        #expect(viewModel.tiles.last?.isLocked == false)
        viewModel.refresh(grants: grants(rank: 1), userId: "a")
        #expect(viewModel.tiles.last?.isLocked == true)
        #expect(viewModel.tiles.filter(\.isPicked).map(\.id) == ["paths"])
    }
}
