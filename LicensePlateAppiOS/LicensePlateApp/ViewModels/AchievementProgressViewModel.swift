//
//  AchievementProgressViewModel.swift
//  LicensePlateApp
//
//  Profile progression: catalog projections + live achievement status.
//

import Combine
import Foundation

@MainActor
final class AchievementProgressViewModel: ObservableObject {
    @Published private(set) var achievements: [Achievement] = []
    @Published private(set) var statuses: [String: AchievementStatus] = [:]
    @Published private(set) var rankLadder: RankLadder = RankLadder(ranks: [])
    @Published private(set) var totalXp: Int = 0
    @Published private(set) var achievementsEnabled: Bool = true
    @Published private(set) var rankProgressionEnabled: Bool = true
    /// The catalog items this player's rank and earned achievements give, from the same refresh as
    /// `totalXp` and `statuses`. The one live value for every screen that locks or unlocks items.
    @Published private(set) var itemGrants: ProgressionItemGrants = .empty

    private let user: AppUser
    private let catalogProvider: ProgressionCatalogProviding
    private let userProgressionService: UserProgressionService
    private let entitlementService: EntitlementService
    private let userAchievementRepository: UserAchievementRepository
    private let userAchievementRemoteRepository: UserAchievementRemoteRepository
    private let userProgressionRepository: UserProgressionRepository
    private let xpLedger: XpLedgerRepository
    private let avatarCustomization: AvatarCustomizationStore
    private let lifetimeStatsViewModel: LifetimeStatsProfileViewModel
    private let xpProgressViewModel: XpProgressViewModel
    private var cancellables = Set<AnyCancellable>()

    convenience init(user: AppUser) {
        self.init(
            user: user,
            lifetimeStatsViewModel: LifetimeStatsProfileViewModel(userId: user.id),
            xpProgressViewModel: XpProgressViewModel(userId: user.id)
        )
    }

    init(
        user: AppUser,
        lifetimeStatsViewModel: LifetimeStatsProfileViewModel,
        xpProgressViewModel: XpProgressViewModel,
        catalogProvider: ProgressionCatalogProviding = ProgressionCatalogProvider.shared,
        userProgressionService: UserProgressionService = .shared,
        entitlementService: EntitlementService = .shared,
        userAchievementRepository: UserAchievementRepository = .shared,
        userAchievementRemoteRepository: UserAchievementRemoteRepository = .shared,
        userProgressionRepository: UserProgressionRepository = .shared,
        xpLedger: XpLedgerRepository = .shared,
        avatarCustomization: AvatarCustomizationStore = .shared,
        wiresLiveUpdates: Bool = true
    ) {
        self.user = user
        self.lifetimeStatsViewModel = lifetimeStatsViewModel
        self.xpProgressViewModel = xpProgressViewModel
        self.catalogProvider = catalogProvider
        self.userProgressionService = userProgressionService
        self.entitlementService = entitlementService
        self.userAchievementRepository = userAchievementRepository
        self.userAchievementRemoteRepository = userAchievementRemoteRepository
        self.userProgressionRepository = userProgressionRepository
        self.xpLedger = xpLedger
        self.avatarCustomization = avatarCustomization

        guard wiresLiveUpdates else { return }

        lifetimeStatsViewModel.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        xpProgressViewModel.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        userProgressionService.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        entitlementService.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        userAchievementRepository.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        userAchievementRemoteRepository.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        // `xpProgressViewModel` above already follows the XP ledger.
        avatarCustomization.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        let userId = user.firebaseUID ?? user.id
        userAchievementRemoteRepository.startListening(userId: userId)

        refresh()
    }

    /// Canvas/static preview only — no Firestore listeners or Combine wiring.
    static func inertForPreviews() -> AchievementProgressViewModel {
        AchievementProgressViewModel(
            user: AppUser(userName: "preview"),
            lifetimeStatsViewModel: LifetimeStatsProfileViewModel(userId: "preview"),
            xpProgressViewModel: XpProgressViewModel(
                userId: "preview",
                snapshotProvider: { nil },
                verifiedProvider: { (nil, false) },
                wiresLiveUpdates: false
            ),
            wiresLiveUpdates: false
        )
    }

    func onAppear() {
        lifetimeStatsViewModel.onAppear()
        xpProgressViewModel.refresh()
        refresh()
    }

    func refresh() {
        let catalog = catalogProvider.current
        achievementsEnabled = catalog.presentation.achievementsEnabled
        rankProgressionEnabled = catalog.presentation.rankProgressionEnabled
        rankLadder = ProgressionCatalogProjection.rankLadder(from: catalog)
        totalXp = max(0, xpProgressViewModel.displayedTotalXp)

        let userId = user.firebaseUID ?? user.id
        let local = (try? userAchievementRepository.fetchRecords(forUserId: userId)) ?? [:]
        let remote = userAchievementRemoteRepository.records

        let isServerStateMine = userProgressionRepository.boundUserId == userId
        let inputs = AchievementProgressInputs(
            user: user,
            entitlement: entitlementService.entitlementState(for: user),
            progression: userProgressionService.effectiveTotals,
            lifetimeStats: lifetimeStatsViewModel.stats,
            ledgerEvents: (try? xpLedger.ledgerEvents(userId: userId)) ?? [],
            serverScopeKeys: isServerStateMine
                ? userProgressionRepository.snapshot?.appliedProgressionScopeKeys ?? []
                : [],
            avatarCustomization: avatarCustomization
        )
        let computed = AchievementProgressResolver.statuses(
            for: catalog.activeAchievements,
            inputs: inputs
        )
        statuses = AchievementProgressPersistence.applyPersistedRecords(
            statuses: computed,
            local: local,
            remote: remote
        )
        let earnedIds = AchievementProgressPersistence.earnedIds(
            statuses: statuses,
            local: local,
            remote: remote
        )
        achievements = ProgressionCatalogProjection.listedAchievements(from: catalog, earnedIds: earnedIds)

        let grants = ProgressionItemGrants(
            catalog: catalog,
            rankLevel: rankLadder.currentRank(xp: totalXp).level,
            earnedAchievementIds: earnedIds,
            isProgressionKnown: xpProgressViewModel.serverConfirmedUserId == userId
                && userAchievementRemoteRepository.boundUserId == userId
                && userAchievementRemoteRepository.hasReceivedServerSnapshot
        )
        if grants != itemGrants { itemGrants = grants }
    }
}
