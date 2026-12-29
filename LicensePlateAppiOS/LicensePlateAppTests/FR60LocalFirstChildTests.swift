//
//  FR60LocalFirstChildTests.swift
//  LicensePlateAppTests
//
//  COPPA F-18 (FR-60) — an unconsented child has no backend identity at all.
//
//  The model these tests defend: an under-13 answer records the epoch's obligation and
//  nothing else. No anonymous uid, no `users/{uid}`, no `declareChildRegistration` at
//  answer time. The child plays fully locally on a uid-less `AppUser`, and the ONE moment
//  a backend identity appears is share-code entry — the act of seeking parental consent.
//
//  Written in the FR-27 house style (`ChildRegistrationOrderingTests`): the sequence is
//  transcribed deterministically against the real policy types, with no Firebase, no
//  timing and no device repro, so the ordering is pinned by test rather than by comment.
//

import Foundation
import FirebaseAuth
import SwiftData
import Testing
@testable import LicensePlateApp

// MARK: - FR-60(a): the provisioning gate

@MainActor
struct FR60ProvisioningPolicyTests {

    private func makeStore() -> AgeGateStore {
        let suite = "FR60ProvisioningPolicyTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AgeGateStore(defaults: defaults)
    }

    /// The whole matrix in one place. The under-13 row is the change FR-60 makes; every
    /// other row must be exactly what FR-27 already guaranteed.
    @Test func provisioningMatrix() {
        // Unanswered epoch — FR-27, unchanged: never, not even for redemption. A session
        // with no answer is not a child seeking consent, it is a session that has not been
        // asked yet, and provisioning it would be collection before age resolution.
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: nil) == false)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: nil, isConsentSeekingRedemption: true
        ) == false)

        // 13+ — FR-27, unchanged: provisions on any path.
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: .teenAdult) == true)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .teenAdult, isConsentSeekingRedemption: true
        ) == true)

        // Under 13 — FR-60(a): no ordinary path provisions any more...
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: .under13) == false)
        // ...and FR-60(b)'s single exception is the consent-seeking act itself.
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .under13, isConsentSeekingRedemption: true
        ) == true)
    }

    /// The default matters: every existing call site (relaunch, first launch, the deferred
    /// post-age-gate provisioning, sign-out and post-deletion rebirth) omits the override,
    /// so omission must mean "not consent-seeking".
    @Test func theConsentSeekingOverrideDefaultsToOff() {
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: .under13) == false)
    }

    /// An under-13 answer still does everything FR-27 requires of it — it just stops
    /// provisioning. The obligation is recorded; nothing is bound, because there is no uid.
    @Test func anUnder13AnswerRecordsTheObligationWithoutProvisioning() {
        let store = makeStore()
        store.recordAnswer(.under13)

        #expect(store.isResolved == true)
        #expect(store.category == .under13)
        #expect(store.hasPendingChildDeclaration == true)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: store.category) == false)
        // Nothing to hold and nothing to declare: no uid exists to owe one.
        #expect(store.hasOutstandingChildDeclaration == false)
        #expect(store.pendingDeclarationUserIds.isEmpty)
    }

    /// FR-60's acceptance criterion, stated as a client-side invariant: with no uid, there
    /// is no `users/{uid}` writer to hold, because there is no document any writer could
    /// address. The zero-Firestore-doc claim is structural, not a matter of timing.
    @Test func aLocalOnlyChildHasNoDocumentAnyWriterCouldCreate() {
        let store = makeStore()
        store.recordAnswer(.under13)

        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: nil, pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == false)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: nil, pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == false)
    }

    /// The posture engine keys off the epoch ANSWER, not off a uid, so a uid-less child is
    /// still `.childDirected` — no ads, no analytics, no location, no purchases. This is
    /// what makes "no backend identity" safe rather than a protection hole.
    @Test func aUidLessUnder13SessionStillGetsTheChildPosture() {
        let posture = ChildSessionPosturePolicy.posture(for: ChildSessionSignal(
            hasCurrentUser: false,
            isAnonymousOrSignedOut: true,
            freshIsChildAccount: nil,
            cachedIsChildAccount: nil,
            // `Dependencies.live().isDeclaredChildIdentity(nil)` returns true for an
            // under-13 epoch precisely so this case is covered before any uid exists.
            isDeclaredChildIdentity: true,
            isAgeResolved: true,
            isDeviceRatcheted: false
        ))

        #expect(posture == .childDirected)
        #expect(posture.isAdDisplayEligible == false)
        #expect(posture.childDirectedTreatment == true)
        #expect(posture.forcesLocationOff == true)
        #expect(posture.suppressesPurchases == true)
    }

    /// A uid-less ADULT guest is unaffected: still `.unresolved`-or-better, never classified
    /// as a child by the FR-60 change.
    @Test func aUidLessAdultGuestIsNotSweptIntoTheChildPosture() {
        let posture = ChildSessionPosturePolicy.posture(for: ChildSessionSignal(
            hasCurrentUser: false,
            isAnonymousOrSignedOut: true,
            freshIsChildAccount: nil,
            cachedIsChildAccount: nil,
            isDeclaredChildIdentity: false,
            isAgeResolved: true,
            isDeviceRatcheted: false
        ))
        #expect(posture == .unresolved)
    }
}

// MARK: - FR-60(b): the redemption sequence

@MainActor
struct FR60RedemptionSequenceTests {

    private func makeStore() -> AgeGateStore {
        let suite = "FR60RedemptionSequenceTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AgeGateStore(defaults: defaults)
    }

    /// The order itself. Stated as data rather than prose so a reordering fails a test
    /// instead of surviving a code review.
    @Test func theSequenceIsMintThenBindThenDeclareThenRedeem() {
        #expect(ChildConsentRedemptionPolicy.orderedSteps == [
            .mintAnonymousIdentity,
            .bindDeclaration,
            .declareChildRegistration,
            .redeemShareCode
        ])
        // FR-27's bind-before-publish discipline, as an ordering fact: binding precedes the
        // declaration, and the declaration precedes redemption.
        #expect(ChildConsentRedemptionPolicy.Step.bindDeclaration
                < ChildConsentRedemptionPolicy.Step.declareChildRegistration)
        #expect(ChildConsentRedemptionPolicy.Step.declareChildRegistration
                < ChildConsentRedemptionPolicy.Step.redeemShareCode)
    }

    @Test func onlyAUidLessUnder13SessionProvisionsAtRedemption() {
        // The FR-60 case.
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: false, category: .under13
        ) == true)
        // Already provisioned (declined once and re-entering, or sticky post-revocation):
        // straight to redemption, no second identity.
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: true, category: .under13
        ) == false)
        // Adults and unanswered epochs are not this flow's business.
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: false, category: .teenAdult
        ) == false)
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: false, category: nil
        ) == false)
    }

    /// Mid-sequence failure. A declaration that never reached the server leaves the uid
    /// BOUND and the redemption REFUSED — the two halves of the same guarantee. Redeeming
    /// anyway would present an unflagged account to the family, and the captain's approval
    /// would admit a child as an adult.
    @Test func aFailedDeclarationBlocksRedemptionAndLeavesTheUidBoundAndHeld() {
        let store = makeStore()
        store.recordAnswer(.under13)

        // Step 1+2: the uid is minted and bound synchronously, before it can be published.
        let uid = "anon-uid-1"
        let outstanding = store.bindAndCheckDeclarationOutstanding(forFlowUserId: uid)
        #expect(outstanding == true)

        // Step 3 fails (offline blip, App Check, transport). Nothing marks it sent.
        #expect(store.isPendingDeclaration(userId: uid) == true)
        #expect(ChildConsentRedemptionPolicy.mayRedeem(
            hasFirebaseUid: true, isDeclarationOutstanding: true
        ) == false)

        // The uid is never left unbound: its profile write is held by the same machinery
        // FR-27 already uses, so no flagless `users/{uid}` can appear in the meantime.
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: uid, pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == true)

        // Step 3 succeeds on retry; only then is step 4 permitted.
        store.markChildDeclarationSent(userId: uid)
        #expect(ChildConsentRedemptionPolicy.mayRedeem(
            hasFirebaseUid: true, isDeclarationOutstanding: store.isPendingDeclaration(userId: uid)
        ) == true)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: uid, pendingDeclarationUserIds: store.pendingDeclarationUserIds
        ) == false)
        #expect(store.isDeclaredChildUserId(uid) == true)
    }

    @Test func redemptionIsNeverPermittedWithoutAUid() {
        #expect(ChildConsentRedemptionPolicy.mayRedeem(
            hasFirebaseUid: false, isDeclarationOutstanding: false
        ) == false)
    }

    /// The client-side half of the server carve-out. It opens for a DECLARED CHILD session
    /// only — an ordinary anonymous guest stays blocked, which is what keeps the client gate
    /// strictly narrower than `assertRegisteredAccountOrDeclaredChild`.
    @Test func theConsentExitGateAdmitsADeclaredChildAndNobodyElseAnonymous() {
        #expect(FriendsFamilyAccessPolicy.blocksConsentExitAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true, isDeclaredChildSession: true
        ) == false)
        #expect(FriendsFamilyAccessPolicy.blocksConsentExitAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true, isDeclaredChildSession: false
        ) == true)
        #expect(FriendsFamilyAccessPolicy.blocksConsentExitAccess(
            accountState: .signedIn, hasFirebaseSession: true, isDeclaredChildSession: false
        ) == false)
        // A uid-less child does not reach the callable — but NOT because they are refused.
        // Device pass 2026-08-17 (bug 1) corrected the reason this line exists: the session is
        // VALID for the exit and merely un-provisioned, so the outcome is
        // `.childProvisioningIncomplete`, never an authorization failure and never the
        // "sign in" copy. `FR60ConsentExitContractTests` owns that distinction; this Bool
        // projection only records that the call does not go out yet.
        #expect(FriendsFamilyAccessPolicy.blocksConsentExitAccess(
            accountState: .localGuest, hasFirebaseSession: false, isDeclaredChildSession: true
        ) == true)
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .localGuest, hasFirebaseSession: false, isDeclaredChildSession: true
        ) == .childProvisioningIncomplete)
    }

    /// Regression guard for the ordinary Friends & Family gate: FR-60 must not loosen it.
    /// Only the two consent exits changed.
    @Test func theOrdinaryFriendsFamilyGateIsUnchanged() {
        #expect(FriendsFamilyAccessPolicy.blocksCallableAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true
        ) == true)
        #expect(FriendsFamilyAccessPolicy.blocksCallableAccess(
            accountState: .signedIn, hasFirebaseSession: true
        ) == false)
    }
}

// MARK: - FR-60(d): local history survives the identity transition

@MainActor
struct FR60LocalPlayIdentityRebindTests {

    private let oldId = "3F2E1D00-0000-0000-0000-00000000AAAA"
    private let newUid = "firebase-uid-1"

    @Test func rebindRunsOnlyWhenThereIsSomethingToMove() {
        #expect(LocalPlayIdentityRebindPolicy.shouldRebind(
            previousUserId: oldId, newUserId: newUid
        ) == true)
        #expect(LocalPlayIdentityRebindPolicy.shouldRebind(
            previousUserId: nil, newUserId: newUid
        ) == false)
        #expect(LocalPlayIdentityRebindPolicy.shouldRebind(
            previousUserId: "", newUserId: newUid
        ) == false)
        #expect(LocalPlayIdentityRebindPolicy.shouldRebind(
            previousUserId: oldId, newUserId: oldId
        ) == false)
        // Rebinding onto an empty id would erase ownership rather than move it.
        #expect(LocalPlayIdentityRebindPolicy.shouldRebind(
            previousUserId: oldId, newUserId: ""
        ) == false)
    }

    @Test func onlyExactMatchesAreRewritten() {
        #expect(LocalPlayIdentityRebindPolicy.rebound(oldId, from: oldId, to: newUid) == newUid)
        #expect(LocalPlayIdentityRebindPolicy.rebound("someone-else", from: oldId, to: newUid) == "someone-else")
        #expect(LocalPlayIdentityRebindPolicy.rebound(nil, from: oldId, to: newUid) == nil)
    }

    @Test func theParticipantRosterMovesAndCoParticipantsDoNot() throws {
        let participants = [
            TripParticipant(userId: oldId, role: .owner),
            TripParticipant(userId: "sibling-uid", role: .member)
        ]
        let data = try JSONEncoder().encode(participants)

        let rebound = try #require(LocalPlayIdentityRebindPolicy.reboundParticipantsData(
            data, from: oldId, to: newUid
        ))
        let decoded = try JSONDecoder().decode([TripParticipant].self, from: rebound)

        #expect(decoded.map(\.userId) == [newUid, "sibling-uid"])
        #expect(decoded[0].role == .owner)
    }

    @Test func aRosterWithoutTheOldIdIsLeftUntouched() throws {
        let data = try JSONEncoder().encode([TripParticipant(userId: "sibling-uid", role: .owner)])
        // nil means "nothing changed", so the caller skips the write and the pass stays a
        // genuine no-op on re-run.
        #expect(LocalPlayIdentityRebindPolicy.reboundParticipantsData(
            data, from: oldId, to: newUid
        ) == nil)
        #expect(LocalPlayIdentityRebindPolicy.reboundParticipantsData(
            nil, from: oldId, to: newUid
        ) == nil)
    }

    @Test func everyPayloadValueNamingTheOldIdMoves() throws {
        let payload = [
            TripActivityEventPayloadKey.participantId: oldId,
            TripActivityEventPayloadKey.regionId: "US-CA",
            TripActivityEventPayloadKey.firstFinderParticipantId: oldId,
            TripActivityEventPayloadKey.inputMethod: "voice"
        ]
        let data = try JSONEncoder().encode(payload)

        let rebound = try #require(LocalPlayIdentityRebindPolicy.reboundPayloadData(
            data, from: oldId, to: newUid
        ))
        let decoded = try JSONDecoder().decode([String: String].self, from: rebound)

        #expect(decoded[TripActivityEventPayloadKey.participantId] == newUid)
        #expect(decoded[TripActivityEventPayloadKey.firstFinderParticipantId] == newUid)
        // Non-identity values are never touched — the rewrite is scoped by equality with
        // one device-local UUID, not by key name.
        #expect(decoded[TripActivityEventPayloadKey.regionId] == "US-CA")
        #expect(decoded[TripActivityEventPayloadKey.inputMethod] == "voice")
    }

    @Test func aPayloadWithoutTheOldIdIsLeftUntouched() throws {
        let data = try JSONEncoder().encode([
            TripActivityEventPayloadKey.participantId: "sibling-uid"
        ])
        #expect(LocalPlayIdentityRebindPolicy.reboundPayloadData(data, from: oldId, to: newUid) == nil)
        #expect(LocalPlayIdentityRebindPolicy.reboundPayloadData(nil, from: oldId, to: newUid) == nil)
    }

    /// Idempotence, which is what makes a partially-applied rebind safe to retry: after one
    /// pass nothing equals the old id, so a second pass finds nothing to do.
    @Test func aSecondPassIsANoOp() throws {
        let data = try JSONEncoder().encode([
            TripActivityEventPayloadKey.participantId: oldId
        ])
        let once = try #require(LocalPlayIdentityRebindPolicy.reboundPayloadData(
            data, from: oldId, to: newUid
        ))
        #expect(LocalPlayIdentityRebindPolicy.reboundPayloadData(once, from: oldId, to: newUid) == nil)
    }
}

// MARK: - FR-60(a) on a RESTORED identity (owner device pass 2026-08-15, bug 3)

/// "Deleted the app, reinstalled. The Keychain restored the old anonymous uid, Firestore had
/// been wiped. Answered 2013/2014/2022 and got: a generic 'User' name, NO child banner,
/// anonymous 'Sign up to access' gates, location correctly disabled, and a `users/{uid}` doc
/// written to the cloud — the same doc all three times, because the same uid came back."
///
/// FR-60(a) stops an under-13 answer CREATING an identity. It never considered one that
/// already existed, and the two halves of the system then disagreed about the same session:
/// the flow-scoped half read the ANSWER (location off — correct), the identity-bound half read
/// whether the uid was BOUND to it (banner, gates, write holds — all wrong). The result is the
/// exact population FR-60 exists to keep off the server acquiring a flagless `users/{uid}`.
@MainActor
struct FR60RestoredIdentityTests {

    private let restoredUid = "restored-keychain-anon-uid"

    private func makeStore(suite: String = "FR60RestoredIdentityTests") -> (AgeGateStore, UserDefaults) {
        let name = "\(suite)-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (AgeGateStore(defaults: defaults), defaults)
    }

    @Test func theDetachMatrix() {
        // The reported case: under-13 answered onto a restored anonymous session it does not own.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false, serverResolvedIsChild: nil
        ) == true)

        // The ordinary FR-60(b) case — a uid THIS answer provisioned — must never detach, or
        // share-code redemption would tear down the identity it just minted.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13, isAnonymousSession: true, isBoundToCurrentAnswer: true,
            isKeychainRestoredSession: false, serverResolvedIsChild: nil
        ) == false)

        // A registered session is out of scope: it has credentials, its owner can sign back
        // in, and FR-27 forbids an age answer touching a pre-existing account at all.
        // Note 2026-12-17 (SRS L101, owner): the FR-27 text forbids DECLARING such an account
        // a child and HOLDING its writes; a sign-out on this phone does neither, so an
        // under-13 answer now leaves a signed-up sign-in by a separate rule
        // (`leavesCredentialedSession`). This rule still never drops one. A reading of the
        // requirement, not legal advice. For the counsel review: the under-13 answer is kept
        // across this sign-out. Keeping the answer across a sign-out is older than this change
        // ("Start Playing" does it since the item 11 follow-up: owner 2026-09-14, committed
        // 2026-09-16); so is asking the age over a signed-in account in the older onboarding.
        // The sign-out at the answer itself is new (2026-12-17).
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13, isAnonymousSession: false, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false, serverResolvedIsChild: nil
        ) == false)

        // FR-74(d′) asymmetry, for a session of THIS install: only the PROTECTIVE answer
        // displaces an identity the answer does not own (a guest of this install answering
        // again after Back keeps its uid), whatever the server says.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false, serverResolvedIsChild: nil
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false, serverResolvedIsChild: true
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: nil, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false, serverResolvedIsChild: nil
        ) == false)
    }

    /// SRS L101 (owner 2026-12-17: "under 13 answer = clear adult and child"): an under-13
    /// answer over a signed-up sign-in leaves it. Nothing else does through this rule; a
    /// credential-less session is `requiresLocalDetach`'s.
    @Test func anUnder13AnswerOverASignedUpSignInLeavesIt() {
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSession(
            category: .under13, isCredentialedSession: true
        ) == true)
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSession(
            category: .teenAdult, isCredentialedSession: true
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSession(
            category: nil, isCredentialedSession: true
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSession(
            category: .under13, isCredentialedSession: false
        ) == false)
    }

    /// SRS L101: the drop rule was NOT widened. A signed-up session is never dropped by
    /// `requiresLocalDetach`, at any answer, marker or not, whatever the server says; the
    /// leave is a separate rule that never marks the account's id as dropped.
    @Test func theDropRuleStillNeverTakesASignedUpSession() {
        let categories: [AgeGateCategory?] = [.under13, .teenAdult, nil]
        let serverAnswers: [Bool?] = [nil, true, false]
        for category in categories {
            for isKeychainRestored in [false, true] {
                for serverAnswer in serverAnswers {
                    #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
                        category: category, isAnonymousSession: false, isBoundToCurrentAnswer: false,
                        isKeychainRestoredSession: isKeychainRestored, serverResolvedIsChild: serverAnswer
                    ) == false)
                }
            }
        }
    }

    /// SRS L101: the start check (a kill between the stored answer and the sign-out) applies
    /// the same rule only while onboarding is not finished.
    @Test func theStartCheckLeavesOnlyBeforeOnboardingIsFinished() {
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSessionAtStart(
            category: .under13, isCredentialedSession: true, hasCompletedOnboarding: false
        ) == true)
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSessionAtStart(
            category: .under13, isCredentialedSession: true, hasCompletedOnboarding: true
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSessionAtStart(
            category: .teenAdult, isCredentialedSession: true, hasCompletedOnboarding: false
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSessionAtStart(
            category: nil, isCredentialedSession: true, hasCompletedOnboarding: false
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.leavesCredentialedSessionAtStart(
            category: .under13, isCredentialedSession: false, hasCompletedOnboarding: false
        ) == false)
    }

    /// SRS L71 (item 15). Owner rules 2026-12-14: "unknown means treat as child and throw
    /// away" and "Lets bring back the continue as guest". At a 13+ answer a credential-less
    /// account the Keychain handed back is dropped when this session's server read says child
    /// OR there is no server answer, and KEPT when the server read says not a child.
    @Test func aKeychainRestoredSessionAtAnAdultAnswerFollowsThisSessionsServerRead() {
        // Server says child: dropped.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true, serverResolvedIsChild: true
        ) == true)
        // No server answer this session (offline, not read yet): unknown, dropped.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true, serverResolvedIsChild: nil
        ) == true)
        // Server says NOT a child: the guest is kept (Continue as Guest carries on with it).
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true, serverResolvedIsChild: false
        ) == false)
    }

    @Test func theOtherKeychainRestoredRowsAreUnchanged() {
        // A guest of this install (never marked) is kept.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false, serverResolvedIsChild: nil
        ) == false)
        // A restored REGISTERED account is never dropped ("Continue as <name>" stays).
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult, isAnonymousSession: false, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true, serverResolvedIsChild: nil
        ) == false)
        // No answer never drops.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: nil, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true, serverResolvedIsChild: nil
        ) == false)
        // An adopted transferred child is bound: never dropped.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13, isAnonymousSession: true, isBoundToCurrentAnswer: true,
            isKeychainRestoredSession: true, serverResolvedIsChild: true
        ) == false)
        // Under-13 is unchanged, marker or not, whatever the server says.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true, serverResolvedIsChild: false
        ) == true)
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true, serverResolvedIsChild: nil
        ) == true)
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13, isAnonymousSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false, serverResolvedIsChild: false
        ) == true)
    }

    /// SRS L71 (owner 2026-12-14): "Create Account doesn't care about the guest account at
    /// onboarding/fresh install". While the marker is set, `createAccount` drops the
    /// Keychain-restored session first and makes a NEW user.
    @Test func createAccountDuringTheFirstRunDropsTheKeychainRestoredSession() {
        #expect(RestoredIdentityAgeAnswerPolicy.dropsBeforeCreatingAccount(
            isUncredentialedSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true
        ) == true)
        // A guest of this install, or one whose marker was cleared when onboarding completed
        // (Create Account from Settings): linked as today, not dropped.
        #expect(RestoredIdentityAgeAnswerPolicy.dropsBeforeCreatingAccount(
            isUncredentialedSession: true, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false
        ) == false)
        // A registered session is never dropped here.
        #expect(RestoredIdentityAgeAnswerPolicy.dropsBeforeCreatingAccount(
            isUncredentialedSession: false, isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true
        ) == false)
        // A uid bound to this answer (provisioned or adopted) is never dropped.
        #expect(RestoredIdentityAgeAnswerPolicy.dropsBeforeCreatingAccount(
            isUncredentialedSession: true, isBoundToCurrentAnswer: true,
            isKeychainRestoredSession: true
        ) == false)
    }

    /// SRS L71: the launch bootstrap marks only a credential-less session with no local copy.
    @Test func onlyACredentialLessSessionWithNoLocalCopyIsMarkedAsKeychainRestored() {
        #expect(RestoredIdentityAgeAnswerPolicy.marksKeychainRestoredSession(
            isUncredentialedSession: true, hasLocalCopy: false
        ) == true)
        #expect(RestoredIdentityAgeAnswerPolicy.marksKeychainRestoredSession(
            isUncredentialedSession: true, hasLocalCopy: true
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.marksKeychainRestoredSession(
            isUncredentialedSession: false, hasLocalCopy: false
        ) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.marksKeychainRestoredSession(
            isUncredentialedSession: false, hasLocalCopy: true
        ) == false)
    }

    /// SRS L71: the device marker round trip.
    /// SRS L71: an under-13 answer keeps its own reason; any other answer over a
    /// Keychain-restored session starts a new user. SRS L95 (owner 2026-12-15): the
    /// under-13 drop starts a new user too.
    @Test func theDropReasonFollowsTheAnswer() {
        #expect(RestoredIdentityAgeAnswerPolicy.detachReason(for: .under13) == .restoredIdentityUnder13Answer)
        #expect(RestoredIdentityAgeAnswerPolicy.detachReason(for: .teenAdult) == .restoredIdentityAdultAnswer)
        #expect(RestoredIdentityAgeAnswerPolicy.detachReason(for: .teenAdult).startsFreshLocalIdentity)
        #expect(RestoredIdentityAgeAnswerPolicy.detachReason(for: .under13).startsFreshLocalIdentity)
    }

    /// SRS L71 (owner 2026-12-14): the marker is cleared when the first-run flow finishes, so
    /// a later Create Account from Settings links the e-mail to the kept guest.
    @Test func clearingTheKeychainRestoredMarkerEndsTheReturnedState() {
        let (store, _) = makeStore()
        store.clearKeychainRestoredSession()
        #expect(store.isKeychainRestoredSession(restoredUid) == false)

        store.markKeychainRestoredSession(userId: restoredUid)
        #expect(store.isKeychainRestoredSession(restoredUid) == true)
        store.clearKeychainRestoredSession()
        #expect(store.isKeychainRestoredSession(restoredUid) == false)
    }

    /// SRS L71: an account with NO server record at the launch that restored it is unknown,
    /// whatever a later read says (the launch creates a record with no child mark), so it is
    /// dropped at a 13+ answer like any unknown account.
    @Test func aRestoredAccountWithNoServerRecordAtLaunchStaysUnknown() {
        #expect(RestoredIdentityAgeAnswerPolicy.serverAnswerForRestoredSession(
            thisSessionsRead: false, hadNoServerRecordAtLaunch: true) == nil)
        #expect(RestoredIdentityAgeAnswerPolicy.serverAnswerForRestoredSession(
            thisSessionsRead: false, hadNoServerRecordAtLaunch: false) == false)
        #expect(RestoredIdentityAgeAnswerPolicy.serverAnswerForRestoredSession(
            thisSessionsRead: true, hadNoServerRecordAtLaunch: false) == true)
        #expect(RestoredIdentityAgeAnswerPolicy.serverAnswerForRestoredSession(
            thisSessionsRead: nil, hadNoServerRecordAtLaunch: false) == nil)
        // The whole chain: such an account is dropped at a 13+ answer.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .teenAdult,
            isAnonymousSession: true,
            isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: true,
            serverResolvedIsChild: RestoredIdentityAgeAnswerPolicy.serverAnswerForRestoredSession(
                thisSessionsRead: false, hadNoServerRecordAtLaunch: true)
        ) == true)
    }

    /// SRS L71: the "no server record" fact lives with the marker: set only for a marked
    /// session, and gone when the marker is cleared or names another account.
    @Test func theNoServerRecordFactFollowsTheMarker() {
        let (store, _) = makeStore()
        store.markKeychainRestoredSessionHadNoServerRecord()
        #expect(store.keychainRestoredSessionHadNoServerRecord == false)

        store.markKeychainRestoredSession(userId: restoredUid)
        #expect(store.keychainRestoredSessionHadNoServerRecord == false)
        store.markKeychainRestoredSessionHadNoServerRecord()
        #expect(store.keychainRestoredSessionHadNoServerRecord == true)

        store.markKeychainRestoredSession(userId: "another-restored-uid")
        #expect(store.keychainRestoredSessionHadNoServerRecord == false)

        store.markKeychainRestoredSessionHadNoServerRecord()
        store.clearKeychainRestoredSession()
        #expect(store.keychainRestoredSessionHadNoServerRecord == false)
    }

    @Test func theKeychainRestoredMarkerNamesOnlyTheMarkedUid() {
        let (store, _) = makeStore()
        #expect(store.isKeychainRestoredSession(restoredUid) == false)

        store.markKeychainRestoredSession(userId: "")
        #expect(store.isKeychainRestoredSession("") == false)
        #expect(store.isKeychainRestoredSession(restoredUid) == false)

        store.markKeychainRestoredSession(userId: restoredUid)
        #expect(store.isKeychainRestoredSession(restoredUid) == true)
        #expect(store.isKeychainRestoredSession("other-uid") == false)
        #expect(store.isKeychainRestoredSession(nil) == false)
        #expect(store.isKeychainRestoredSession("") == false)
    }

    /// The chimera itself, reproduced against the real classifier and then resolved. The banner
    /// is not cosmetic — it is the unconsented child's ONLY route to share-code entry, so
    /// losing it strands them.
    @Test func theRestoredIdentityLosesTheChildBannerUntilItIsDetached() {
        let (store, defaults) = makeStore()
        let service = ChildRestrictedModeService(ageGateStore: store, defaults: defaults)
        store.recordAnswer(.under13)

        // THE BUG: the uid is present but unbound, so the identity-bound branch classifies the
        // session `.notChild` — no FR-28 banner, adult gates.
        var currentUid: String? = restoredUid
        service.configure(
            currentUserIdProvider: { currentUid },
            activeFamilyIdProvider: { nil }
        )
        #expect(service.childSessionState == .notChild)
        #expect(service.isRestrictedUnconsentedChild == false)
        #expect(service.familyPromptPresentation == .hidden)

        // THE FIX: detaching returns the session to the uid-less local-first child FR-60
        // specifies, which the pre-uid provisional branch classifies correctly.
        currentUid = nil
        #expect(service.childSessionState == .unconsentedChild)
        #expect(service.isRestrictedUnconsentedChild == true)
        #expect(service.familyPromptPresentation == .full)
    }

    /// The cloud-footprint half. An unbound uid is held by nothing, so every `users/{uid}`
    /// writer is free to create a FLAGLESS document for a child — which reads back as an adult
    /// because Firestore rules forbid `isChildAccount` on create.
    @Test func anUnboundRestoredUidIsHeldByNothingUntilItIsDetached() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)

        // THE BUG: nothing holds it.
        #expect(store.isPendingDeclaration(userId: restoredUid) == false)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: restoredUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == false)

        // THE FIX: after the detach the uid is retired for good, and the session has no uid a
        // writer could address at all (FR-60's zero-footprint claim, restored).
        store.markIdentityDetached(userId: restoredUid)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: restoredUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: nil,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == false)
    }

    /// FR-60(a) is not weakened by any of this: the detached session still cannot provision.
    /// Only the consent-seeking act can, and only once the child asks for it.
    @Test func aDetachedChildSessionStillMayNotProvision() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13)
        store.markIdentityDetached(userId: restoredUid)

        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(category: store.category) == false)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: store.category, isConsentSeekingRedemption: true
        ) == true)
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: false, category: store.category
        ) == true)
    }
}

// MARK: - FR-60(b) promotion keeps the player's chosen profile (owner device pass 2026-08-15)

/// "The child's avatar and username are LOST at redemption-time provisioning — the cloud
/// profile carries defaults instead."
///
/// The profile write was never the problem: `firestoreDataFromAppUser` serialises `userName`
/// and `avatarId` off whatever `AppUser` it is handed. What changed underneath it is WHICH
/// `AppUser` that is. Minting the uid fires the auth-state listener, whose bootstrap sees a
/// brand-new uid with no local row and no cloud doc, and does the only sane thing for a
/// genuinely new account: it builds a fresh `AppUser` with a device-default username and no
/// avatar, publishes it as `currentUser`, and saves THAT.
///
/// Before FR-60 that was harmless — the local `AppUser` was a placeholder for milliseconds.
/// The local-first child picks an avatar in onboarding and plays for days before any uid
/// exists, so the same race now publishes a stranger to the family they are asking to join.
/// The fix is ownership (`uidsBeingProvisionedLocally` keeps the bootstrap out of a flow's
/// uid); this policy is the second line, deciding when a promotion must carry the profile.
@MainActor
struct FR60LocalPlayerPromotionTests {

    /// The FR-60 case: an anonymous uid minted for a player who had none.
    @Test func promotingThisDevicesUnprovisionedPlayerCarriesTheirProfile() {
        #expect(LocalPlayerPromotionPolicy.carriesLocalProfile(
            isAnonymousSession: true, localPlayerHasFirebaseUid: false
        ) == true)
    }

    /// A registered sign-in must never inherit a guest's identity off the same device — the
    /// avatar and name on the local row belong to whoever was playing, not to the account
    /// being signed into.
    @Test func aRegisteredSignInNeverInheritsTheLocalPlayersProfile() {
        #expect(LocalPlayerPromotionPolicy.carriesLocalProfile(
            isAnonymousSession: false, localPlayerHasFirebaseUid: false
        ) == false)
    }

    /// A local player who already holds a uid is not being promoted; some other account is
    /// being loaded, and carrying this one's profile onto it would be a cross-identity leak.
    @Test func anAlreadyProvisionedPlayerIsNotAPromotion() {
        #expect(LocalPlayerPromotionPolicy.carriesLocalProfile(
            isAnonymousSession: true, localPlayerHasFirebaseUid: true
        ) == false)
        #expect(LocalPlayerPromotionPolicy.carriesLocalProfile(
            isAnonymousSession: false, localPlayerHasFirebaseUid: true
        ) == false)
    }

    /// The promotion is also an identity change, so it owes FR-60(d) the same rebind the
    /// redemption path performs — the carried profile and the carried play history have to
    /// name the same uid or the child arrives with an avatar and no trips.
    @Test func aPromotionAlsoOwesTheLocalPlayHistoryRebind() {
        let localId = "3F2E1D00-0000-0000-0000-00000000AAAA"
        #expect(LocalPlayIdentityRebindPolicy.shouldRebind(
            previousUserId: localId, newUserId: "minted-anon-uid"
        ) == true)
    }
}

// MARK: - FR-60(c) zombie uid (owner device pass 2026-08-15, bug 4)

/// "After the captain declined — and separately after Remove-and-delete — the child device
/// showed 'Create an account to use friends and family features' on every new share-code
/// attempt; and the DELETED child's uid got RESURRECTED server-side: an AppPrefs doc plus
/// lastLoggedIn/lastUpdated fields appeared on reopen."
///
/// FR-60(c) deletes the Auth user and `users/{uid}` and deliberately preserves the device's
/// age answer and ratchet, on the premise that the child "re-enters a fresh code later and
/// re-provisions cleanly". The device also keeps the UID — in the Keychain, on
/// `AppUser.firebaseUID`, and in `declaredChildUserIds` — and both
/// `ChildConsentRedemptionPolicy.requiresProvisioning` and `signInAnonymously` short-circuit
/// on a non-nil uid, so the re-provision never happens. Same root, both symptoms.
@MainActor
struct FR60DetachedIdentityTests {

    private let deletedUid = "declined-child-uid"

    private func makeStore() -> AgeGateStore {
        let suite = "FR60DetachedIdentityTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AgeGateStore(defaults: defaults)
    }

    /// An existing uid may no longer be trusted on sight; the redemption sequence has to check
    /// it before it decides to skip provisioning.
    @Test func anExistingChildUidIsVerifiedBeforeTheSkip() {
        #expect(ChildConsentRedemptionPolicy.requiresIdentityVerification(
            hasFirebaseUid: true, category: .under13
        ) == true)
        // Nothing to verify when there is no uid — that is the ordinary provisioning case.
        #expect(ChildConsentRedemptionPolicy.requiresIdentityVerification(
            hasFirebaseUid: false, category: .under13
        ) == false)
        // Adults and unanswered epochs are not this flow's business (unchanged from FR-60(b)).
        #expect(ChildConsentRedemptionPolicy.requiresIdentityVerification(
            hasFirebaseUid: true, category: .teenAdult
        ) == false)
        #expect(ChildConsentRedemptionPolicy.requiresIdentityVerification(
            hasFirebaseUid: true, category: nil
        ) == false)
    }

    @Test func theDetachMatrix() {
        typealias Status = DetachedIdentityDetectionPolicy.SelfDocumentStatus

        // The reported case: a uid this device declared, whose document is confirmed gone.
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: .confirmedAbsent, wasDeclaredByThisDevice: true
        ) == true)

        // A live account is left alone.
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: .present, wasDeclaredByThisDevice: true
        ) == false)

        // An UNREADABLE server is never absence. An offline relaunch must not cost a live
        // account its session — and an anonymous session, once dropped, is unrecoverable.
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: .unknown, wasDeclaredByThisDevice: true
        ) == false)

        // A uid whose declaration has NOT been delivered yet is out of scope: its document is
        // supposed to be absent (the write is held), so absence proves nothing. Without this
        // the rule would sign a child out seconds after minting their uid.
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: .confirmedAbsent, wasDeclaredByThisDevice: false
        ) == false)

        // Registered accounts are never detached — they have credentials and a sign-in route.
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: false, documentStatus: .confirmedAbsent, wasDeclaredByThisDevice: true
        ) == false)
    }

    // §3.1.1 item 7 (2026-08-28, owner device pass): the Auth server's own death verdict
    // (forced-refresh failure with a definitive code) ends the limbo a lapsed JWT leaves —
    // and it needs NO delivered-declaration corroboration, because it is the server itself
    // answering about the IDENTITY, not an inference from a missing document.
    @Test func theAuthServersDeathVerdictDetachesWithoutCorroboration() {
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: .deadIdentity, wasDeclaredByThisDevice: true
        ) == true)
        // Stronger than absence: no declared-gate needed.
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: .deadIdentity, wasDeclaredByThisDevice: false
        ) == true)
        // Registered accounts keep their sign-in route; never detached here.
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: false, documentStatus: .deadIdentity, wasDeclaredByThisDevice: true
        ) == false)
    }

    // §3.1.1 item 7 (2026-08-28, wedged-sim forensics): the teardown is a STATE to
    // converge to — a ratcheted uid with ANY residue (row firebaseUID, activeFamilyId,
    // or local family rows) re-runs the teardown; a converged device no-ops.
    @Test func residueUnderARatchetedUidReRunsTheTeardown() {
        // The owner's wedge: ratcheted, row still fully attached.
        #expect(DetachedIdentityDetectionPolicy.requiresResidueTeardown(
            isDetachedUid: true, rowFirebaseUidPresent: true,
            rowActiveFamilyIdPresent: true, hasLocalFamilyRows: true
        ) == true)
        // Any single residue is enough.
        #expect(DetachedIdentityDetectionPolicy.requiresResidueTeardown(
            isDetachedUid: true, rowFirebaseUidPresent: false,
            rowActiveFamilyIdPresent: false, hasLocalFamilyRows: true
        ) == true)
        #expect(DetachedIdentityDetectionPolicy.requiresResidueTeardown(
            isDetachedUid: true, rowFirebaseUidPresent: false,
            rowActiveFamilyIdPresent: true, hasLocalFamilyRows: false
        ) == true)
        // Converged: ratcheted but clean — no-op forever.
        #expect(DetachedIdentityDetectionPolicy.requiresResidueTeardown(
            isDetachedUid: true, rowFirebaseUidPresent: false,
            rowActiveFamilyIdPresent: false, hasLocalFamilyRows: false
        ) == false)
        // A live (un-ratcheted) identity with a family is just a normal member.
        #expect(DetachedIdentityDetectionPolicy.requiresResidueTeardown(
            isDetachedUid: false, rowFirebaseUidPresent: true,
            rowActiveFamilyIdPresent: true, hasLocalFamilyRows: true
        ) == false)
    }

    // §3.1.1 item 7 (2026-08-28): the retired uid on `AppUser.id` re-derives on every
    // launch; local rows may resolve through it, cloud channels never bind with it.
    @Test func aDetachedUidNeverKeysACloudChannel() {
        #expect(DetachedIdentityDetectionPolicy.cloudChannelUserId("live-uid") { _ in false } == "live-uid")
        #expect(DetachedIdentityDetectionPolicy.cloudChannelUserId("dead-uid") { _ in true } == nil)
        #expect(DetachedIdentityDetectionPolicy.cloudChannelUserId(nil) { _ in false } == nil)
        #expect(DetachedIdentityDetectionPolicy.cloudChannelUserId("") { _ in false } == nil)
    }

    /// Why the existing hold never covered this — the answer to "the `UserDocumentWritePolicy`
    /// hold should cover it; find why it didn't".
    ///
    /// The pending-declaration hold is a hold on an OBLIGATION, and it releases the moment the
    /// obligation is met. A deleted child's declaration had been met long ago, so from the
    /// hold's point of view the uid was in perfect standing — and `updateLoginTimestamps` and
    /// the `appPrefs` writers, all `setData(merge: true)`, recreated the document.
    @Test func thePendingDeclarationHoldReleasesWhichIsWhyItNeverCoveredADeletedChild() {
        let store = makeStore()
        store.recordAnswer(.under13)
        store.bindPendingDeclaration(toUserId: deletedUid)

        // Held while the declaration is outstanding...
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: deletedUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)

        // ...and released the instant it lands. THIS is the hole: everything after this point
        // — including the server deleting the account — leaves the uid freely writable.
        store.markChildDeclarationSent(userId: deletedUid)
        #expect(store.isDeclaredChildUserId(deletedUid) == true)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: deletedUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == false)

        // The detached set is the closure: a one-way ratchet with no release condition.
        store.markIdentityDetached(userId: deletedUid)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: deletedUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: deletedUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)
    }

    /// The hold outlives the epoch. A sign-out clears the answer, and the resurrection writers
    /// do not care about the answer at all — so a release here would reopen the hole.
    @Test func theDetachedHoldSurvivesSignOutAndOtherIdentities() {
        let store = makeStore()
        store.recordAnswer(.under13)
        store.markIdentityDetached(userId: deletedUid)

        store.clearAnswer()
        #expect(store.isResolved == false)
        #expect(store.detachedIdentityUserIds.contains(deletedUid))
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: deletedUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)

        // Scoped to the retired uid only — a different account on the same device is untouched.
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: "some-other-account",
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == false)
    }

    /// After the detach the child is back where FR-60(c)'s cleanup intended them to be: a
    /// uid-less local-first child who re-provisions on the next share code. The device ratchet
    /// the cleanup deliberately preserved is preserved here too.
    @Test func aDetachedChildReProvisionsOnTheNextShareCodeWithTheRatchetIntact() {
        let store = makeStore()
        store.recordAnswer(.under13)
        store.bindPendingDeclaration(toUserId: deletedUid)
        store.markChildDeclarationSent(userId: deletedUid)

        // THE BUG: the uid is present, so the sequence skips provisioning and redeems with a
        // dead identity — refused by the server as unregistered, on every code, forever.
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: true, category: store.category
        ) == false)

        store.markIdentityDetached(userId: deletedUid)

        // THE FIX: a uid-less child provisions again, and the whole FR-60(b) sequence re-runs
        // for the NEW uid — bind, declare, then redeem.
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: false, category: store.category
        ) == true)

        let freshUid = "reprovisioned-child-uid"
        #expect(store.bindAndCheckDeclarationOutstanding(forFlowUserId: freshUid) == true)
        #expect(ChildConsentRedemptionPolicy.mayRedeem(
            hasFirebaseUid: true, isDeclarationOutstanding: true
        ) == false)
        store.markChildDeclarationSent(userId: freshUid)
        #expect(ChildConsentRedemptionPolicy.mayRedeem(
            hasFirebaseUid: true, isDeclarationOutstanding: store.isPendingDeclaration(userId: freshUid)
        ) == true)

        // Device ratchet intact: the answer, the declared history and the retired uid all
        // survive, so nothing about the protective posture is softened by the recovery.
        #expect(store.category == .under13)
        #expect(store.hasDeclaredChildHistory == true)
        #expect(store.isDeclaredChildUserId(deletedUid) == true)
        #expect(store.detachedIdentityUserIds.contains(deletedUid))
        // ...and the retired uid stays unwritable even while the fresh one is live.
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: deletedUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)
        #expect(UserDocumentWritePolicy.isWriteHeld(
            userId: freshUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == false)
    }

    // MARK: - Eager detection (device pass 2026-08-16, bug 1)

    /// Wave 1 answered "what did we see?" and left "when do we look?" to whichever identity
    /// edge happened to fire. A captain's remove-and-delete fires none of them on the child's
    /// device — the app is in the FOREGROUND, the account disappears server-side, and the
    /// cached ID token keeps authenticating for the rest of its hour.
    @Test func theVerificationMatrixSaysWhenToLook() {
        // The reported case: an anonymous, declared child holding a uid, online, not yet
        // retired. Worth a round-trip on every foreground.
        #expect(DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: true, isAnonymousSession: true, wasDeclaredByThisDevice: true,
            isAlreadyDetached: false, isOnline: true
        ) == true)

        // FR-60's local-first child has no identity to verify.
        #expect(DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: false, isAnonymousSession: true, wasDeclaredByThisDevice: true,
            isAlreadyDetached: false, isOnline: true
        ) == false)

        // Registered accounts are out of scope — they have credentials and a sign-in route,
        // and are never detached (same scope as `requiresDetach`).
        #expect(DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: true, isAnonymousSession: false, wasDeclaredByThisDevice: true,
            isAlreadyDetached: false, isOnline: true
        ) == false)

        // An adult guest's anonymous uid: nothing was declared, so absence proves nothing and
        // a foreground check would be a read per foreground for no verdict.
        #expect(DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: true, isAnonymousSession: true, wasDeclaredByThisDevice: false,
            isAlreadyDetached: false, isOnline: true
        ) == false)

        // One-way ratchet: a uid already retired is never re-examined.
        #expect(DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: true, isAnonymousSession: true, wasDeclaredByThisDevice: true,
            isAlreadyDetached: true, isOnline: true
        ) == false)

        // Offline is not absence; the round-trip could only return `.unknown`.
        #expect(DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: true, isAnonymousSession: true, wasDeclaredByThisDevice: true,
            isAlreadyDetached: false, isOnline: false
        ) == false)
    }

    /// The self-sealing window, transcribed. This is the mechanism behind the owner's report:
    /// the deletion is only detectable while `users/{uid}` is absent, and the FIRST self-doc
    /// write inside the window puts a document back. After that every later check reads
    /// `.present` and the zombie is permanent.
    @Test func aResurrectionWriteInsideTheWindowHidesTheDeletionFromEveryLaterCheck() {
        typealias Status = DetachedIdentityDetectionPolicy.SelfDocumentStatus
        let store = makeStore()
        store.recordAnswer(.under13)
        store.bindPendingDeclaration(toUserId: deletedUid)
        store.markChildDeclarationSent(userId: deletedUid)

        // Captain deletes. The document is gone, so the verdict is available...
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: .confirmedAbsent,
            wasDeclaredByThisDevice: store.isDeclaredChildUserId(deletedUid)
        ) == true)

        // ...but nothing had LOOKED yet, so the uid was still writable and an avatar edit
        // recreated the document. From here `requiresDetach` can never fire again.
        let statusAfterResurrection: Status = .present
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true, documentStatus: statusAfterResurrection,
            wasDeclaredByThisDevice: store.isDeclaredChildUserId(deletedUid)
        ) == false)

        // Two independent closures, both required. (1) Look on foreground and session
        // restore, so the window is entered by a READ before a write can reach it.
        #expect(DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: true, isAnonymousSession: true,
            wasDeclaredByThisDevice: store.isDeclaredChildUserId(deletedUid),
            isAlreadyDetached: false, isOnline: true
        ) == true)

        // (2) Once retired, the uid is never re-adopted even if a document exists for it
        // again — otherwise the resurrection could un-ratchet the ratchet.
        store.markIdentityDetached(userId: deletedUid)
        #expect(store.isIdentityDetached(deletedUid) == true)
        #expect(store.isIdentityDetached("some-other-uid") == false)
        #expect(store.isIdentityDetached(nil) == false)
    }

    /// Every self-doc writer on the client is held for a retired uid — including the one the
    /// avatar edit uses, whose only precondition used to be "a `firebaseUID` exists".
    ///
    /// `saveUserDataToFirestore` resolves its target as `firebaseUID ?? id`, and a detach nils
    /// `firebaseUID` while deliberately leaving the retired uid on `id` (so `firebaseUID ?? id`
    /// still resolves the player's local trips and XP). Both spellings must be held.
    @Test func aRetiredUidIsHeldFromEitherIdentityField() {
        let store = makeStore()
        store.recordAnswer(.under13)
        store.markIdentityDetached(userId: deletedUid)

        // The post-detach shape: `firebaseUID == nil`, `id == deletedUid`.
        #expect(store.isIdentityDetached(nil) == false)          // firebaseUID
        #expect(store.isIdentityDetached(deletedUid) == true)    // id — the resolved target
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: deletedUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)

        // A re-provisioned player carries a fresh uid on BOTH fields and is not held.
        let freshUid = "reprovisioned-child-uid"
        #expect(store.isIdentityDetached(freshUid) == false)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: freshUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == false)
    }

    // MARK: - The hybrid (device pass 2026-08-16, bug 1)

    /// The owner's screenshot, as a classification problem.
    ///
    /// The Authentication Status card resolved its HEADER from `isAnonymousUser ||
    /// firebaseUID != nil` and its BODY from `childSessionState`. Those are two different
    /// questions, so a child holding a uid answered them differently: an adult's "Anonymous
    /// Account — sign up to sync…" headline stacked on a child's "join a family" body.
    ///
    /// One classification cannot disagree with itself, which is why the policy decides both.
    @Test func aChildHoldingAUidIsNeverLabelledAnAnonymousAdult() {
        let hybridInputs = AuthenticationStatusPolicy.Inputs(
            isAnonymousSession: true,
            hasFirebaseUid: true,
            childSessionState: .unconsentedChild,
            wasEverInFamily: true
        )
        let state = AuthenticationStatusPolicy.state(for: hybridInputs)
        #expect(state == .postRevocationChild)

        let presentation = AuthenticationStatusPolicy.presentation(for: state)
        #expect(presentation.headerKey != "Anonymous Account")
        #expect(presentation.showsSignIn == false)
        #expect(presentation.showsJoinFamily == true)
    }

    /// The settle, stated as an invariant: after a detach the session is a plain local-first
    /// child, indistinguishable from one that never had an identity. Anything that survives
    /// the detach — a uid on the profile row, a lingering `activeFamilyId`, a pending-approval
    /// flag — reintroduces a second answer to "what is this session?", which is the hybrid.
    @Test func theDetachedChildIsIndistinguishableFromAFreshLocalChild() {
        let freshLocalChild = AuthenticationStatusPolicy.Inputs(
            childSessionState: .unconsentedChild
        )
        let detachedChild = AuthenticationStatusPolicy.Inputs(
            childSessionState: .unconsentedChild,
            isIdentityDetached: true,
            // Was in a family before the captain deleted the account — and it must not matter,
            // because the identity that membership belonged to no longer exists.
            wasEverInFamily: true
        )

        #expect(AuthenticationStatusPolicy.state(for: freshLocalChild) == .localUnconsentedChild)
        #expect(AuthenticationStatusPolicy.state(for: detachedChild) == .localUnconsentedChild)
        #expect(
            AuthenticationStatusPolicy.presentation(for: freshLocalChild)
                == AuthenticationStatusPolicy.presentation(for: detachedChild)
        )
    }
}

// MARK: - FR-60(b): the consent exit's contract (device pass 2026-08-17, bug 1)
//
// Owner report: a local-first child entering a family share code was answered
// "You are not signed in. Sign in and try again." — FR-60(e) having just removed the only
// screen on which they could have done that.
//
// Two independent defects produced it, and both are pinned here:
//
//  1. `validateConsentExitCallableAccess` opened with an unconditional
//     `guard Auth.auth().currentUser != nil`, AHEAD of the child branch. "No Firebase
//     session" is the NORMAL pre-state of the one population this exit exists for — FR-60(a)
//     gives an under-13 epoch no account at all, and the FR-60(c) detach signs a self-healed
//     child out seconds before they try again — so the gate's first line rejected precisely
//     whom it was built to admit, in vocabulary they cannot act on.
//
//  2. `provisionIdentityForConsentSeekingRedemptionIfNeeded` could return WITHOUT a session
//     and without throwing, so "the caller provisions first" was true only by convention.
//     `requiresProvisioning` reads `hasFirebaseUid` off the LOCAL row, and a uid can outlive
//     the Auth session that justified it (see `requiresLocalOnlyDetach`) — that skip is how a
//     child with no session reached the gate at all.

@MainActor
struct FR60ConsentExitContractTests {

    /// The contract, in one assertion per population.
    ///
    /// The child rows are the fix: neither is a `.blocked*` outcome, because neither is an
    /// authorization failure. A child before their uid exists is VALID for this exit and owes
    /// nothing but the provisioning pass the caller is contracted to run.
    @Test func theConsentExitMatrix() {
        // (1) Local-first child, no Firebase session — FR-60(a)'s normal state.
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .localGuest, hasFirebaseSession: false, isDeclaredChildSession: true
        ) == .childProvisioningIncomplete)

        // (2) The same child one step later, after FR-60(b) minted the uid.
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true, isDeclaredChildSession: true
        ) == .allowed)

        // (3) Consented child — anonymous by construction (OD-2), admitted (FR-85).
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true, isDeclaredChildSession: true
        ) == .allowed)

        // (4) Adult guest, signed out — still blocked, and "sign in" is the right thing to
        //     say to them: they have an account to sign in to.
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .localGuest, hasFirebaseSession: false, isDeclaredChildSession: false
        ) == .blockedNeedsSignIn)

        // (5) Ordinary anonymous guest — still blocked. This is the line that keeps the
        //     client gate strictly narrower than the server carve-out.
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true, isDeclaredChildSession: false
        ) == .blockedNeedsRegistration)

        // (6) Registered adult — allowed, unchanged.
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .signedIn, hasFirebaseSession: true, isDeclaredChildSession: false
        ) == .allowed)
    }

    /// The regression itself: no child session, in any state, is ever told to sign in or to
    /// create an account. FR-60(e) removed both options for this population, so either copy
    /// is a dead end by construction — this is the assertion that would have caught the bug.
    @Test func aChildSessionIsNeverToldToSignInOrRegister() {
        for accountState in [AccountState.localGuest, .firebaseAnonymous, .signedIn] {
            for hasSession in [true, false] {
                let decision = FriendsFamilyAccessPolicy.consentExitAccess(
                    accountState: accountState,
                    hasFirebaseSession: hasSession,
                    isDeclaredChildSession: true
                )
                #expect(decision != .blockedNeedsSignIn)
                #expect(decision != .blockedNeedsRegistration)
            }
        }
    }

    /// The non-consent surfaces are deliberately untouched. Friends and search still require
    /// a registered account, and an adult guest with no session still meets the sign-up gate —
    /// widening the consent exit must not widen anything else (FR-14/FR-24).
    @Test func theNonConsentExitGateIsUnchangedForEveryone() {
        #expect(FriendsFamilyAccessPolicy.blocksCallableAccess(
            accountState: .localGuest, hasFirebaseSession: false
        ) == true)
        #expect(FriendsFamilyAccessPolicy.blocksCallableAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true
        ) == true)
        #expect(FriendsFamilyAccessPolicy.blocksCallableAccess(
            accountState: .signedIn, hasFirebaseSession: true
        ) == false)
        #expect(FriendsFamilyAccessPolicy.blocksCallableAccess(
            accountState: .signedIn, hasFirebaseSession: false
        ) == true)
    }

    /// Defect 2, isolated: a local row naming a uid with no Auth session behind it.
    ///
    /// Neither existing detector can see this state. `verifyAnonymousChildIdentityIfNeeded`
    /// opens with `guard let firebaseUser = auth.currentUser`, and
    /// `releaseVanishedAnonymousIdentityIfNeeded` needs `lastObservedAnonymousUid`, which only
    /// a listener callback that fired WITH a user in THIS process ever sets. Relaunch after a
    /// force-sign-out arms neither, so the uid never reaches `detachedIdentityUserIds` — which
    /// is simultaneously why the consent exit failed (the mint was skipped) and why every
    /// wave-3b write hold was inert against it.
    @Test func theSessionlessIdentityMatrix() {
        // The reported state: declared child, uid on the row, Auth empty.
        #expect(DetachedIdentityDetectionPolicy.requiresLocalOnlyDetach(
            hasLocalFirebaseUid: true,
            hasLiveAuthSession: false,
            isRegisteredIdentity: false,
            wasDeclaredByThisDevice: true
        ) == true)

        // A live session is the ordinary case and is never touched here — the server-verified
        // `requiresDetach` owns that decision.
        #expect(DetachedIdentityDetectionPolicy.requiresLocalOnlyDetach(
            hasLocalFirebaseUid: true,
            hasLiveAuthSession: true,
            isRegisteredIdentity: false,
            wasDeclaredByThisDevice: true
        ) == false)

        // A REGISTERED account can sign back in, so its uid is not residue.
        #expect(DetachedIdentityDetectionPolicy.requiresLocalOnlyDetach(
            hasLocalFirebaseUid: true,
            hasLiveAuthSession: false,
            isRegisteredIdentity: true,
            wasDeclaredByThisDevice: true
        ) == false)

        // Scoped to the child lineage this device knows about, exactly like `requiresDetach`.
        #expect(DetachedIdentityDetectionPolicy.requiresLocalOnlyDetach(
            hasLocalFirebaseUid: true,
            hasLiveAuthSession: false,
            isRegisteredIdentity: false,
            wasDeclaredByThisDevice: false
        ) == false)

        // Nothing to settle for the uid-less local-first child.
        #expect(DetachedIdentityDetectionPolicy.requiresLocalOnlyDetach(
            hasLocalFirebaseUid: false,
            hasLiveAuthSession: false,
            isRegisteredIdentity: false,
            wasDeclaredByThisDevice: true
        ) == false)
    }

    /// End to end, as a sequence: the settle is what re-opens the consent exit.
    ///
    /// Before it, `requiresProvisioning` sees a uid and skips the mint, so the child arrives
    /// at the gate session-less — the exact "You are not signed in" path. After it, the same
    /// child is an ordinary local-first child and the FR-60(b) sequence runs normally.
    @Test func theSessionlessChildReProvisionsInsteadOfBeingToldToSignIn() {
        // Before the settle: uid present, Auth empty.
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: true, category: .under13
        ) == false)
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .localGuest, hasFirebaseSession: false, isDeclaredChildSession: true
        ) == .childProvisioningIncomplete)

        // The settle nils the uid (and ratchets it, so no writer can address it again).
        #expect(DetachedIdentityDetectionPolicy.requiresLocalOnlyDetach(
            hasLocalFirebaseUid: true,
            hasLiveAuthSession: false,
            isRegisteredIdentity: false,
            wasDeclaredByThisDevice: true
        ) == true)

        // After it: the mint is required again, is permitted (FR-60(b)), and the gate opens.
        #expect(ChildConsentRedemptionPolicy.requiresProvisioning(
            hasFirebaseUid: false, category: .under13
        ) == true)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .under13,
            isConsentSeekingRedemption: true,
            hasDeclaredChildHistory: true
        ) == true)
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .firebaseAnonymous, hasFirebaseSession: true, isDeclaredChildSession: true
        ) == .allowed)
    }
}

// MARK: - FR-60(b)/(d): the unconsented child's cloud footprint (device pass 2026-08-17, bug 2)
//
// Owner report: a child removed-and-deleted by their captain settled to "Local Account" — and
// then changing their avatar put a user document back in Firestore.
//
// It was not a resurrection of the deleted uid: `firestore.rules` allow `users/{uid}` writes
// only for a matching signed-in caller, and the detach signs out before nilling the uid, so
// the retired identity is unreachable by construction. What wrote was a DIFFERENT, newly
// minted anonymous uid — and every FR-60(c) hold keys on the RETIRED one, so none of them
// applied. Two independent routes minted it; both are closed here.

@MainActor
struct FR60UnconsentedChildCloudFootprintTests {

    /// Route 2 — guest rebirth. The provisioning gate keyed on the epoch ANSWER alone, and the
    /// answer is clearable: `clearAnswer()` at sign-out / hard reset / post-deletion ends the
    /// epoch, `requiresAgeGateForGuestProvisioning` becomes true again, and the next answer —
    /// a `teenAdult` tap, or `AppCoordinator`'s `--skipOnboarding` auto-answer — walked
    /// straight through on a device still carrying a retired child lineage.
    @Test func aDeviceWithChildLineageCannotBeRebornAsAnAnonymousAdult() {
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .teenAdult,
            isConsentSeekingRedemption: false,
            hasDeclaredChildHistory: true
        ) == false)

        // …and the ratchet never closes the consent exit it exists to protect.
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .under13,
            isConsentSeekingRedemption: true,
            hasDeclaredChildHistory: true
        ) == true)

        // A manager CORRECTION retires the lineage (`clearDeclaredChildUserId`), and only then
        // may the device mint an ordinary guest again — the one authority that can say so.
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .teenAdult,
            isConsentSeekingRedemption: false,
            hasDeclaredChildHistory: false
        ) == true)

        // FR-27 unchanged: an unanswered epoch still provisions on no path at all.
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: nil, isConsentSeekingRedemption: true, hasDeclaredChildHistory: false
        ) == false)
    }

    /// Route 1 — the abandoned provisional identity. FR-60(b) sanctions the mint at share-code
    /// entry, but a redemption that never lands (wrong code, throttle, a decline that spares
    /// the account) leaves a live anonymous uid with no consent and no family deciding. The
    /// uid-set holds cannot express that state: this child's declaration LANDED and their
    /// account is alive. FR-60(d) is explicit that the profile write FOLLOWS consent.
    @Test func theUnconsentedChildsProfileWriteIsHeldUntilConsentIsBeingSought() {
        // The reported write: settled child, nobody deciding, changing an avatar.
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: false,
            isSeekingConsentNow: false
        ) == true)

        // Inside FR-60(b)'s sequence the write is part of the sanctioned window — FR-83/FR-86
        // need the name and avatar to tell two pending children apart, and it necessarily runs
        // before any pending row exists.
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: false,
            isSeekingConsentNow: true
        ) == false)

        // A family really is deciding (FR-88 server truth) — the window is open.
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: true,
            isSeekingConsentNow: false
        ) == false)

        // A consented child is a full member (FR-85), and an adult was never in scope.
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: false,
            isFamilyApprovalPending: false,
            isSeekingConsentNow: false
        ) == false)
    }

    /// The FR-88 tie-in, stated as the window's shape: the device's optimistic flag holds the
    /// window open while the server has not answered (offline mid-consent must not silently
    /// drop the child's edits), and a server ABSENT closes it again — which is the same
    /// self-heal that unsticks the declined child's banner.
    /// SRS §3.1.1 item 5 (owner device find 2026-08-26): a reinstall wipes every
    /// device-local child marker while the Keychain restores the child's uid, so the
    /// launch's login-timestamp write raced a blind hold and stamped an unconsented
    /// child's doc. The backstop: an ANONYMOUS session whose server child flag is
    /// UNRESOLVED (nil) this process writes no launch bookkeeping — FR-19's "nil is
    /// never 'not child'", finally applied to the write side.
    @Test func anUnresolvedAnonymousSessionWritesNoLaunchBookkeeping() {
        // The reinstall shape: Keychain uid restored, nobody has classified it yet.
        #expect(
            UnconsentedChildCloudWritePolicy.isUnresolvedAnonymousLaunchWriteHeld(
                isAnonymousSession: true,
                resolvedIsChildAccount: nil
            )
        )
        // Once the server answers, this term steps aside — false lets the adult guest
        // write, and true hands the decision to `isWriteHeld`, which owns the child rule.
        #expect(
            !UnconsentedChildCloudWritePolicy.isUnresolvedAnonymousLaunchWriteHeld(
                isAnonymousSession: true,
                resolvedIsChildAccount: false
            )
        )
        #expect(
            !UnconsentedChildCloudWritePolicy.isUnresolvedAnonymousLaunchWriteHeld(
                isAnonymousSession: true,
                resolvedIsChildAccount: true
            )
        )
        // Registered sessions authenticated with credentials; they are never held here,
        // resolved or not.
        for resolution in [true, false, nil] as [Bool?] {
            #expect(
                !UnconsentedChildCloudWritePolicy.isUnresolvedAnonymousLaunchWriteHeld(
                    isAnonymousSession: false,
                    resolvedIsChildAccount: resolution
                )
            )
        }
    }

    /// The resolved-true anonymous session must then actually be held by the main rule —
    /// the two policies compose so no gap opens between "server says child" and "hold".
    @Test func aResolvedChildHandsOffToTheMainHoldWithNoGap() {
        #expect(
            UnconsentedChildCloudWritePolicy.isWriteHeld(
                isUnconsentedChild: true,
                isFamilyApprovalPending: false,
                isSeekingConsentNow: false
            )
        )
    }

    @Test func theWindowClosesWhenTheServerSaysNobodyIsDeciding() {
        let unanswered = FamilyApprovalPendingPolicy.isPending(
            serverPendingFamilyRequest: nil, hasLocalOptimisticFlag: true
        )
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: unanswered,
            isSeekingConsentNow: false
        ) == false)

        let serverSaysNo = FamilyApprovalPendingPolicy.isPending(
            serverPendingFamilyRequest: false, hasLocalOptimisticFlag: true
        )
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: serverSaysNo,
            isSeekingConsentNow: false
        ) == true)
    }

    /// Device pass 2026-08-17 (bug 3): delete + reinstall came back as the previous child's
    /// username, on a device whose age answer had been wiped.
    ///
    /// The detach DID fire — wave 1's `applyRecordedAgeAnswerToRestoredIdentity` is reached by
    /// the age screen and `requiresLocalDetach` is satisfied. What it never undid was the
    /// PROFILE the launch bootstrap had already hydrated from the restored uid's document,
    /// minutes before the age screen existed. Dropping the uid and keeping the name is the
    /// same hybrid in a different field.
    @Test func onlyTheRestoredIdentityDetachDiscardsTheInheritedProfile() {
        #expect(IdentityDetachReason.restoredIdentityUnder13Answer.discardsInheritedProfile == true)
        // SRS L71, owner decision 2026-12-14: the 13+ drop of a Keychain-restored account
        // discards the inherited name and avatar too.
        #expect(IdentityDetachReason.restoredIdentityAdultAnswer.discardsInheritedProfile == true)

        // The deleted-account settles are this player's own row: their username, avatar and
        // history stay exactly where they are (FR-60(c) preserves local play deliberately).
        #expect(IdentityDetachReason.serverDeletedIdentity.discardsInheritedProfile == false)
        #expect(IdentityDetachReason.vanishedAnonymousSession.discardsInheritedProfile == false)
        #expect(IdentityDetachReason.alreadyDetachedIdentity.discardsInheritedProfile == false)
        #expect(IdentityDetachReason.sessionLostBeforeRedemption.discardsInheritedProfile == false)
        #expect(IdentityDetachReason.residualStateAfterDetach.discardsInheritedProfile == false)
        // A child's account that moved to another phone: this phone's row is a shell.
        #expect(IdentityDetachReason.transferredAwayIdentity.discardsInheritedProfile == true)

        // The reinstall shape that reaches it: an under-13 answer landing on a restored
        // anonymous identity this epoch never bound.
        #expect(RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: .under13,
            isAnonymousSession: true,
            isBoundToCurrentAnswer: false,
            isKeychainRestoredSession: false,
            serverResolvedIsChild: nil
        ) == true)
    }

    /// SRS L95 (owner 2026-12-15): a phone run uploaded the dropped account's `createdAt`
    /// under the new account. Every field the launch hydrated from the dropped account is
    /// reset, not only the name and avatar.
    @Test func theInheritedProfileResetClearsEveryHydratedField() {
        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let user = AppUser(
            id: "restored-uid",
            userName: "LittleTimmy",
            firstName: "Tim",
            lastName: "Smith",
            phoneNumber: "555",
            createdAt: oldDate,
            userImageURL: "https://example.invalid/a.png",
            isUsernameManuallyChanged: true,
            isEmailPublic: true,
            isPhonePublic: true,
            avatarId: "old-avatar",
            equippedBadgeId: "old-badge",
            equippedLicenseCosmeticId: "old-skin",
            equippedRingId: "old-ring",
            equippedAvatarVariantId: "old-color",
            wasEverInFamily: true,
            isRetiredGeneral: true,
            friendCount: 7
        )

        FirebaseAuthService.discardInheritedProfile(of: user, now: now)

        #expect(user.userName != "LittleTimmy")
        #expect(user.avatarId != "old-avatar")
        #expect(user.isUsernameManuallyChanged == false)
        #expect(user.userImageURL == nil)
        #expect(user.firstName == nil)
        #expect(user.lastName == nil)
        #expect(user.phoneNumber == nil)
        #expect(user.createdAt == now)
        #expect(user.wasEverInFamily == false)
        #expect(user.equippedLicenseCosmeticId == nil)
        #expect(user.equippedBadgeId == nil)
        #expect(user.equippedRingId == nil)
        #expect(user.equippedAvatarVariantId == nil)
        #expect(user.isEmailPublic == false)
        #expect(user.isPhonePublic == false)
        #expect(user.isRetiredGeneral == false)
        #expect(user.friendCount == 0)
        // The id is the caller's (`startsFreshLocalIdentity`), not this reset's.
        #expect(user.id == "restored-uid")
    }

    /// SRS L71 (owner decision 2026-12-14): the 13+ drop of a Keychain-restored account
    /// gives the row a new local id, so nothing of the old uid is rebound onto the new user.
    /// SRS L95 (owner 2026-12-15): the under-13 drop does too (a child again after a
    /// reinstall is always a new child). Every other detach is unchanged.
    @Test func onlyTheRestoredDropsStartAFreshLocalIdentity() {
        #expect(IdentityDetachReason.restoredIdentityAdultAnswer.startsFreshLocalIdentity == true)
        #expect(IdentityDetachReason.restoredIdentityUnder13Answer.startsFreshLocalIdentity == true)
        #expect(IdentityDetachReason.serverDeletedIdentity.startsFreshLocalIdentity == false)
        #expect(IdentityDetachReason.vanishedAnonymousSession.startsFreshLocalIdentity == false)
        #expect(IdentityDetachReason.alreadyDetachedIdentity.startsFreshLocalIdentity == false)
        #expect(IdentityDetachReason.sessionLostBeforeRedemption.startsFreshLocalIdentity == false)
        #expect(IdentityDetachReason.residualStateAfterDetach.startsFreshLocalIdentity == false)
        #expect(IdentityDetachReason.transferredAwayIdentity.startsFreshLocalIdentity == false)
    }

    /// SRS L97 (owner 2026-12-15): the row a drop keeps is tied to this phone. The launch
    /// hydrate builds the row from `users/{uid}`, which never holds a device identifier.
    @Test func theKeptRowGetsThisPhonesDeviceIdentifier() {
        let user = AppUser(id: "restored-uid", userName: "Hydrated")
        #expect(user.deviceIdentifier == nil)

        FirebaseAuthService.bindKeptRowToThisDevice(user, in: nil, deviceId: "this-phone")

        #expect(user.deviceIdentifier == "this-phone")
        // The default is this phone's identifier, the one the launch lookup uses.
        let other = AppUser(id: "other", userName: "Other")
        FirebaseAuthService.bindKeptRowToThisDevice(other, in: nil)
        #expect(other.deviceIdentifier == DeviceIdentifier.getDeviceIdentifier())
    }

    /// SRS L97: the next start with no sign-in finds the kept row. The predicate below is a
    /// copy of the launch lookup in `FirebaseAuthService.initializeAuthState` (no sign-in
    /// branch); the launch code itself needs a Firebase session state to run.
    @Test func theLaunchLookupFindsTheKeptRowOnlyAfterTheBind() throws {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [config]
        )
        let context = ModelContext(container)

        // As the hydrate inserts it: no device identifier.
        let user = AppUser(id: "restored-uid", userName: "Hydrated")
        context.insert(user)
        try context.save()

        let deviceId = "this-phone"
        let launchLookup = FetchDescriptor<AppUser>(
            predicate: #Predicate<AppUser> { $0.deviceIdentifier == deviceId }
        )
        #expect(try context.fetch(launchLookup).isEmpty)

        FirebaseAuthService.bindKeptRowToThisDevice(user, in: context, deviceId: deviceId)
        try context.save()

        let found = try context.fetch(launchLookup)
        #expect(found.count == 1)
        #expect(found.first?.id == "restored-uid")
    }

    /// SRS L97: a phone that already has a row under its identifier (a child's account moved
    /// onto a signed-up adult's phone and away again) keeps that row as the one the launch
    /// finds. Two rows under one identifier would let the lookup pick either.
    @Test func theKeptRowIsNotBoundWhenAnotherRowHoldsThisPhonesIdentifier() throws {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: AppMigrationPlan.self,
            configurations: [config]
        )
        let context = ModelContext(container)
        let deviceId = "this-phone"

        let adult = AppUser(id: "adult-uid", userName: "Adult", deviceIdentifier: deviceId)
        let movedChild = AppUser(id: "moved-child-uid", userName: "Hydrated")
        context.insert(adult)
        context.insert(movedChild)
        try context.save()

        FirebaseAuthService.bindKeptRowToThisDevice(movedChild, in: context, deviceId: deviceId)
        try context.save()

        #expect(movedChild.deviceIdentifier == nil)
        let found = try context.fetch(
            FetchDescriptor<AppUser>(
                predicate: #Predicate<AppUser> { $0.deviceIdentifier == deviceId }
            )
        )
        #expect(found.count == 1)
        #expect(found.first?.id == "adult-uid")

        // A row that already holds the identifier itself is not "another row": binding it
        // again changes nothing and is not refused.
        FirebaseAuthService.bindKeptRowToThisDevice(adult, in: context, deviceId: deviceId)
        #expect(adult.deviceIdentifier == deviceId)
    }
}

// MARK: - FR-26/FR-28f: the sticky child's re-admission exit (device pass 2026-08-17, wave 8)
//
// Owner report: a child removed from a family ("Family Account Paused") could not join another
// one. Every valid share code came back "We couldn't finish setting that up. Please check your
// connection and try the code again." — `child_gate.join.setup_incomplete`, which is worded as
// a retryable hiccup and was in fact a permanent state.
//
// FR-26 gives an orphaned flagged account exactly two exits: join a family, or delete the
// account. FR-28f requires at least one of them to stay reachable from the restricted surface
// itself, post-revocation. A dead end on re-admission is therefore not a papercut, it is a
// contract violation — the child has no third option and no way to report one.
//
// THE MECHANISM, as a shape rather than a stack trace. The consent exit's identity step was a
// single guard:
//
//     guard requiresProvisioning(hasFirebaseUid:category:) else {
//         try assertConsentExitSessionReady()   // throws setup_incomplete with no session
//         await publishConsentSeekingProfileIfNeeded()
//         return
//     }
//     ...the only mint in the method lives here...
//
// `requiresProvisioning` is FALSE for anyone holding a uid — which is the definition of a
// sticky post-revocation child. So that population always took the skip, and the skip cannot
// mint. Any way for their uid to outlive its Auth session (a remove-and-delete whose token
// refresh fails mid-attempt; a declaration this device never recorded, which is the scope
// `settleSessionlessChildIdentityIfNeeded` restricts itself to; a reinstall that kept the
// Keychain uid and lost UserDefaults) lands on `assertConsentExitSessionReady` and stays there.
//
// These tests pin the replacement: a TOTAL function with no refusing case.

@MainActor
struct FR26StickyChildReadmissionTests {

    private func makeStore() -> AgeGateStore {
        let suite = "FR26StickyChildReadmissionTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AgeGateStore(defaults: defaults)
    }

    // MARK: - The exit is total

    /// THE REGRESSION TEST. No combination of the facts the consent exit can observe about a
    /// child session may resolve to "there is nothing I can do" — because the exit's refusal
    /// is not recoverable by the child, and FR-26 leaves them nowhere else to go.
    ///
    /// This is the assertion whose absence let wave 6 ship: every prior test asked what the
    /// exit does with the states it MODELLED, and the locked-out child was in a state it had
    /// not modelled. Enumerating the whole input space is what makes that impossible again.
    @Test func noChildSessionEverReachesADeadEndAtTheConsentExit() {
        for hasUid in [true, false] {
            for hasSession in [true, false] {
                for category in [AgeGateCategory.under13, .teenAdult, nil] {
                    for isChildSession in [true, false] {
                        let resolution = ChildConsentRedemptionPolicy.resolution(
                            hasFirebaseUid: hasUid,
                            hasLiveAuthSession: hasSession,
                            isChildSession: isChildSession,
                            category: category
                        )
                        guard isChildSession || category == .under13 else {
                            #expect(
                                resolution == .passThrough,
                                "an adult session must not be routed through the child exit"
                            )
                            continue
                        }
                        // A child flow ALWAYS has something the device can do: redeem on the
                        // identity it holds, recover one whose session is gone, or mint.
                        let inputs = "hasUid=\(hasUid) hasSession=\(hasSession) category=\(String(describing: category))"
                        #expect(
                            resolution != .passThrough,
                            "\(inputs) left a child session with no action — this is the lockout"
                        )
                    }
                }
            }
        }
    }

    /// The reported state, named exactly: sticky child, uid in hand, session gone. The old code
    /// read this as "already provisioned, nothing to do" and then refused it for having no
    /// session. It is a RECOVERY, and recovery is not optional.
    @Test func theStickyChildWhoseSessionDiedIsRecoveredRatherThanRefused() {
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: true,
            hasLiveAuthSession: false,
            isChildSession: true,
            category: .under13
        ) == .settleThenProvision)

        // ...and the same child on a device whose epoch answer was cleared by a reinstall.
        // `category` alone cannot see them; `isChildSession` (server truth, or this device's
        // declared lineage) is why the widened input exists.
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: true,
            hasLiveAuthSession: false,
            isChildSession: true,
            category: nil
        ) == .settleThenProvision)
    }

    /// The ordinary post-revocation path, which must stay ordinary: live session on an existing
    /// uid ⇒ publish the profile (FR-83/FR-86 need the name and avatar on the pending row) and
    /// redeem. No mint, no detach, nothing destructive.
    @Test func theStickyChildWithALiveSessionSimplyRedeems() {
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: true,
            hasLiveAuthSession: true,
            isChildSession: true,
            category: .under13
        ) == .redeemWithExistingIdentity)
    }

    /// FR-60(b)'s original case is untouched: a local-first child with no identity at all still
    /// mints at share-code entry, and only there.
    @Test func theLocalFirstChildStillProvisionsAtShareCodeEntry() {
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: false,
            hasLiveAuthSession: false,
            isChildSession: false,
            category: .under13
        ) == .provision)
    }

    /// Adults never enter this machinery. An adult guest with no session is still refused at the
    /// exit's own gate, by `consentExitAccess`, exactly as before — widening the child path must
    /// not widen theirs.
    @Test func adultsAreUntouchedByTheChildRecovery() {
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: true,
            hasLiveAuthSession: false,
            isChildSession: false,
            category: .teenAdult
        ) == .passThrough)
        #expect(FriendsFamilyAccessPolicy.consentExitAccess(
            accountState: .localGuest, hasFirebaseSession: false, isDeclaredChildSession: false
        ) == .blockedNeedsSignIn)
    }

    /// The recovery has to actually LEAD somewhere: after the settle the child is a uid-less
    /// local-first child, and the mint must be permitted for them — including with the declared
    /// child lineage the ratchet keeps forever.
    @Test func theRecoveredChildCanActuallyMintAgain() {
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: false,
            hasLiveAuthSession: false,
            isChildSession: true,
            category: .under13
        ) == .provision)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .under13,
            isConsentSeekingRedemption: true,
            hasDeclaredChildHistory: true
        ) == true)
    }

    /// The other half of "leads somewhere", and the one the reinstall shape needs: the mint's
    /// own gate refuses an epoch with NO answer, and `bindPendingDeclaration` refuses to bind
    /// one — so a sticky child whose answer was cleared would mint nothing, or worse mint an
    /// UNDECLARED uid. Re-asserting the under-13 answer for a session already known to be a
    /// child is what makes the new uid bindable and declarable.
    @Test func aClearedEpochAnswerIsReassertedSoTheMintIsDeclarable() {
        let store = makeStore()
        // The reinstall shape: no answer, but the device (or the server) knows this is a child.
        #expect(store.category == nil)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: store.category, isConsentSeekingRedemption: true
        ) == false)
        store.bindPendingDeclaration(toUserId: "fresh-uid")
        #expect(store.isPendingDeclaration(userId: "fresh-uid") == false)

        // What the consent exit does about it — protective direction only, and only for a
        // session already classified as a child.
        store.recordAnswer(.under13)

        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: store.category, isConsentSeekingRedemption: true
        ) == true)
        store.bindPendingDeclaration(toUserId: "fresh-uid")
        #expect(store.isPendingDeclaration(userId: "fresh-uid") == true)
    }

    // MARK: - The write window is about intent, not about provisioning

    /// The wave-6 hold's scope error, stated as the thing that was wrong with it.
    ///
    /// The exemption was `isConsentSeekingProvisioning` — "this uid is inside the mint
    /// sequence". Provisioning is the one thing a sticky child does NOT do, so the window
    /// could never open for them: the population FR-26 says needs re-admission most was the
    /// population structurally excluded from the window that makes re-admission legible to a
    /// captain. The input is now `isSeekingConsentNow`, and this is the row that proves the
    /// difference.
    /// SRS §3.1.1 item 3 (owner ruling 2026-08-26): the window serves ADMISSION, never
    /// refusal. A decline must not provision, publish, or open the window — §312.5(c)(1)
    /// covers identity collected in pursuit of consent, and a refusal pursues nothing.
    /// The policy is what `FamilyInviteDetailViewModel` switches on; pinning it here means
    /// re-wrapping the decline path cannot happen without failing this test.
    @Test func aDeclineNeverEntersTheConsentSeekingWindow() {
        #expect(ChildConsentRedemptionPolicy.inviteResponseSeeksConsent(accept: true))
        #expect(!ChildConsentRedemptionPolicy.inviteResponseSeeksConsent(accept: false))
    }

    @Test func theWindowOpensForASeekingChildWhoIsNotBeingProvisioned() {
        // No mint, no pending request — and the window is OPEN, because the child is pursuing
        // admission right now. Under the wave-6 reading this was `true` (held).
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: false,
            isSeekingConsentNow: true
        ) == false)
    }

    /// The window is scoped to the ATTEMPT, and it must close again. Latching it open is the
    /// wave-6 cloud-footprint bug returning by another door.
    @Test func theWindowClosesWhenTheAttemptEnds() {
        let store = makeStore()
        #expect(store.isSeekingConsent(userId: "kid") == false)

        store.beginConsentSeeking(userId: "kid")
        #expect(store.isSeekingConsent(userId: "kid") == true)
        // Identity-bound: another uid on the same device is not in the window.
        #expect(store.isSeekingConsent(userId: "other-kid") == false)
        #expect(store.isSeekingConsent(userId: nil) == false)

        store.endConsentSeeking(userId: "kid")
        #expect(store.isSeekingConsent(userId: "kid") == false)
    }

    /// A consent-seeking attempt can SWAP identities mid-flight (settle → fresh mint), so the
    /// close cannot be "the uid we opened with". Both have to go, or the retired one stays
    /// latched open for the life of the process.
    @Test func anIdentitySwapMidAttemptLeavesNoWindowLatchedOpen() {
        let store = makeStore()
        store.beginConsentSeeking(userId: "stale-uid")
        store.beginConsentSeeking(userId: "fresh-uid")

        store.endAllConsentSeeking()

        #expect(store.isSeekingConsent(userId: "stale-uid") == false)
        #expect(store.isSeekingConsent(userId: "fresh-uid") == false)
    }

    /// The wave-6 hold is NOT weakened. A child who is not seeking consent — settled, nobody
    /// deciding, just changing an avatar — is held exactly as `FR60UnconsentedChildCloudFootprintTests`
    /// requires, at BOTH choke points, including the repository writers that used to pass a
    /// hardcoded `false` and now read the real window.
    @Test func aChildWhoIsNotSeekingConsentIsStillHeld() {
        let store = makeStore()
        #expect(store.isSeekingConsent(userId: "kid") == false)
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: false,
            isSeekingConsentNow: store.isSeekingConsent(userId: "kid")
        ) == true)

        // And the window is per-identity, so an unrelated child's open attempt cannot release
        // this one's hold.
        store.beginConsentSeeking(userId: "sibling")
        #expect(UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: true,
            isFamilyApprovalPending: false,
            isSeekingConsentNow: store.isSeekingConsent(userId: "kid")
        ) == true)
    }

    /// The window is in-memory ONLY. A persisted window would survive the kill that a stalled
    /// attempt invites, and an unconsented child's cloud footprint would be open forever.
    @Test func theWindowDoesNotSurviveAFreshStoreOverTheSameDefaults() {
        let suite = "FR26WindowPersistence-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let first = AgeGateStore(defaults: defaults)
        first.beginConsentSeeking(userId: "kid")
        #expect(first.isSeekingConsent(userId: "kid") == true)

        // A new store over the same backing defaults is the closest a test gets to a relaunch.
        let relaunched = AgeGateStore(defaults: defaults)
        #expect(relaunched.isSeekingConsent(userId: "kid") == false)
    }

    // MARK: - The deleted-account variant

    /// The owner's second reading of the same report ("Deleting became family account paused").
    /// If the captain used remove-AND-delete, the account really is gone and the correct
    /// behaviour is a local settle followed by a FRESH mint — a different outcome from the
    /// alive-account child above, reached by a different route, and both must work.
    @Test func theDeletedAccountVariantSettlesAndReMints() {
        let store = makeStore()
        store.recordAnswer(.under13)
        let deadUid = "deleted-child-uid"
        store.bindPendingDeclaration(toUserId: deadUid)
        store.markChildDeclarationSent(userId: deadUid)

        // A confirmed-absent server read on a declaration this device delivered is the only
        // combination that proves deletion (FR-60(c)).
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true,
            documentStatus: .confirmedAbsent,
            wasDeclaredByThisDevice: store.isDeclaredChildUserId(deadUid)
        ) == true)

        // The settle retires the uid forever...
        store.markIdentityDetached(userId: deadUid)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: deadUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == true)

        // ...and the child is then an ordinary local-first child, who mints.
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: false,
            hasLiveAuthSession: false,
            isChildSession: true,
            category: .under13
        ) == .provision)
        #expect(GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: .under13,
            isConsentSeekingRedemption: true,
            hasDeclaredChildHistory: store.hasDeclaredChildHistory
        ) == true)

        // The FRESH uid is not detached and not held — the ratchet is uid-scoped, so it retires
        // the dead identity without following the child onto the new one.
        let freshUid = "re-minted-child-uid"
        #expect(store.isIdentityDetached(freshUid) == false)
        store.bindPendingDeclaration(toUserId: freshUid)
        store.markChildDeclarationSent(userId: freshUid)
        #expect(AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: freshUid,
            pendingDeclarationUserIds: store.pendingDeclarationUserIds,
            detachedIdentityUserIds: store.detachedIdentityUserIds
        ) == false)
    }

    /// An unreadable server (offline, App Check, a token refresh that just failed) is NEVER
    /// evidence of deletion — but it must not strand the child either. The read says nothing,
    /// so the detach does not fire; the SESSION is what decides, and a dead session is
    /// recovered on its own evidence.
    @Test func anUnreadableServerNeitherDeletesNorStrands() {
        #expect(DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: true,
            documentStatus: .unknown,
            wasDeclaredByThisDevice: true
        ) == false)

        // This is the exact sequence the device hit: the zombie read comes back `.unknown`
        // because the deleted account's token refresh failed — which ALSO killed the session.
        // Re-reading the session after the read is what turns a dead end into a recovery.
        #expect(ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: true,
            hasLiveAuthSession: false,
            isChildSession: true,
            category: .under13
        ) == .settleThenProvision)
    }
}

// §3.1.1 item 7 (2026-08-28): the refresh-failure classifier behind `.deadIdentity`.
// A forced token refresh consults the Auth server; only these verdicts may end a
// session — anything network-shaped must stay indistinguishable from offline.
struct IdentityRefreshVerdictTests {

    @Test func definitiveDeathCodesAreExactlyTheTerminalAuthVerdicts() {
        for code in [
            AuthErrorCode.userNotFound.rawValue,
            AuthErrorCode.userDisabled.rawValue,
            AuthErrorCode.userTokenExpired.rawValue,
            AuthErrorCode.invalidUserToken.rawValue,
        ] {
            #expect(IdentityRefreshVerdict.isDefinitiveIdentityDeath(
                domain: AuthErrorDomain, code: code
            ) == true)
        }
    }

    @Test func networkShapedAndForeignFailuresNeverEndASession() {
        #expect(IdentityRefreshVerdict.isDefinitiveIdentityDeath(
            domain: AuthErrorDomain, code: AuthErrorCode.networkError.rawValue
        ) == false)
        #expect(IdentityRefreshVerdict.isDefinitiveIdentityDeath(
            domain: AuthErrorDomain, code: AuthErrorCode.internalError.rawValue
        ) == false)
        #expect(IdentityRefreshVerdict.isDefinitiveIdentityDeath(
            domain: AuthErrorDomain, code: AuthErrorCode.tooManyRequests.rawValue
        ) == false)
        // The right code in the wrong domain is somebody else's error.
        #expect(IdentityRefreshVerdict.isDefinitiveIdentityDeath(
            domain: "SomeOtherDomain", code: AuthErrorCode.userNotFound.rawValue
        ) == false)
    }
}
