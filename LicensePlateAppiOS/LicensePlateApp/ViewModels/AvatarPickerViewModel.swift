//
//  AvatarPickerViewModel.swift
//  LicensePlateApp
//
//  Holds catalog + entitlement + progression grants; exposes displayItems and selection; reusable for onboarding and settings.
//

import Foundation
import SwiftUI
import Combine

@MainActor
final class AvatarPickerViewModel: ObservableObject {
    
    @Published var displayItems: [AvatarDisplayItem] = []
    @Published var selectedId: String?
    @Published var showUnlockSheet: Bool = false
    @Published var sheetItem: AvatarDisplayItem?
    @Published var sheetUnlockSource: AvatarUnlockSource?
    
    private let catalogService: AvatarCatalogService
    private let makeProgression: @MainActor (AppUser) -> AchievementProgressViewModel
    private var progression: AchievementProgressViewModel?
    private var grantsCancellable: AnyCancellable?
    
    init(
        catalogService: AvatarCatalogService,
        makeProgression: @escaping @MainActor (AppUser) -> AchievementProgressViewModel = { AchievementProgressViewModel(user: $0) }
    ) {
        self.catalogService = catalogService
        self.makeProgression = makeProgression
    }
    
    func setUser(_ user: AppUser?) {
        if let user {
            let progression = makeProgression(user)
            self.progression = progression
            // Fires at once with the current grants, then again on a rank-up or an earned achievement.
            grantsCancellable = progression.$itemGrants.sink { [weak self] grants in
                guard let self else { return }
                self.displayItems = self.catalogService.displayItems(for: user, grants: grants)
            }
        } else {
            grantsCancellable = nil
            progression = nil
            displayItems = catalogService.displayItems(for: nil, grants: .empty)
        }
        if selectedId == nil, let id = user?.avatarId {
            selectedId = id
        }
    }
    
    func select(id: String) {
        guard let item = displayItems.first(where: { $0.id == id }), item.isUnlocked else { return }
        selectedId = id
    }
    
    func handleLockedTap(item: AvatarDisplayItem) {
        sheetItem = item
        sheetUnlockSource = item.unlockSource
        showUnlockSheet = true
    }
    
    func dismissSheet() {
        showUnlockSheet = false
        sheetItem = nil
        sheetUnlockSource = nil
    }
}
