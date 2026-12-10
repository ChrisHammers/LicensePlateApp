//
//  LockedItemOfferPolicyTests.swift
//  LicensePlateAppTests
//
//  SRS L37 (owner 2026-12-05): the one rule for the button on a locked avatar or licence style.
//  A guest is offered "Create Account", never the paywall; a child gets the parent notice; only
//  a registered adult whose posture allows purchases gets the paywall.
//

import Testing
@testable import LicensePlateApp

@MainActor
struct LockedItemOfferPolicyTests {

    private static let allPostures: [ChildSessionPosture] = [
        .childDirected, .ratchetedAnonymous, .unresolved, .confirmedNonChild
    ]
    private static let saleSources: [AvatarUnlockSource] = [.signedUp, .gold, .royale]

    /// The three kinds of session the rule tells apart.
    private enum Viewer: CaseIterable {
        case anonymousOrLocalGuest   // no Firebase user, or an anonymous one
        case customTokenSession      // a transferred child: not anonymous, no credentials
        case registered              // e-mail (or other provider) account

        var isAnonymousOrLocalGuest: Bool { self == .anonymousOrLocalGuest }
        var isCredentialed: Bool { self == .registered }
    }

    private func offer(_ source: AvatarUnlockSource, _ viewer: Viewer, _ posture: ChildSessionPosture) -> LockedItemOffer {
        LockedItemOfferPolicy.offer(
            source: source,
            isAnonymousOrLocalGuest: viewer.isAnonymousOrLocalGuest,
            isCredentialed: viewer.isCredentialed,
            posture: posture
        )
    }

    /// Every input combination, one expected answer each.
    @Test func everyCombinationMatchesTheTable() {
        for source in AvatarUnlockSource.allCases {
            for viewer in Viewer.allCases {
                for posture in Self.allPostures {
                    let expected: LockedItemOffer
                    if !Self.saleSources.contains(source) {
                        expected = .explainOnly
                    } else if posture == .childDirected || posture == .ratchetedAnonymous {
                        expected = .childNotice
                    } else {
                        switch viewer {
                        case .anonymousOrLocalGuest: expected = .createAccount
                        case .customTokenSession: expected = .childNotice
                        case .registered: expected = posture == .confirmedNonChild ? .paywall : .childNotice
                        }
                    }
                    #expect(offer(source, viewer, posture) == expected,
                            "\(source.rawValue) / \(viewer) / \(posture.rawValue)")
                }
            }
        }
    }

    /// A Local Account (no Firebase user, posture unresolved) and an anonymous guest online
    /// after the fresh read both get "Create Account" on every item for sale.
    @Test func localAccountAndAnonymousGuestGetCreateAccount() {
        for source in Self.saleSources {
            #expect(offer(source, .anonymousOrLocalGuest, .unresolved) == .createAccount)
            #expect(offer(source, .anonymousOrLocalGuest, .confirmedNonChild) == .createAccount)
        }
    }

    /// The owner's rule: a guest never reaches the paywall, whatever the item or the posture.
    @Test func aGuestNeverGetsThePaywall() {
        for source in AvatarUnlockSource.allCases {
            for posture in Self.allPostures {
                #expect(offer(source, .anonymousOrLocalGuest, posture) != .paywall)
            }
        }
    }

    /// Check M3: a transferred child (custom-token session) always gets the parent notice on an
    /// item for sale, also when its posture is unresolved (reinstall, offline) — never
    /// "Create Account", which would replace the child's session with a new adult account.
    @Test func transferredChildAlwaysGetsTheChildNotice() {
        for source in Self.saleSources {
            for posture in Self.allPostures {
                #expect(offer(source, .customTokenSession, posture) == .childNotice)
            }
        }
    }

    /// A child posture wins over everything else, also for a guest on a phone that had a child.
    @Test func childPosturesGetTheChildNotice() {
        for source in Self.saleSources {
            for viewer in Viewer.allCases {
                #expect(offer(source, viewer, .childDirected) == .childNotice)
                #expect(offer(source, viewer, .ratchetedAnonymous) == .childNotice)
            }
        }
    }

    /// Only a registered adult confirmed this session reaches the paywall; offline he keeps
    /// today's notice.
    @Test func registeredAdultGetsThePaywallOnlyWhenConfirmed() {
        #expect(offer(.gold, .registered, .confirmedNonChild) == .paywall)
        #expect(offer(.royale, .registered, .confirmedNonChild) == .paywall)
        #expect(offer(.signedUp, .registered, .confirmedNonChild) == .paywall)
        #expect(offer(.gold, .registered, .unresolved) == .childNotice)
    }

    /// Items that are not for sale only explain, for everybody.
    @Test func itemsNotForSaleOnlyExplain() {
        let notForSale = AvatarUnlockSource.allCases.filter { !Self.saleSources.contains($0) }
        #expect(notForSale.count == AvatarUnlockSource.allCases.count - 3)
        for source in notForSale {
            for viewer in Viewer.allCases {
                for posture in Self.allPostures {
                    #expect(offer(source, viewer, posture) == .explainOnly)
                }
            }
        }
    }

    /// The guest's note shows only for "Create Account" on a Gold or Royale item.
    @Test func guestNoteOnlyForGuestOnPaidItems() {
        let key = "Create an account to access paid items."
        #expect(LockedItemOfferPolicy.guestPaidItemNoteKey == key)
        #expect(LockedItemOfferPolicy.guestNoteKey(source: .gold, offer: .createAccount) == key)
        #expect(LockedItemOfferPolicy.guestNoteKey(source: .royale, offer: .createAccount) == key)
        #expect(LockedItemOfferPolicy.guestNoteKey(source: .signedUp, offer: .createAccount) == nil)
        for other in [LockedItemOffer.explainOnly, .childNotice, .paywall] {
            #expect(LockedItemOfferPolicy.guestNoteKey(source: .gold, offer: other) == nil)
        }
    }
}
