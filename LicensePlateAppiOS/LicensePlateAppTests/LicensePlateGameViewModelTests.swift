//
//  LicensePlateGameViewModelTests.swift
//  LicensePlateAppTests
//
//  Step 6.8 — LicensePlateGameViewModel: startTrip, submitDiscovery, removeDiscovery, persistence failures.
//

import Foundation
import SwiftData
import Testing
@testable import LicensePlateApp

@MainActor
struct LicensePlateGameViewModelTests {

    private func makeSession(id: UUID = UUID(), startedAt: Date? = nil) -> TripSession {
        TripSession(
            id: id,
            name: "Test Trip",
            status: startedAt == nil ? .created : .active,
            createdAt: Date(),
            createdBy: "user1",
            startedAt: startedAt,
            participants: [TripParticipant(userId: "user1", role: .owner, joinedAt: Date())]
        )
    }

    private func makeGame(sessionId: UUID, lifecycleState: GameInstanceState = .created) -> GameInstance {
        var game = GameInstance(
            definitionId: GameType.licensePlate.rawValue,
            sessionId: sessionId,
            ruleSet: GameRuleSet(gameDefinitionId: "license_plate"),
            commonConfig: CommonGameConfig(lifecycleState: lifecycleState, configLocked: false, configLockReason: .none)
        )
        game.id = UUID()
        return game
    }

    @Test func startTripCallsLifecycleAndRefreshesSession() async throws {
        let sessionId = UUID()
        let session = makeSession(id: sessionId, startedAt: nil)
        var game = makeGame(sessionId: sessionId)
        game.id = UUID()

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        let syncCoordinator = MockSyncCoordinator()
        let recording = TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: syncCoordinator)
        let gameLifecycle = GameInstanceLifecycleService(
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            tripActivityEventRecording: recording
        )
        let lifecycleService = TripSessionLifecycleService(
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            tripActivityEventRecording: recording,
            gameInstanceLifecycleService: gameLifecycle
        )
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            // The default gate (`.shared`) reads TripSessionRepository.shared, which has no
            // ModelContext in a unit test and throws .noModelContext. Gate on this test's repo.
            tripEntitlementGate: TripEntitlementGate(
                tripSessionRepository: sessionRepo,
                entitlementService: EntitlementService(),
                analytics: AnalyticsLoggingSpy()
            ),
            tripActivityEventRecording: recording,
            authService: auth
        )

        try viewModel.startTrip()

        #expect(viewModel.currentSession.startedAt != nil)
        #expect(eventRepo.appendedEvents().contains { $0.kind == .tripStarted })
    }

    @Test func submitDiscoveryWithNoExistingReturnsSuccessAndAppendsEvent() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        let result = viewModel.submitDiscovery(regionID: "CA", inputMethod: .list)

        guard case .success = result else {
            Issue.record("Expected success, got \(result)")
            return
        }
        #expect(viewModel.foundRegions.contains { $0.regionID == "CA" })
        let regionFound = eventRepo.appendedEvents().last { $0.kind == .regionFound && $0.payload?[TripActivityEventPayloadKey.regionId] == "CA" }
        #expect(regionFound != nil)
        #expect(regionFound?.payload?[TripActivityEventPayloadKey.discoveryEventId] == regionFound?.id)
        #expect(regionFound?.payload?[TripActivityEventPayloadKey.xpDayKey] != nil)
        let hour = try #require(regionFound?.payload?[TripActivityEventPayloadKey.xpLocalHour])
        #expect(LocalHourKey.hour(from: hour) != nil, "\(hour)")
    }

    @Test func submitDiscoveryWhenOtherParticipantAlreadyFoundSoloReturnsRejectedInvalidParticipant() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        try eventRepo.append(TripActivityEvent(sessionId: sessionId, kind: .regionFound, actorId: "otherUser", payload: [
            TripActivityEventPayloadKey.regionId: "CA",
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: "otherUser",
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ]))
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        let result = viewModel.submitDiscovery(regionID: "CA", inputMethod: .list)

        guard case .rejectedInvalidParticipant = result else {
            Issue.record("Expected rejectedInvalidParticipant when other participant already found in solo, got \(result)")
            return
        }
        #expect(viewModel.rejectedInvalidParticipantMessage != nil)
        #expect(viewModel.rejectedDuplicateMessage == nil)
        #expect(eventRepo.appendedEvents().contains {
            $0.kind == .discoveryRejected
            && $0.payload?[TripActivityEventPayloadKey.regionId] == "CA"
            && $0.payload?[TripActivityEventPayloadKey.rejectionReason] == DiscoveryRejectionReason.rejectedInvalidParticipant.rawValue
            && $0.payload?[TripActivityEventPayloadKey.participantCount] == "1"
        })
        #expect(!eventRepo.appendedEvents().contains {
            $0.kind == .regionFound
            && $0.payload?[TripActivityEventPayloadKey.regionId] == "CA"
            && $0.payload?[TripActivityEventPayloadKey.participantId] == "user1"
        })
    }

    @Test func removeDiscoveryAppendsRegionRemovedAndRefreshesFoundRegions() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let findEventId = UUID().uuidString
        try eventRepo.append(TripActivityEvent(id: findEventId, sessionId: sessionId, kind: .regionFound, actorId: "user1", payload: [
            TripActivityEventPayloadKey.regionId: "CA",
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: "user1",
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ]))
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        #expect(viewModel.foundRegions.contains { $0.regionID == "CA" })
        viewModel.removeDiscovery(regionID: "CA")
        #expect(!viewModel.foundRegions.contains { $0.regionID == "CA" })
        let removed = eventRepo.appendedEvents().last { $0.kind == .regionRemoved }
        #expect(removed != nil)
        #expect(removed?.payload?[TripActivityEventPayloadKey.removedDiscoveryEventId] == findEventId)
    }

    /// Owner 2026-04-24 (5452cef8, Step 16.4): the "tap a different region first" retap block
    /// is switched off in `canSubmitDiscoveryTap` ("Not currently wanting to make you have to tap
    /// something else"). After a removal the same region can be tapped again at once, with no
    /// hint toast. Was `removalArmsCooldownAndImmediateRetapIsBlocked`, which expected the block.
    /// The cooldown service's own rule stays covered by RegionRemovalCooldownServiceTests.
    @Test func removalDoesNotBlockImmediateRetap() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let findEventId = UUID().uuidString
        try eventRepo.append(TripActivityEvent(id: findEventId, sessionId: sessionId, kind: .regionFound, actorId: "user1", payload: [
            TripActivityEventPayloadKey.regionId: "CA",
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: "user1",
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ]))
        let cooldown = RegionRemovalCooldownService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            regionRemovalCooldownService: cooldown,
            authService: auth
        )

        #expect(viewModel.removeDiscovery(regionID: "CA") == true)
        // Arm the cooldown as a confirmed removal would (`removeDiscovery` alone never arms it), so
        // this test fails if the retap block is ever switched back on in `canSubmitDiscoveryTap`.
        cooldown.registerConfirmedRemoval(regionId: "CA")
        #expect(cooldown.shouldBlockTap(regionId: "CA") == true)
        #expect(viewModel.canSubmitDiscoveryTap(regionID: "CA") == true)
        #expect(viewModel.blockedRetapMessage == nil) // retap hint toast copy disabled
        #expect(eventRepo.appendedEvents().filter { $0.kind == .regionFound && $0.payload?[TripActivityEventPayloadKey.regionId] == "CA" }.count == 1)
    }

    /// Same owner choice as `removalDoesNotBlockImmediateRetap`: with the retap block switched
    /// off, neither the removed region nor a different one is blocked, before or after the other
    /// is tapped. Was `tappingDifferentRegionClearsCooldownBlock`, which expected the removed
    /// region to be blocked until a different one was tapped.
    @Test func retapAfterRemovalIsAllowedForAnyRegion() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let findEventId = UUID().uuidString
        try eventRepo.append(TripActivityEvent(id: findEventId, sessionId: sessionId, kind: .regionFound, actorId: "user1", payload: [
            TripActivityEventPayloadKey.regionId: "CA",
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: "user1",
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ]))
        let cooldown = RegionRemovalCooldownService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            regionRemovalCooldownService: cooldown,
            authService: auth
        )

        #expect(viewModel.removeDiscovery(regionID: "CA") == true)
        // Arm the cooldown as a confirmed removal would (`removeDiscovery` alone never arms it), so
        // this test fails if the retap block is ever switched back on in `canSubmitDiscoveryTap`.
        cooldown.registerConfirmedRemoval(regionId: "CA")
        #expect(cooldown.shouldBlockTap(regionId: "CA") == true)
        #expect(viewModel.canSubmitDiscoveryTap(regionID: "CA") == true)
        #expect(viewModel.canSubmitDiscoveryTap(regionID: "NV") == true)
        #expect(viewModel.canSubmitDiscoveryTap(regionID: "CA") == true)
    }

    @Test func submitDiscoveryCollaborativeMultiplayerSecondFinderAppendsAndReplayShowsTwo() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "Family",
            status: .active,
            createdAt: Date(),
            createdBy: "user1",
            startedAt: Date(),
            participants: [
                TripParticipant(userId: "user1", role: .owner, joinedAt: Date()),
                TripParticipant(userId: "user2", role: .member, joinedAt: Date())
            ]
        )
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId
        game.commonConfig.gameMode = .collaborative

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let recording = TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator())

        let auth1 = FirebaseAuthService()
        auth1.currentUser = AppUser(id: "user1", userName: "A", firebaseUID: "user1")
        let vm1 = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: recording,
            authService: auth1
        )
        guard case .success = vm1.submitDiscovery(regionID: "us-ca", inputMethod: .list) else {
            Issue.record("Expected first find success")
            return
        }

        let auth2 = FirebaseAuthService()
        auth2.currentUser = AppUser(id: "user2", userName: "B", firebaseUID: "user2")
        let vm2 = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: recording,
            authService: auth2
        )
        guard case .success = vm2.submitDiscovery(regionID: "us-ca", inputMethod: .list) else {
            Issue.record("Expected second collaborative find success")
            return
        }

        let discoveries = try eventRepo.discoveries(sessionId: sessionId, gameInstanceId: gameId)
        #expect(discoveries.count == 2)
        #expect(Set(discoveries.map(\.participantId)) == Set(["user1", "user2"]))
        #expect(vm2.foundRegions.contains { $0.regionID == "us-ca" })
    }

    @Test func submitDiscoveryCompetitiveSecondFinderRejectedAndDuplicateListUpdates() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "Competitive Trip",
            status: .active,
            createdAt: Date(),
            createdBy: "user1",
            startedAt: Date(),
            participants: [
                TripParticipant(userId: "user1", role: .owner, joinedAt: Date()),
                TripParticipant(userId: "user2", role: .member, joinedAt: Date())
            ]
        )
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId
        game.commonConfig.gameMode = .competitive

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        try eventRepo.append(TripActivityEvent(id: "find-1", sessionId: sessionId, kind: .regionFound, actorId: "user1", payload: [
            TripActivityEventPayloadKey.regionId: "us-ca",
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: "user1",
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ]))

        let lifecycleService = MockTripSessionLifecycleService()
        let recording = TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator())
        let auth2 = FirebaseAuthService()
        auth2.currentUser = AppUser(id: "user2", userName: "B", firebaseUID: "user2")

        let vm2 = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: recording,
            authService: auth2
        )

        let result = vm2.submitDiscovery(regionID: "us-ca", inputMethod: .list)
        guard case .rejectedDuplicate = result else {
            Issue.record("Expected rejectedDuplicate for competitive second finder")
            return
        }

        let rejections = eventRepo.appendedEvents().filter { $0.kind == .discoveryRejected }
        #expect(rejections.count == 1)
        #expect(rejections[0].payload?[TripActivityEventPayloadKey.rejectionReason] == DiscoveryRejectionReason.rejectedDuplicate.rawValue)

        let discoveries = try eventRepo.discoveries(sessionId: sessionId, gameInstanceId: gameId)
        #expect(discoveries.count == 1)
        #expect(vm2.myDuplicateRejections.count == 1)
        #expect(vm2.myDuplicateRejections[0].targetId == "us-ca")
    }

    @Test func removeDiscoveryCollaborativeRemovesOnlyCurrentUserFind() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = TripSession(
            id: sessionId,
            name: "Family",
            status: .active,
            createdAt: Date(),
            createdBy: "user1",
            startedAt: Date(),
            participants: [
                TripParticipant(userId: "user1", role: .owner, joinedAt: Date()),
                TripParticipant(userId: "user2", role: .member, joinedAt: Date())
            ]
        )
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId
        game.commonConfig.gameMode = .collaborative

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let id1 = "find-user1"
        let id2 = "find-user2"
        try eventRepo.append(TripActivityEvent(id: id1, sessionId: sessionId, kind: .regionFound, actorId: "user1", payload: [
            TripActivityEventPayloadKey.regionId: "us-ca",
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: "user1",
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ]))
        try eventRepo.append(TripActivityEvent(id: id2, sessionId: sessionId, kind: .regionFound, actorId: "user2", payload: [
            TripActivityEventPayloadKey.regionId: "us-ca",
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: "user2",
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ]))

        let lifecycleService = MockTripSessionLifecycleService()
        let recording = TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator())
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "A", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: recording,
            authService: auth
        )

        #expect(viewModel.foundRegions.contains { $0.regionID == "us-ca" })
        viewModel.removeDiscovery(regionID: "us-ca")

        let discoveries = try eventRepo.discoveries(sessionId: sessionId, gameInstanceId: gameId)
        #expect(discoveries.count == 1)
        #expect(discoveries[0].participantId == "user2")
        #expect(viewModel.foundRegions.contains { $0.regionID == "us-ca" })
        #expect(viewModel.foundRegions.first?.foundBy == "user2")
    }

    @Test func updateTripNameWhenSaveThrowsSetsErrorMessageAndKeepsInMemoryName() async throws {
        let sessionId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = UUID()

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        sessionRepo.shouldThrow = true
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        viewModel.updateTripName("New Name")

        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.currentSession.name == "New Name")
    }

    @Test func saveSessionWhenSaveThrowsSetsErrorMessage() async throws {
        let sessionId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = UUID()

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        sessionRepo.shouldThrow = true
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        viewModel.saveSession()

        #expect(viewModel.errorMessage != nil)
    }

    @Test func setErrorAndClearErrorUpdateErrorMessage() async throws {
        let sessionId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = UUID()

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        viewModel.setError("test error")
        #expect(viewModel.errorMessage == "test error")

        viewModel.clearError()
        #expect(viewModel.errorMessage == nil)
    }

    @Test func submitDiscoveryWhenAppendThrowsReturnsFailure() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeGame(sessionId: sessionId, lifecycleState: .started)
        game.id = gameId

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        let eventRepo = MockTripActivityEventRepository()
        eventRepo.shouldThrow = true
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        let result = viewModel.submitDiscovery(regionID: "CA", inputMethod: .list)

        guard case .failure(let error) = result else {
            Issue.record("Expected failure when append throws, got \(result)")
            return
        }
        #expect((error as NSError).domain == "MockTripActivityEventRepository")
    }

    @Test func commitLicensePlateScopeDraftPersistsCountriesAndTerritories() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: nil)
        var game = makeGame(sessionId: sessionId, lifecycleState: .created)
        game.id = gameId
        let initial = LicensePlateGameConfig(
            selectedCountriesRawValues: [PlateRegion.Country.unitedStates.rawValue],
            territoryOptions: LicensePlateTerritoryOptions(includeUSTerritories: false, includeCanadianTerritories: false, includeDC: true)
        )
        game.gameSpecificPayloadData = try JSONEncoder().encode(initial)

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        try gameRepo.create(instance: game)
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        // Since a8c351c0 (2026-07-29) only the trip creator may change the game's scope;
        // anyone else's draft is dropped. The session is created by "user1".
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        viewModel.beginLicensePlateScopeDraft()
        guard let draft = viewModel.licensePlateScopeDraft else {
            Issue.record("Expected license plate scope draft")
            return
        }
        draft.includeCanada = true
        draft.includeCanadianTerritories = true
        try viewModel.commitLicensePlateScopeDraft()

        #expect(viewModel.licensePlateScopeDraft == nil)
        let decoded = game.licensePlateConfig()
        #expect(decoded?.selectedCountries.contains(.unitedStates) == true)
        #expect(decoded?.selectedCountries.contains(.canada) == true)
        #expect(decoded?.territoryOptions.includeCanadianTerritories == true)
    }

    @Test func commitLicensePlateScopeDraftNormalizesTerritoriesForMexicoOnly() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: nil)
        var game = makeGame(sessionId: sessionId, lifecycleState: .created)
        game.id = gameId
        let initial = LicensePlateGameConfig(
            selectedCountriesRawValues: [
                PlateRegion.Country.unitedStates.rawValue,
                PlateRegion.Country.canada.rawValue,
                PlateRegion.Country.mexico.rawValue
            ],
            territoryOptions: LicensePlateTerritoryOptions()
        )
        game.gameSpecificPayloadData = try JSONEncoder().encode(initial)

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        try gameRepo.create(instance: game)
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        // Since a8c351c0 (2026-07-29) only the trip creator may change the game's scope;
        // anyone else's draft is dropped. The session is created by "user1".
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        viewModel.beginLicensePlateScopeDraft()
        guard let draft = viewModel.licensePlateScopeDraft else {
            Issue.record("Expected license plate scope draft")
            return
        }
        draft.includeUS = false
        draft.includeCanada = false
        draft.includeMexico = true
        draft.includeUSTerritories = true
        draft.includeDC = true
        draft.includeCanadianTerritories = true
        draft.applyParentGating()
        try viewModel.commitLicensePlateScopeDraft()

        let decoded = game.licensePlateConfig()
        #expect(decoded?.selectedCountries == [.mexico])
        #expect(decoded?.territoryOptions.includeUSTerritories == false)
        #expect(decoded?.territoryOptions.includeDC == false)
        #expect(decoded?.territoryOptions.includeCanadianTerritories == false)
    }

    /// a8c351c0 (2026-07-29): only the trip creator may change the game's shared scope. A
    /// passenger's draft is dropped on commit and the game's stored config stays as it was.
    @Test func commitLicensePlateScopeDraftByPassengerIsDroppedAndScopeUnchanged() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: nil)
        var game = makeGame(sessionId: sessionId, lifecycleState: .created)
        game.id = gameId
        let initial = LicensePlateGameConfig(
            selectedCountriesRawValues: [PlateRegion.Country.unitedStates.rawValue],
            territoryOptions: LicensePlateTerritoryOptions(includeUSTerritories: false, includeCanadianTerritories: false, includeDC: true)
        )
        let initialData = try JSONEncoder().encode(initial)
        game.gameSpecificPayloadData = initialData

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        try gameRepo.create(instance: game)
        let eventRepo = MockTripActivityEventRepository()
        let lifecycleService = MockTripSessionLifecycleService()
        let auth = FirebaseAuthService()
        // The session is created by "user1"; "user2" is a passenger.
        auth.currentUser = AppUser(id: "user2", userName: "P", firebaseUID: "user2")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: lifecycleService,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        #expect(viewModel.isTripCreator == false)
        viewModel.beginLicensePlateScopeDraft()
        guard let draft = viewModel.licensePlateScopeDraft else {
            Issue.record("Expected license plate scope draft")
            return
        }
        draft.includeCanada = true
        draft.includeCanadianTerritories = true
        try viewModel.commitLicensePlateScopeDraft()

        #expect(viewModel.licensePlateScopeDraft == nil)
        #expect(game.gameSpecificPayloadData == initialData)
        let decoded = game.licensePlateConfig()
        #expect(decoded?.selectedCountries == [.unitedStates])
        #expect(decoded?.territoryOptions.includeCanadianTerritories == false)
    }

    @Test func gameCompletionAnalyticsGateLogsOnlyWhenCrossingGoal() {
        #expect(GameCompletionAnalyticsGate.shouldLogGameInstanceCompleted(countBefore: 0, countAfter: 1, goal: 1))
        #expect(GameCompletionAnalyticsGate.shouldLogGameInstanceCompleted(countBefore: 49, countAfter: 50, goal: 50))
        #expect(!GameCompletionAnalyticsGate.shouldLogGameInstanceCompleted(countBefore: 0, countAfter: 0, goal: 5))
        #expect(!GameCompletionAnalyticsGate.shouldLogGameInstanceCompleted(countBefore: 0, countAfter: 1, goal: 0))
        #expect(!GameCompletionAnalyticsGate.shouldLogGameInstanceCompleted(countBefore: 50, countAfter: 51, goal: 50))
    }

    private func makeCanadaProvincesOnlyGame(sessionId: UUID, gameId: UUID) throws -> GameInstance {
        let lpConfig = LicensePlateGameConfig(
            selectedCountriesRawValues: [PlateRegion.Country.canada.rawValue],
            territoryOptions: LicensePlateTerritoryOptions(
                includeUSTerritories: false,
                includeCanadianTerritories: false,
                includeDC: false
            )
        )
        let payloadData = try JSONEncoder().encode(lpConfig)
        var game = GameInstance(
            id: gameId,
            definitionId: GameType.licensePlate.rawValue,
            sessionId: sessionId,
            ruleSet: GameRuleSet(gameDefinitionId: GameType.licensePlate.rawValue),
            commonConfig: CommonGameConfig(lifecycleState: .started, configLocked: false, configLockReason: .none),
            gameSpecificPayloadType: GameType.licensePlate.rawValue,
            gameSpecificPayloadVersion: "1",
            gameSpecificPayloadData: payloadData
        )
        return game
    }

    @Test func submitDiscoveryRejectsCanadianTerritoryWhenTerritoriesOff() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        let game = try makeCanadaProvincesOnlyGame(sessionId: sessionId, gameId: gameId)

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(
                tripActivityEventRepository: eventRepo,
                syncCoordinator: MockSyncCoordinator()
            ),
            authService: auth
        )

        let result = viewModel.submitDiscovery(regionID: "ca-yt", inputMethod: .list)
        guard case .rejectedOutOfScope = result else {
            Issue.record("Expected rejectedOutOfScope, got \(result)")
            return
        }
        #expect(eventRepo.appendedEvents().contains { $0.kind == .regionFound } == false)
        #expect(viewModel.foundRegions.isEmpty)
    }

    @Test func fullClearIgnoresOutOfScopeTerritoriesTowardGoal() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        let game = try makeCanadaProvincesOnlyGame(sessionId: sessionId, gameId: gameId)

        let provinces = ["ca-ab", "ca-bc", "ca-mb", "ca-nb", "ca-nl", "ca-ns", "ca-on", "ca-pe", "ca-qc"]
        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        for regionId in provinces {
            try eventRepo.append(TripActivityEvent(
                sessionId: sessionId,
                kind: .regionFound,
                actorId: "user1",
                payload: [
                    TripActivityEventPayloadKey.regionId: regionId,
                    TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
                    TripActivityEventPayloadKey.participantId: "user1",
                    TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
                ]
            ))
        }
        // Unscoped would be 10 with territory, but territory is out of scope.
        try eventRepo.append(TripActivityEvent(
            sessionId: sessionId,
            kind: .regionFound,
            actorId: "user1",
            payload: [
                TripActivityEventPayloadKey.regionId: "ca-nt",
                TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
                TripActivityEventPayloadKey.participantId: "user1",
                TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
            ]
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let mockGameLifecycle = MockGameInstanceLifecycleService()
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            gameInstanceLifecycleService: mockGameLifecycle,
            tripActivityEventRecording: TripActivityEventRecordingService(
                tripActivityEventRepository: eventRepo,
                syncCoordinator: MockSyncCoordinator()
            ),
            authService: auth
        )
        viewModel.refreshFoundRegions()

        // Still one province short of goal 10; territory must not complete the game.
        #expect(mockGameLifecycle.markGameFullClearCallCount == 0)
        #expect(mockGameLifecycle.endGameCallCount == 0)

        let result = viewModel.submitDiscovery(regionID: "ca-sk", inputMethod: .list)
        guard case .success = result else {
            Issue.record("Expected success for last province, got \(result)")
            return
        }
        #expect(mockGameLifecycle.markGameFullClearCallCount == 1)
        #expect(mockGameLifecycle.endGameCallCount == 1)
    }

    // MARK: - Step 13.2 fairness watermark + backlog

    private func makeCompetitiveStartedGame(gameId: UUID, sessionId: UUID) -> GameInstance {
        GameInstance(
            id: gameId,
            definitionId: GameType.licensePlate.rawValue,
            sessionId: sessionId,
            ruleSet: GameRuleSet(gameDefinitionId: "license_plate"),
            commonConfig: CommonGameConfig(lifecycleState: .started, gameMode: .competitive, configLocked: false, configLockReason: .none)
        )
    }

    private func fairnessLateCompetitivePayload(gameId: UUID, regionId: String, participantId: String, firstFinder: String) -> [String: String] {
        [
            TripActivityEventPayloadKey.regionId: regionId,
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: participantId,
            TripActivityEventPayloadKey.rejectionReason: DiscoveryRejectionReason.serverRejectedLateCompetitive.rawValue,
            TripActivityEventPayloadKey.firstFinderParticipantId: firstFinder,
        ]
    }

    /// Solo trip avoids Firebase merge/push in VM init; competitive + `fairnessUiLastAckAt` filters `discovery_rejected` backlog.
    @Test func applyFairnessToastBacklogSkipsRejectionsAtOrBeforeWatermark() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeCompetitiveStartedGame(gameId: gameId, sessionId: sessionId)
        let tWatermark = Date(timeIntervalSince1970: 200)
        game.fairnessUiLastAckAt = tWatermark

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        let tOld = Date(timeIntervalSince1970: 100)
        let tNew = Date(timeIntervalSince1970: 300)
        try eventRepo.append(TripActivityEvent(
            id: "rej-old",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: tOld,
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-wa", participantId: "user1", firstFinder: "user2")
        ))
        try eventRepo.append(TripActivityEvent(
            id: "rej-new",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: tNew,
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-fl", participantId: "user1", firstFinder: "user2")
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        await viewModel.applyFairnessToastBacklogFromEventLog()

        #expect(viewModel.fairnessToasts.count == 1)
        #expect(viewModel.fairnessToasts[0].message.contains("Florida"))
    }

    @Test func applyFairnessToastBacklogPresentsOldestRejectionFirst() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        let game = makeCompetitiveStartedGame(gameId: gameId, sessionId: sessionId)

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()

        try eventRepo.append(TripActivityEvent(
            id: "rej-ca",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: Date(timeIntervalSince1970: 300),
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-ca", participantId: "user1", firstFinder: "user2")
        ))
        try eventRepo.append(TripActivityEvent(
            id: "rej-tx",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: Date(timeIntervalSince1970: 100),
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-tx", participantId: "user1", firstFinder: "user2")
        ))
        try eventRepo.append(TripActivityEvent(
            id: "rej-ny",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: Date(timeIntervalSince1970: 200),
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-ny", participantId: "user1", firstFinder: "user2")
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        await viewModel.applyFairnessToastBacklogFromEventLog()

        #expect(viewModel.fairnessToasts.count == 3)
        #expect(viewModel.fairnessToasts[0].message.contains("Texas"))
        #expect(viewModel.fairnessToasts[1].message.contains("New York"))
        #expect(viewModel.fairnessToasts[2].message.contains("California"))
    }

    @Test func applyFairnessToastBacklogDoesNotAdvanceWatermarkUntilToastTapAck() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeCompetitiveStartedGame(gameId: gameId, sessionId: sessionId)
        game.fairnessUiLastAckAt = nil

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        try eventRepo.append(TripActivityEvent(
            id: "rej-a",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: t1,
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-az", participantId: "user1", firstFinder: "user2")
        ))
        try eventRepo.append(TripActivityEvent(
            id: "rej-b",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: t2,
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-nm", participantId: "user1", firstFinder: "user2")
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        await viewModel.applyFairnessToastBacklogFromEventLog()

        #expect(viewModel.fairnessToasts.count == 2)
        let persisted = try #require(try gameRepo.instance(byId: gameId))
        #expect(persisted.fairnessUiLastAckAt == nil)

        let toastId = try #require(viewModel.fairnessToasts.last?.id)
        viewModel.clearFairnessToast(id: toastId)
        try await Task.sleep(nanoseconds: 100_000_000)

        let persistedAfterAck = try #require(try gameRepo.instance(byId: gameId))
        #expect(persistedAfterAck.fairnessUiLastAckAt == t2)
    }

    @Test func fairnessToastBacklogReshowsOnReenterUntilAck() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeCompetitiveStartedGame(gameId: gameId, sessionId: sessionId)
        game.fairnessUiLastAckAt = nil

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        try eventRepo.append(TripActivityEvent(
            id: "rej-only",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: Date(timeIntervalSince1970: 1_500),
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-or", participantId: "user1", firstFinder: "user2")
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")

        let vmFirstEntry = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )
        await vmFirstEntry.applyFairnessToastBacklogFromEventLog()
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(vmFirstEntry.fairnessToasts.count == 1)

        let vmSecondEntry = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )
        // Init schedules backlog apply asynchronously; wait so we assert after it runs (avoids racing `isApplyingFairnessToastBacklog`).
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(vmSecondEntry.fairnessToasts.count == 1)
    }

    @Test func endTripClearsFairnessToasts() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeCompetitiveStartedGame(gameId: gameId, sessionId: sessionId)
        game.fairnessUiLastAckAt = nil

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        try eventRepo.append(TripActivityEvent(
            id: "rej-end",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: Date(timeIntervalSince1970: 900),
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-ut", participantId: "user1", firstFinder: "user2")
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        await viewModel.applyFairnessToastBacklogFromEventLog()
        #expect(viewModel.fairnessToasts.count == 1)

        try viewModel.endTrip()
        #expect(viewModel.fairnessToasts.isEmpty)
    }

    @Test func deleteTripClearsFairnessToasts() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeCompetitiveStartedGame(gameId: gameId, sessionId: sessionId)
        game.fairnessUiLastAckAt = nil

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        try eventRepo.append(TripActivityEvent(
            id: "rej-cancel",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: Date(timeIntervalSince1970: 800),
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-nv", participantId: "user1", firstFinder: "user2")
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        await viewModel.applyFairnessToastBacklogFromEventLog()
        #expect(viewModel.fairnessToasts.count == 1)

        try viewModel.deleteTrip()
        #expect(viewModel.fairnessToasts.isEmpty)
    }

    @Test func resetGameClearsFairnessToasts() async throws {
        let sessionId = UUID()
        let gameId = UUID()
        let session = makeSession(id: sessionId, startedAt: Date())
        var game = makeCompetitiveStartedGame(gameId: gameId, sessionId: sessionId)
        game.fairnessUiLastAckAt = nil

        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        try eventRepo.append(TripActivityEvent(
            id: "rej-reset",
            sessionId: sessionId,
            kind: .discoveryRejected,
            timestamp: Date(timeIntervalSince1970: 700),
            actorId: "user1",
            payload: fairnessLateCompetitivePayload(gameId: gameId, regionId: "us-id", participantId: "user1", firstFinder: "user2")
        ))

        let auth = FirebaseAuthService()
        auth.currentUser = AppUser(id: "user1", userName: "U", firebaseUID: "user1")
        let mockGameLifecycle = MockGameInstanceLifecycleService()
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            gameInstanceLifecycleService: mockGameLifecycle,
            tripActivityEventRecording: TripActivityEventRecordingService(tripActivityEventRepository: eventRepo, syncCoordinator: MockSyncCoordinator()),
            authService: auth
        )

        await viewModel.applyFairnessToastBacklogFromEventLog()
        #expect(viewModel.fairnessToasts.count == 1)

        try viewModel.resetGame()
        #expect(viewModel.fairnessToasts.isEmpty)
        #expect(mockGameLifecycle.resetGameCallCount == 1)
    }

    // MARK: - Voice input (SRS L11, 1 of 3): the decision moved out of LicensePlateGameView.
    // A test named QUIRK_… pins today's behaviour on purpose; commit 2 of L11 may flip it.

    private struct VoiceHarness {
        let viewModel: LicensePlateGameViewModel
        let sessionRepo: MockTripSessionRepository
        let eventRepo: MockTripActivityEventRepository
    }

    private func makeVoiceHarness(
        session: TripSession,
        game: GameInstance,
        currentUser: AppUser? = AppUser(id: "user1", userName: "U", firebaseUID: "user1"),
        seededEvents: [TripActivityEvent] = []
    ) -> VoiceHarness {
        let sessionRepo = MockTripSessionRepository()
        sessionRepo.seed(session)
        let gameRepo = MockGameInstanceRepository()
        gameRepo.seed(game)
        let eventRepo = MockTripActivityEventRepository()
        for event in seededEvents {
            try? eventRepo.append(event)
        }
        let auth = FirebaseAuthService()
        auth.currentUser = currentUser
        let viewModel = LicensePlateGameViewModel(
            session: session,
            game: game,
            tripSessionRepository: sessionRepo,
            gameInstanceRepository: gameRepo,
            tripActivityEventRepository: eventRepo,
            lifecycleService: MockTripSessionLifecycleService(),
            tripActivityEventRecording: TripActivityEventRecordingService(
                tripActivityEventRepository: eventRepo,
                syncCoordinator: MockSyncCoordinator()
            ),
            authService: auth
        )
        return VoiceHarness(viewModel: viewModel, sessionRepo: sessionRepo, eventRepo: eventRepo)
    }

    /// Started trip, started game with no license-plate config (all 101 regions in scope).
    private func makePlayingVoiceHarness() -> VoiceHarness {
        let sessionId = UUID()
        return makeVoiceHarness(
            session: makeSession(id: sessionId, startedAt: Date()),
            game: makeGame(sessionId: sessionId, lifecycleState: .started)
        )
    }

    private func region(_ id: String) throws -> PlateRegion {
        try #require(PlateRegion.all.first { $0.id == id })
    }

    @Test func voiceIgnoredWhenGameNotPlaying() throws {
        let sessionId = UUID()
        let harness = makeVoiceHarness(
            session: makeSession(id: sessionId, startedAt: nil),
            game: makeGame(sessionId: sessionId, lifecycleState: .created)
        )
        #expect(harness.viewModel.isGamePlayActive == false)
        #expect(harness.viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .notPlaying)
        #expect(harness.eventRepo.appendedEvents().isEmpty)
    }

    @Test func voiceEmptyTextIgnored() {
        let viewModel = makePlayingVoiceHarness().viewModel
        #expect(viewModel.voiceCaptureOutcome(heardText: "   ", skipConfirmation: false) == .emptyText)
        #expect(viewModel.voiceCaptureOutcome(heardText: "", skipConfirmation: false) == .emptyText)
    }

    /// The view model only decides; the add goes through the view's `setFound` → `submitDiscovery`.
    @Test func voiceMatchAsksToConfirm() throws {
        let harness = makePlayingVoiceHarness()
        let outcome = harness.viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false)
        #expect(outcome == .askToConfirm(try region("us-oh")))
        #expect(harness.eventRepo.appendedEvents().isEmpty)
    }

    @Test func voiceMatchAddsNowWhenSkipOn() throws {
        let harness = makePlayingVoiceHarness()
        let outcome = harness.viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: true)
        #expect(outcome == .addNow(try region("us-oh")))
        #expect(harness.eventRepo.appendedEvents().isEmpty)
    }

    /// The skip preference is read only when a not-yet-found match exists (as the game screen did).
    @Test func voiceSkipPreferenceReadOnlyForANewMatch() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        var reads = 0
        func skip() -> Bool { reads += 1; return false }
        _ = viewModel.voiceCaptureOutcome(heardText: "hello", skipConfirmation: skip())
        #expect(reads == 0)
        guard case .success = viewModel.submitDiscovery(regionID: "us-tx", inputMethod: .list) else {
            Issue.record("Expected success")
            return
        }
        _ = viewModel.voiceCaptureOutcome(heardText: "Texas", skipConfirmation: skip())
        #expect(reads == 0)
        _ = viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: skip())
        #expect(reads == 1)
    }

    @Test func voiceAlreadyFoundIsReported() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        guard case .success = viewModel.submitDiscovery(regionID: "us-oh", inputMethod: .list) else {
            Issue.record("Expected success")
            return
        }
        #expect(viewModel.isRegionShownAsFound("us-oh"))
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: true) == .alreadyFound(try region("us-oh")))
    }

    /// The guard keeps the last phrase until an add completes (the view's 0.5 s reset) or the
    /// player presses Cancel (since 2 of 3): "ohio " after "Ohio" is the same phrase once
    /// lowercased and trimmed, so it is skipped. Visible only after a no-match or an already-found
    /// match, where nothing would happen anyway.
    @Test func QUIRK_voiceSamePhraseSkippedUntilReset() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(try region("us-oh")))
        #expect(viewModel.voiceCaptureOutcome(heardText: "ohio ", skipConfirmation: false) == .repeatedText)
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .repeatedText)
    }

    @Test func voiceRepeatGuardAlsoAfterNoMatch() {
        let viewModel = makePlayingVoiceHarness().viewModel
        #expect(viewModel.voiceCaptureOutcome(heardText: "hello", skipConfirmation: false) == .noMatch)
        #expect(viewModel.voiceCaptureOutcome(heardText: "hello", skipConfirmation: false) == .repeatedText)
    }

    @Test func voiceResetAllowsSamePhraseAgain() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        let ohio = try region("us-oh")
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(ohio))
        viewModel.resetVoiceRepeatGuard()
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(ohio))
    }

    /// SRS L11, 2 of 3: Cancel clears the repeat guard at once, so the same name asks again.
    /// On the device: say "Ohio", press Cancel, say "Ohio" again → the dialog shows again.
    @Test func voiceCancelLetsSamePhraseAskAgain() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        let ohio = try region("us-oh")
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(ohio))
        viewModel.voiceConfirmationDismissed()
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(ohio))
        // Without a Cancel in between, the repeat is still skipped.
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .repeatedText)
    }

    /// SRS L11, 2 of 3 fix: after Cancel the game screen empties the heard text, so a re-run the
    /// player did not start (a late recognizer result, a tab switch) reads empty text: no dialog,
    /// and the guard stays clear, so saying the name again still asks.
    @Test func voiceStrayRerunAfterCancelDoesNothing() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        let ohio = try region("us-oh")
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(ohio))
        viewModel.voiceConfirmationDismissed()
        #expect(viewModel.voiceCaptureOutcome(heardText: "", skipConfirmation: false) == .emptyText)
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(ohio))
    }

    /// SRS L11, 2 of 3: the voice decision uses the corrected matcher, so a find of
    /// West Virginia is reported as already found (it used to give Virginia's dialog).
    @Test func voiceWestVirginiaAlreadyFoundIsReported() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        guard case .success = viewModel.submitDiscovery(regionID: "us-wv", inputMethod: .list) else {
            Issue.record("Expected success")
            return
        }
        #expect(viewModel.voiceCaptureOutcome(heardText: "West Virginia", skipConfirmation: false) == .alreadyFound(try region("us-wv")))
    }

    @Test func voiceDifferentPhraseNotBlocked() throws {
        let viewModel = makePlayingVoiceHarness().viewModel
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(try region("us-oh")))
        #expect(viewModel.voiceCaptureOutcome(heardText: "Texas", skipConfirmation: false) == .askToConfirm(try region("us-tx")))
    }

    /// The play check comes before the guard, so text heard while not playing does not block it later.
    @Test func voiceNotPlayingDoesNotArmGuard() throws {
        let sessionId = UUID()
        let harness = makeVoiceHarness(
            session: makeSession(id: sessionId, startedAt: nil),
            game: makeGame(sessionId: sessionId, lifecycleState: .started)
        )
        #expect(harness.viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .notPlaying)

        harness.sessionRepo.seed(makeSession(id: sessionId, startedAt: Date()))
        harness.viewModel.refreshSession()
        #expect(harness.viewModel.isGamePlayActive)
        #expect(harness.viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .askToConfirm(try region("us-oh")))
    }

    @Test func voiceUsesGameScope() throws {
        let sessionId = UUID()
        let game = try makeCanadaProvincesOnlyGame(sessionId: sessionId, gameId: UUID())
        let viewModel = makeVoiceHarness(session: makeSession(id: sessionId, startedAt: Date()), game: game).viewModel
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .noMatch)
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ontario", skipConfirmation: false) == .askToConfirm(try region("ca-on")))
        #expect(viewModel.voiceCaptureOutcome(heardText: "Yukon", skipConfirmation: false) == .noMatch)
    }

    @Test func scopedTargetIdsDefaultIsAll101() {
        let viewModel = makePlayingVoiceHarness().viewModel
        #expect(viewModel.game.licensePlateConfig() == nil)
        #expect(viewModel.scopedTargetRegionIds.count == 101)
        #expect(viewModel.scopedTargetRegionIds == Set(PlateRegion.all.map(\.id)))
        #expect(Set(viewModel.scopedEnabledCountries) == [.unitedStates, .canada, .mexico])
        #expect(viewModel.scopedEnabledCountries.count == 3)
    }

    @Test func scopedPropertiesFollowGameConfig() throws {
        let sessionId = UUID()
        let game = try makeCanadaProvincesOnlyGame(sessionId: sessionId, gameId: UUID())
        let viewModel = makeVoiceHarness(session: makeSession(id: sessionId, startedAt: Date()), game: game).viewModel
        #expect(viewModel.scopedLicensePlateConfig.selectedCountries == [.canada])
        #expect(viewModel.scopedTargetRegionIds.count == 10)
        #expect(viewModel.scopedTargetRegionIds.contains("ca-yt") == false)
        #expect(viewModel.scopedEnabledCountries == [.canada])
    }

    @Test func remainingCountForHeaderBothBranches() throws {
        // No license-plate config: the target id count (101) minus found.
        let defaultViewModel = makePlayingVoiceHarness().viewModel
        #expect(defaultViewModel.remainingCountForHeader == 101)

        // With a config: the completion goal (10 provinces) minus found.
        let sessionId = UUID()
        let game = try makeCanadaProvincesOnlyGame(sessionId: sessionId, gameId: UUID())
        let viewModel = makeVoiceHarness(session: makeSession(id: sessionId, startedAt: Date()), game: game).viewModel
        #expect(viewModel.remainingCountForHeader == 10)
        guard case .success = viewModel.submitDiscovery(regionID: "ca-on", inputMethod: .list) else {
            Issue.record("Expected success")
            return
        }
        #expect(viewModel.remainingCountForHeader == 9)
    }

    /// Signed-in viewer: every target region has a projection row, so the row answers.
    @Test func isRegionShownAsFoundReadsTheProjectionRow() {
        let viewModel = makePlayingVoiceHarness().viewModel
        #expect(viewModel.plateRowPresentationsByRegionId["us-oh"] != nil)
        #expect(viewModel.isRegionShownAsFound("us-oh") == false)
        guard case .success = viewModel.submitDiscovery(regionID: "us-oh", inputMethod: .list) else {
            Issue.record("Expected success")
            return
        }
        #expect(viewModel.plateRowPresentationsByRegionId["us-oh"]?.isVisuallyFound == true)
        #expect(viewModel.isRegionShownAsFound("us-oh"))
        #expect(viewModel.isRegionShownAsFound("us-tx") == false)
    }

    private func regionFoundEvent(sessionId: UUID, gameId: UUID, regionId: String, finder: String) -> TripActivityEvent {
        TripActivityEvent(id: "find-\(finder)-\(regionId)", sessionId: sessionId, kind: .regionFound, actorId: finder, payload: [
            TripActivityEventPayloadKey.regionId: regionId,
            TripActivityEventPayloadKey.gameInstanceId: gameId.uuidString,
            TripActivityEventPayloadKey.participantId: finder,
            TripActivityEventPayloadKey.inputMethod: FoundRegion.InputMethod.list.rawValue
        ])
    }

    /// No signed-in user → no projection rows, so `foundRegions` decides (the `??` fallback).
    @Test func isRegionShownAsFoundFallsBackToFoundRegionsWhenThereAreNoRows() throws {
        let sessionId = UUID()
        let game = makeGame(sessionId: sessionId, lifecycleState: .started)
        let viewModel = makeVoiceHarness(
            session: makeSession(id: sessionId, startedAt: Date()),
            game: game,
            currentUser: nil,
            seededEvents: [regionFoundEvent(sessionId: sessionId, gameId: game.id, regionId: "us-oh", finder: "user1")]
        ).viewModel
        #expect(viewModel.plateRowPresentationsByRegionId.isEmpty)
        #expect(viewModel.foundRegions.contains { $0.regionID == "us-oh" })
        #expect(viewModel.isRegionShownAsFound("us-oh"))
        #expect(viewModel.isRegionShownAsFound("us-tx") == false)
        #expect(viewModel.voiceCaptureOutcome(heardText: "Ohio", skipConfirmation: false) == .alreadyFound(try region("us-oh")))
    }

    /// A row that disagrees with `foundRegions` wins: another player's find of us-ca is in
    /// `foundRegions`, but the viewer's row says not found, so voice asks to confirm (as the
    /// game screen did at f80a7d68, LicensePlateGameView.swift:1155 and :1654).
    @Test func isRegionShownAsFoundFollowsTheRowWhenItDisagreesWithFoundRegions() throws {
        let sessionId = UUID()
        let game = makeGame(sessionId: sessionId, lifecycleState: .started)
        let viewModel = makeVoiceHarness(
            session: makeSession(id: sessionId, startedAt: Date()),
            game: game,
            seededEvents: [regionFoundEvent(sessionId: sessionId, gameId: game.id, regionId: "us-ca", finder: "user2")]
        ).viewModel
        #expect(viewModel.foundRegions.contains { $0.regionID == "us-ca" })
        #expect(viewModel.plateRowPresentationsByRegionId["us-ca"]?.isVisuallyFound == false)
        #expect(viewModel.isRegionShownAsFound("us-ca") == false)
        #expect(viewModel.voiceCaptureOutcome(heardText: "California", skipConfirmation: false) == .askToConfirm(try region("us-ca")))
    }
}
