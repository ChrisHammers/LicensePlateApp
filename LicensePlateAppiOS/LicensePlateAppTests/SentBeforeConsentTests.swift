//
//  SentBeforeConsentTests.swift
//  LicensePlateAppTests
//
//  SRS L121, point 2 B (owner 2026-12-20: "Lets do the full server and app work"): before
//  a parent has confirmed, a child's phone sends the nickname and the avatar and nothing
//  else. The rest of the profile waits on the phone and goes up once consent is given.
//

import Foundation
import Testing
@testable import LicensePlateApp

// MARK: - What is sent, and what a merge from the server must leave alone

@MainActor
struct SentBeforeConsentPolicyTests {

    @Test func onlyNicknameAndAvatarAreSentBeforeConsent() {
        #expect(UnconsentedChildCloudWritePolicy.profileKeysSentBeforeConsent == ["userName", "avatarId"])
    }

    /// What the save sends for a child without consent, from the map the app really builds
    /// (the save calls the same function).
    @Test func theReducedMapOfARealProfileHoldsTheNicknameAndTheAvatarOnly() {
        let auth = FirebaseAuthService()
        let child = AppUser(
            id: "kid",
            userName: "KidRacer",
            isUsernameManuallyChanged: true,
            avatarId: "fox",
            equippedBadgeId: "compass",
            equippedLicenseCosmeticId: "neon",
            equippedRingId: "teal",
            equippedAvatarVariantId: "steel",
            firebaseUID: "kid",
            lastDateLoggedIn: .now
        )
        let full = auth.firestoreDataFromAppUser(child)
        // The full map carries what must wait: dates, flags, the license style.
        for held in ["lastUpdated", "lastDateLoggedIn", "equippedLicenseCosmeticId", "equippedBadgeId", "equippedRingId", "equippedAvatarVariantId", "isUsernameManuallyChanged", "userNameLower", "isRegistered"] {
            #expect(full.keys.contains(held), "the full profile no longer carries \(held)")
        }

        let sent = UnconsentedChildCloudWritePolicy.profileSentBeforeConsent(from: full)
        #expect(Set(sent.keys) == ["userName", "avatarId"])
        #expect(sent["userName"] as? String == "KidRacer")
        #expect(sent["avatarId"] as? String == "fox")
    }

    @Test func aChildWithoutAnAvatarSendsTheNicknameOnly() {
        let auth = FirebaseAuthService()
        let child = AppUser(id: "kid2", userName: "NoAvatar", firebaseUID: "kid2")
        let sent = UnconsentedChildCloudWritePolicy.profileSentBeforeConsent(
            from: auth.firestoreDataFromAppUser(child)
        )
        #expect(Set(sent.keys) == ["userName"])
    }

    /// A row keeps its held values only while it is marked as owing its profile AND it is a
    /// child's row. An adult's row with an unsent edit merges as it always did.
    @Test func aRowKeepsHeldValuesOnlyWhileMarkedAndAChild() {
        #expect(UnconsentedChildCloudWritePolicy.keepsHeldLocalValues(rowNeedsSync: true, isChildAccount: true))
        #expect(!UnconsentedChildCloudWritePolicy.keepsHeldLocalValues(rowNeedsSync: false, isChildAccount: true))
        #expect(!UnconsentedChildCloudWritePolicy.keepsHeldLocalValues(rowNeedsSync: true, isChildAccount: false))
        #expect(!UnconsentedChildCloudWritePolicy.keepsHeldLocalValues(rowNeedsSync: false, isChildAccount: false))
    }
}

@MainActor
struct HeldProfileMergeTests {

    /// The record on the server for a child without consent: nickname and avatar only.
    private func reducedServerRecord() -> AppUser {
        AppUser(id: "kid", userName: "ServerName", avatarId: "owl", firebaseUID: "kid")
    }

    private func markedChildRow() -> AppUser {
        AppUser(
            id: "kid",
            userName: "LocalName",
            isUsernameManuallyChanged: true,
            avatarId: "fox",
            equippedBadgeId: "compass",
            equippedLicenseCosmeticId: "neon",
            equippedRingId: "teal",
            equippedAvatarVariantId: "steel",
            firebaseUID: "kid",
            needsSync: true
        )
    }

    @Test func aMarkedChildRowKeepsItsLicenseStyleItsNameFlagAndItsMark() {
        let local = markedChildRow()

        AuthProfileSyncPolicy.applyCloudProfile(
            reducedServerRecord(), to: local, isAnonymous: true, keepsHeldLocalValues: true
        )

        #expect(local.equippedLicenseCosmeticId == "neon")
        #expect(local.equippedBadgeId == "compass")
        #expect(local.equippedRingId == "teal")
        #expect(local.equippedAvatarVariantId == "steel")
        #expect(local.isUsernameManuallyChanged)
        #expect(local.needsSync)
        // What the server does hold still follows the server.
        #expect(local.userName == "ServerName")
        #expect(local.avatarId == "owl")
    }

    /// Unchanged for every other row: the server record wins and the mark is cleared.
    @Test func withoutTheRuleTheServerRecordWinsAsBefore() {
        let local = markedChildRow()

        AuthProfileSyncPolicy.applyCloudProfile(reducedServerRecord(), to: local, isAnonymous: true)

        #expect(local.equippedLicenseCosmeticId == nil)
        #expect(local.equippedBadgeId == nil)
        #expect(local.equippedRingId == nil)
        #expect(local.equippedAvatarVariantId == nil)
        #expect(local.isUsernameManuallyChanged == false)
        #expect(local.needsSync == false)
    }
}

// MARK: - The wiring, read from the source

@MainActor
struct SentBeforeConsentWiringPinTests {
    private static func source(_ path: String) throws -> String {
        try #require(try EgressTripwireTests.appSources()[path])
    }

    private static func body(_ name: String, in path: String) throws -> String {
        try #require(SessionEndPathPinTests.functionBody(named: name, in: try source(path)), "missing \(name)")
    }

    private static func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    /// The reduced write stands after the holds and the server-owned strips, and the save
    /// returns before the full write, the date step, the contact record, the progression
    /// call and the home state.
    @Test func theSaveSendsTheReducedMapAndStopsThere() throws {
        let save = try Self.body("saveUserDataToFirestore", in: "Services/FirebaseAuthService.swift")
        let hold = try #require(save.range(of: "UnconsentedChildCloudWritePolicy.isWriteHeld("))
        let strip = try #require(save.range(of: "data[\"createdAt\"] = nil"))
        let branch = try #require(save.range(of: "if ChildRestrictedModeService.shared.isRestrictedUnconsentedChild {"))
        let filter = try #require(save.range(
            of: "let sentBeforeConsent = UnconsentedChildCloudWritePolicy.profileSentBeforeConsent(from: data)"
        ))
        // The write, the mark and the way out, as one block: the branch cannot lose its
        // `return` and still match.
        let leave = try #require(save.range(of: """
                    try await docRef.setData(sentBeforeConsent, merge: true)
                    user.needsSync = true
                    try? modelContext?.save()
                    return
                }
        """))
        let homeState = try #require(save.range(of: "HomeRegionUploadPolicy.homeRegionIdToSendNow()"))
        let fullWrite = try #require(save.range(of: "try await docRef.setData(data, merge: true)"))
        let dateStep = try #require(save.range(of: "startCreationDateStep(userId: firebaseUID)"))
        let contact = try #require(save.range(of: "savePrivateContact(for: user, userId: firebaseUID)"))
        let progression = try #require(save.range(of: "ensureUserProgressionDocumentIfPossible(userId: firebaseUID)"))

        #expect(hold.lowerBound < branch.lowerBound)
        #expect(strip.lowerBound < branch.lowerBound)
        #expect(branch.lowerBound < filter.lowerBound)
        #expect(filter.lowerBound < leave.lowerBound)
        for later in [homeState, fullWrite, dateStep, contact, progression] {
            #expect(leave.upperBound <= later.lowerBound)
        }
        #expect(Self.count("setData(sentBeforeConsent", in: save) == 1)
    }

    /// No login date before consent, also while a family decides.
    @Test func theLoginDateWaitsForConsent() throws {
        let tracking = try Self.body("updateLoginTracking", in: "Services/FirebaseAuthService.swift")
        let gate = try #require(tracking.range(of: "&& !ChildRestrictedModeService.shared.isRestrictedUnconsentedChild"))
        let use = try #require(tracking.range(of: "if isOnline, ageGateAllowsWrite, let firebaseUID = user.firebaseUID {"))
        let start = try #require(tracking.range(of: "let ageGateAllowsWrite ="))
        #expect(start.lowerBound < gate.lowerBound)
        #expect(gate.lowerBound < use.lowerBound)
    }

    /// The settings writers (notifications, game defaults, participation defaults) send
    /// nothing for a child without consent: the first thing their shared guard does.
    @Test func theSettingsWritersWaitForConsent() throws {
        let guardBody = try Self.body("assertMayWriteUserDocument", in: "Repositories/UserRepository.swift")
        let refusal = try #require(guardBody.range(of: """
                if ChildRestrictedModeService.shared.isRestrictedUnconsentedChild {
                    throw UserDocumentWriteHeldError(userId: userId)
                }
        """))
        // Before the other holds of this guard, and no narrower window in front of it.
        let other = try #require(guardBody.range(of: "guard UserDocumentWritePolicy.isWriteHeld("))
        #expect(refusal.upperBound <= other.lowerBound)
        #expect(!guardBody.contains("isSeekingConsentNow"))
    }

    /// Every merge of the server record into the player's own row asks the one rule before
    /// it touches the license style: the start-up load, the listener and the refresh.
    @Test func everyMergeFromTheServerAsksTheRule() throws {
        // The start-up load passes the rule into the merge.
        let auth = try Self.source("Services/FirebaseAuthService.swift")
        #expect(auth.contains("""
                        keepsHeldLocalValues: UnconsentedChildCloudWritePolicy.keepsHeldLocalValuesNow(
                            of: existingUser, userId: firebaseUID
                        )
        """))

        // The refresh reads the rule before it changes the row, and keeps the style and the mark.
        let refresh = try Self.body("refreshCurrentUserFromFirestore", in: "Services/FirebaseAuthService.swift")
        let read = try #require(refresh.range(of: "let keepsHeld = UnconsentedChildCloudWritePolicy.keepsHeldLocalValuesNow("))
        let family = try #require(refresh.range(of: "existingUser.activeFamilyId = firestoreUser.activeFamilyId"))
        #expect(read.lowerBound < family.lowerBound)
        #expect(refresh.contains("""
                    if !keepsHeld {
                        existingUser.equippedLicenseCosmeticId = firestoreUser.equippedLicenseCosmeticId
                        existingUser.equippedBadgeId = firestoreUser.equippedBadgeId
                        existingUser.equippedRingId = firestoreUser.equippedRingId
                        existingUser.equippedAvatarVariantId = firestoreUser.equippedAvatarVariantId
                    }
        """))
        #expect(refresh.contains("""
                    if !keepsHeld {
                        existingUser.needsSync = false
                    }
        """))
        #expect(Self.count("existingUser.equippedLicenseCosmeticId = firestoreUser.equippedLicenseCosmeticId", in: refresh) == 1)
        #expect(Self.count("existingUser.equippedBadgeId = ", in: refresh) == 1)
        #expect(Self.count("existingUser.equippedRingId = ", in: refresh) == 1)
        #expect(Self.count("existingUser.equippedAvatarVariantId = ", in: refresh) == 1)
        #expect(Self.count("existingUser.needsSync = false", in: refresh) == 1)

        // The listener merge writes the style only inside the rule.
        let repository = try Self.source("Repositories/UserRepository.swift")
        #expect(repository.contains("""
                        if !UnconsentedChildCloudWritePolicy.keepsHeldLocalValuesNow(
                            of: existing, userId: existing.firebaseUID ?? existing.id
                        ) {
                            existing.equippedLicenseCosmeticId = user.equippedLicenseCosmeticId
                            existing.equippedBadgeId = user.equippedBadgeId
                            existing.equippedRingId = user.equippedRingId
                            existing.equippedAvatarVariantId = user.equippedAvatarVariantId
                        }
        """))
        #expect(Self.count("existing.equippedLicenseCosmeticId = user.equippedLicenseCosmeticId", in: repository) == 1)
        #expect(Self.count("existing.equippedBadgeId = ", in: repository) == 1)
        #expect(Self.count("existing.equippedRingId = ", in: repository) == 1)
        #expect(Self.count("existing.equippedAvatarVariantId = ", in: repository) == 1)

        // The child signal comes from the three stores keyed by uid, not from the session
        // service, whose current user may not be set yet at a start-up load.
        let policy = try Self.source("Services/AgeGateStore.swift")
        #expect(policy.contains("""
                keepsHeldLocalValues(
                    rowNeedsSync: row.needsSync,
                    isChildAccount: AgeGateStore.shared.isDeclaredChildUserId(userId)
                        || UserRepository.shared.isChildAccount(for: userId) == true
                        || ChildSignalCache.shared.cachedIsChildAccount(for: userId) == true
                )
        """))
    }

    /// The app shell supplies the send of the held profile; only a marked row is sent.
    @Test func theHeldProfileIsSentOnlyForAMarkedRow() throws {
        let root = try Self.source("App Shell/RootView.swift")
        #expect(root.contains("ConsentRecoverySupport.resendHeldProfile = {"))
        #expect(root.contains("guard let user = authService.currentUser, user.needsSync else { return }"))
        // Started, not awaited: the recovery that calls this must not wait for the server.
        #expect(root.contains("Task { try? await authService.saveUserDataToFirestore(user) }"))
    }
}
