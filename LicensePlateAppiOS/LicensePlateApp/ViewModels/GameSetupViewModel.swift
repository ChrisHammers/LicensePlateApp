//
//  GameSetupViewModel.swift
//  LicensePlateApp
//
//  Game type, play style, and country scope. Creates trip or adds games.
//

import Foundation
import Combine

@MainActor
final class GameSetupViewModel: ObservableObject {
    let context: GameSetupContext

    @Published var defaultGameMode: GameMode = .collaborative
    @Published var selectedGameTypes: Set<GameType> = [.licensePlate]
    @Published var includeUS: Bool = true
    @Published var includeCanada: Bool = true
    @Published var includeMexico: Bool = true
    @Published var includeUSTerritories: Bool = true
    @Published var includeDC: Bool = true
    @Published var includeCanadianTerritories: Bool = true

    @Published private(set) var errorMessage: String?
    @Published private(set) var isSubmitting: Bool = false
    @Published private(set) var isSendingInvites: Bool = false
    @Published private(set) var shouldPresentTripLimitPaywall = false
    @Published private(set) var selectableGameTypes: [GameType] = GameType.availableTypes
    /// Set when trip creation succeeded but one or more setup invites failed.
    @Published var showInvitePartialFailureAlert = false

    private let tripSessionRepository: TripSessionRepositoryProtocol
    private let gameInstanceRepository: GameInstanceRepositoryProtocol
    private let tripInviteRepository: TripInviteRepositoryProtocol
    private let lifecycleService: TripSessionLifecycleServiceProtocol
    private let gameInstanceLifecycleService: GameInstanceLifecycleServiceProtocol
    private let tripEntitlementGate: TripEntitlementGate
    private let authService: FirebaseAuthService
    private let newTripDefaultsStore: NewTripDefaultsStoring
    /// SRS L108 part 3: where the creator's per-trip settings are stored at Create.
    private let participantPrefsStore: TripParticipantPrefsStore
    /// Decided once when the screen opens. Existing games are never changed by it.
    private let competitiveModeAccess: CompetitiveModeAccess

    /// False for a guest and for a child with no family consent.
    var isCompetitiveModeAvailable: Bool {
        competitiveModeAccess == .allowed
    }

    /// Why Competitive is locked, already localized. Nil when it is allowed.
    var competitiveModeLockMessage: String? {
        switch competitiveModeAccess {
        case .allowed:
            return nil
        case .needsSignUp:
            return "Sign up to play Competitive.".localized
        case .needsFamily:
            return "Ask a parent to add you to their family to play Competitive.".localized
        }
    }

    /// The mode a new game gets. Collaborative when Competitive is locked.
    private var effectiveGameMode: GameMode {
        isCompetitiveModeAvailable ? defaultGameMode : .collaborative
    }

    var primaryActionTitle: String {
        if isSubmitting {
            if isSendingInvites {
                return "Sending invites...".localized
            }
            switch context {
            case .newTrip: return "Creating...".localized
            case .addToExistingTrip: return "Adding...".localized
            }
        }
        switch context {
        case .newTrip: return "Create".localized
        case .addToExistingTrip: return "Add Game".localized
        }
    }

    init(
        context: GameSetupContext,
        tripSessionRepository: TripSessionRepositoryProtocol,
        gameInstanceRepository: GameInstanceRepositoryProtocol,
        tripInviteRepository: TripInviteRepositoryProtocol = TripInviteRepository.shared,
        lifecycleService: TripSessionLifecycleServiceProtocol = TripSessionLifecycleService.shared,
        gameInstanceLifecycleService: GameInstanceLifecycleServiceProtocol = GameInstanceLifecycleService.shared,
        tripEntitlementGate: TripEntitlementGate = .shared,
        authService: FirebaseAuthService,
        newTripDefaultsStore: NewTripDefaultsStoring = UserDefaultsNewTripDefaultsStore(),
        competitiveModeAccess: CompetitiveModeAccess? = nil,
        participantPrefsStore: TripParticipantPrefsStore = .shared
    ) {
        self.context = context
        self.tripSessionRepository = tripSessionRepository
        self.gameInstanceRepository = gameInstanceRepository
        self.tripInviteRepository = tripInviteRepository
        self.lifecycleService = lifecycleService
        self.gameInstanceLifecycleService = gameInstanceLifecycleService
        self.tripEntitlementGate = tripEntitlementGate
        self.authService = authService
        self.newTripDefaultsStore = newTripDefaultsStore
        self.participantPrefsStore = participantPrefsStore
        self.competitiveModeAccess = competitiveModeAccess ?? CompetitiveModeAccessPolicy.access(
            accountState: FirebaseAccountStateProvider.shared.currentAccountState(for: authService.currentUser),
            childSessionState: ChildRestrictedModeService.shared.childSessionState
        )

        switch context {
        case .newTrip:
            applyNewTripDefaults(newTripDefaultsStore.load())
        case .addToExistingTrip:
            loadAddGameContext()
        }

        // Add Game copies the mode of the trip's earlier game. When Competitive is locked,
        // start from Collaborative instead.
        if !isCompetitiveModeAvailable {
            defaultGameMode = .collaborative
        }
    }

    func logSetupScreenAppeared() {
        switch context {
        case .newTrip:
            AnalyticsService.shared.log(.gameSetupOpened)
            AnalyticsService.shared.logScreenView(screenName: "game_setup")
        case .addToExistingTrip(let sessionId):
            AnalyticsService.shared.log(.gameSetupAddGameOpened(tripSessionId: sessionId.uuidString))
            AnalyticsService.shared.logScreenView(screenName: "game_setup_add_game")
        }
    }

    var enabledCountries: [PlateRegion.Country] {
        var list: [PlateRegion.Country] = []
        if includeUS { list.append(.unitedStates) }
        if includeCanada { list.append(.canada) }
        if includeMexico { list.append(.mexico) }
        return list
    }

    var canConfirm: Bool {
        !selectedGameTypes.isEmpty
            && selectedGameTypes.contains(where: { $0.isAvailable && selectableGameTypes.contains($0) })
            && !enabledCountries.isEmpty
    }

    var countryValidationMessage: String? {
        enabledCountries.isEmpty ? "Select at least one country.".localized : nil
    }

    var currentGameScopeOptions: GameDefaultScopeOptions {
        GameDefaultScopeOptions(
            includeUS: includeUS,
            includeCanada: includeCanada,
            includeMexico: includeMexico,
            includeUSTerritories: includeUSTerritories,
            includeDC: includeDC,
            includeCanadianTerritories: includeCanadianTerritories
        )
    }

    /// True when Game Options country/territory toggles match Settings → Game Defaults.
    var usesGameDefaultOptions: Bool {
        currentGameScopeOptions == newTripDefaultsStore.load().gameDefaultScopeOptions
    }

    func applyTerritoryGatingFromCountryToggles() {
        if !includeUS {
            includeUSTerritories = false
            includeDC = false
        }
        if !includeCanada {
            includeCanadianTerritories = false
        }
    }

    func toggleGameType(_ gameType: GameType) {
        guard selectableGameTypes.contains(gameType) else { return }
        if selectedGameTypes.contains(gameType) {
            selectedGameTypes.remove(gameType)
        } else {
            selectedGameTypes.insert(gameType)
        }
    }

    func clearError() {
        errorMessage = nil
    }

    func dismissInvitePartialFailureAlert() {
        showInvitePartialFailureAlert = false
    }

    func dismissTripLimitPaywall() {
        shouldPresentTripLimitPaywall = false
    }

    func setError(_ message: String) {
        errorMessage = message
    }

    func beginSubmitting() {
        isSubmitting = true
        isSendingInvites = false
        errorMessage = nil
        shouldPresentTripLimitPaywall = false
        showInvitePartialFailureAlert = false
    }

    func endSubmitting() {
        isSubmitting = false
        isSendingInvites = false
    }

    func createTrip() throws -> TripSession {
        guard case .newTrip(let draft) = context else {
            throw CombinedTripSetupError.couldNotAddGame
        }

        let types = Array(selectedGameTypes.filter { $0.isAvailable })
        guard !types.isEmpty else {
            throw CombinedTripSetupError.noGameTypesSelected
        }

        let createdBy = authService.currentUser?.firebaseUID ?? authService.currentUser?.id ?? "unknown"
        applyTerritoryGatingFromCountryToggles()

        let request = TripSessionCreationRequest(
            tripName: draft.tripName,
            gameTypes: types,
            defaultGameMode: effectiveGameMode,
            countryList: enabledCountries,
            territoryOptions: LicensePlateTerritoryOptions(
                includeUSTerritories: includeUSTerritories,
                includeCanadianTerritories: includeCanadianTerritories,
                includeDC: includeDC
            ),
            startTripRightAway: draft.startTripRightAway,
            tripSource: "trip_setup",
            createdBy: createdBy,
            // SRS L108 part 3: the New Trip screen's four per-trip switches are this trip's settings.
            creatorParticipantPrefs: draft.creatorParticipantPrefs
        )

        do {
            let result = try TripSessionFactory.create(
                request: request,
                tripSessionRepository: tripSessionRepository,
                gameInstanceRepository: gameInstanceRepository,
                lifecycleService: lifecycleService,
                tripEntitlementGate: tripEntitlementGate,
                user: authService.currentUser,
                participantPrefsStore: participantPrefsStore
            )
            // SRS L108 part 3: the two "Show my active trip" switches are phone-wide map display
            // values, as on Trip settings (`TripSettingsView` writes the same two keys). Written
            // only when the trip was created.
            newTripDefaultsStore.saveActiveTripMapDisplay(
                large: draft.showMyActiveTripOnLargeMap,
                small: draft.showMyActiveTripOnSmallMap
            )
            return result.session
        } catch let error as TripEntitlementGateError {
            // COPPA F-7 (FR-34, owner UX): the sheet slot always presents; child
            // sessions render the informational variant (no purchase UI) there.
            shouldPresentTripLimitPaywall = true
            throw error
        }
    }

    @discardableResult
    func addGame() throws -> GameInstance {
        guard case .addToExistingTrip(let sessionId) = context else {
            throw CombinedTripSetupError.couldNotAddGame
        }

        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }

        guard let session = try tripSessionRepository.session(byId: sessionId) else {
            throw CombinedTripSetupError.sessionNotFound
        }
        guard isTripCreator(for: session) else {
            throw CombinedTripSetupError.notTripCreator
        }
        if session.status == .ended || session.status == .cancelled {
            throw CombinedTripSetupError.tripTerminal
        }

        let countryList = enabledCountries
        guard !countryList.isEmpty else {
            throw CombinedTripSetupError.noCountriesSelected
        }

        applyTerritoryGatingFromCountryToggles()

        let games = try gameInstanceRepository.fetchByTripSession(sessionId: sessionId)
        let types = Array(selectedGameTypes.filter { $0.isAvailable && selectableGameTypes.contains($0) })
        guard !types.isEmpty else {
            throw CombinedTripSetupError.noGameTypesSelected
        }

        for type in types {
            try GameplayLifecycleRules.validateCanAddGame(ofType: type.rawValue, existingGames: games)
        }

        let template = games.first { $0.definitionId == GameType.licensePlate.rawValue }
        let lpConfig = CombinedGameAssembler.licensePlateConfig(
            from: countryList,
            territoryOptions: LicensePlateTerritoryOptions(
                includeUSTerritories: includeUSTerritories,
                includeCanadianTerritories: includeCanadianTerritories,
                includeDC: includeDC
            )
        )

        var choicesByGameType: [GameType: GameSetupChoice] = [:]
        for type in types {
            let existing = games.first { $0.definitionId == type.rawValue }
            choicesByGameType[type] = GameSetupChoice(
                gameType: type,
                gameMode: effectiveGameMode,
                teams: existing?.teams ?? template?.teams ?? []
            )
        }

        let config = CombinedGameConfiguration(enabledGameTypes: types)
        let assembled = CombinedGameAssembler.assemble(
            session: session,
            config: config,
            choicesByGameType: choicesByGameType,
            licensePlateConfig: lpConfig
        )
        guard let instance = assembled.first else {
            throw CombinedTripSetupError.couldNotAddGame
        }

        try gameInstanceRepository.create(instance: instance)

        let order = games.count + 1
        AnalyticsService.shared.log(.gameInstanceCreated(
            gameInstanceId: instance.id.uuidString,
            gameType: instance.definitionId,
            gameMode: instance.commonConfig.gameMode.rawValue,
            tripId: sessionId.uuidString,
            gameOrderInTrip: order
        ))

        if session.status == .active, session.startedAt != nil {
            do {
                try gameInstanceLifecycleService.startGame(sessionId: sessionId, gameInstanceId: instance.id)
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        Task { @MainActor in
            try? await TripCanonicalRemoteSyncService.shared.publishFullSession(sessionId: sessionId)
        }

        return instance
    }

    func publishCanonicalToRemote(session: TripSession) async {
        do {
            try await TripCanonicalRemoteSyncService.shared.publishFullSession(sessionId: session.id)
        } catch {
            #if DEBUG
            print("GameSetupViewModel: publishCanonicalToRemote failed: \(error)")
            #endif
        }
    }

    /// Sends deferred setup invites. Returns the number of failed sends. Does not roll back the trip.
    @discardableResult
    func sendSetupInvites(for session: TripSession) async -> Int {
        guard case .newTrip(let draft) = context else { return 0 }
        guard !draft.selectedPassengerIds.isEmpty else { return 0 }
        guard let fromUserId = authService.currentUser?.firebaseUID ?? authService.currentUser?.id else { return 0 }

        isSendingInvites = true
        defer { isSendingInvites = false }

        var failureCount = 0
        for toUserId in draft.selectedPassengerIds {
            do {
                _ = try await tripInviteRepository.sendTripInvite(
                    tripSessionId: session.id.uuidString,
                    tripName: session.name,
                    fromUserId: fromUserId,
                    toUserId: toUserId,
                    expiresAt: nil
                )
            } catch {
                failureCount += 1
                AnalyticsService.shared.log(.tripInviteSendFailed(
                    tripSessionId: session.id.uuidString,
                    error: CallableServerErrorText.analyticsDescription(of: error)
                ))
            }
        }
        return failureCount
    }

    private func loadAddGameContext() {
        guard case .addToExistingTrip(let sessionId) = context else { return }

        let games = (try? gameInstanceRepository.fetchByTripSession(sessionId: sessionId)) ?? []
        selectableGameTypes = GameType.availableTypes.filter { type in
            (try? GameplayLifecycleRules.validateCanAddGame(ofType: type.rawValue, existingGames: games)) != nil
        }
        selectedGameTypes = Set(selectableGameTypes.prefix(1))

        if let config = games.first(where: { $0.definitionId == GameType.licensePlate.rawValue })?.licensePlateConfig() {
            applyLicensePlateConfig(config)
            defaultGameMode = games.first(where: { $0.definitionId == GameType.licensePlate.rawValue })?.commonConfig.gameMode ?? .collaborative
        } else {
            applyNewTripDefaults(UserDefaultsNewTripDefaultsStore().load())
        }
    }

    private func applyLicensePlateConfig(_ config: LicensePlateGameConfig) {
        let countries = Set(config.selectedCountries)
        includeUS = countries.contains(.unitedStates)
        includeCanada = countries.contains(.canada)
        includeMexico = countries.contains(.mexico)
        includeUSTerritories = config.territoryOptions.includeUSTerritories
        includeDC = config.territoryOptions.includeDC
        includeCanadianTerritories = config.territoryOptions.includeCanadianTerritories
    }

    private func applyNewTripDefaults(_ defaults: NewTripDefaults) {
        let scope = defaults.gameDefaultScopeOptions
        includeUS = scope.includeUS
        includeCanada = scope.includeCanada
        includeMexico = scope.includeMexico
        includeUSTerritories = scope.includeUSTerritories
        includeDC = scope.includeDC
        includeCanadianTerritories = scope.includeCanadianTerritories
    }

    private func isTripCreator(for session: TripSession) -> Bool {
        let uid = authService.currentUser?.firebaseUID ?? authService.currentUser?.id
        guard let uid, let createdBy = session.createdBy else { return false }
        return createdBy == uid
    }
}
