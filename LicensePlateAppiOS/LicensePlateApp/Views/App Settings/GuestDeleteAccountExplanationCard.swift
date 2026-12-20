//
//  GuestDeleteAccountExplanationCard.swift
//  LicensePlateApp
//
//  What a guest's deletion removes (owner 2026-12-05, guest delete). Presentational only:
//  `DeleteAccountView` picks this card from `AccountDeletionViewModel.route`.
//
//  Server guest: no friends/family row (a guest has neither), no purchases row (a guest
//  does not buy), and a trips row without "for the other players" (a guest plays solo).
//  Local Account: nothing is stored on our servers, so no records sentence.
//

import SwiftUI

struct GuestDeleteAccountExplanationCard: View {
    /// True for a Local Account (no uid): this phone is wiped, no server call.
    let isLocalOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.red)
                    .accessibilityHidden(true)

                Text(headingKey.localized)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 12) {
                DeleteAccountConsequenceRow(
                    icon: "map",
                    text: "Your profile, XP, ranks, and achievements will be deleted, along with the trips and discoveries on this device.".localized
                )
                if !isLocalOnly {
                    DeleteAccountConsequenceRow(
                        icon: "person.3",
                        text: "Trips only you played are deleted. Trips you played with others stay on our servers, with your account replaced by an anonymous placeholder. Another player's phone that already saved a finished trip may still show your username on it.".localized
                    )
                }
                DeleteAccountConsequenceRow(
                    icon: "shippingbox",
                    text: "Virtual items and unlocks will be lost.".localized
                )
            }

            if !isLocalOnly {
                Text("We keep a record that the account was deleted, and any consent records, for as long as we operate RoadTrip Royale; they hold ID numbers, dates, and technical details such as the phone model, but no names or contact details. Most other activity records are deleted after 12 months, and our server logs after 30 days. Some service providers, such as Google, keep data on their own schedules. See section 9 of our Privacy Policy.".localized)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
    }

    private var headingKey: String {
        isLocalOnly
            ? "This deletes your account, trips, and discoveries from this device, right away. A Local Account is not stored on our servers, so nothing is deleted there. Some service providers, such as Google, keep data on their own schedules."
            : "This permanently deletes your account from our servers and this device, right away."
    }
}

// MARK: - Previews

#Preview("Guest delete card — server guest") {
    AppBackgroundView {
        ScrollView {
            GuestDeleteAccountExplanationCard(isLocalOnly: false)
                .padding(20)
        }
    }
}

#Preview("Guest delete card — server guest (dark)") {
    AppBackgroundView {
        ScrollView {
            GuestDeleteAccountExplanationCard(isLocalOnly: false)
                .padding(20)
        }
    }
    .preferredColorScheme(.dark)
}

#Preview("Guest delete card — Local Account") {
    AppBackgroundView {
        ScrollView {
            GuestDeleteAccountExplanationCard(isLocalOnly: true)
                .padding(20)
        }
    }
}

#Preview("Guest delete card — server guest, large text") {
    AppBackgroundView {
        ScrollView {
            GuestDeleteAccountExplanationCard(isLocalOnly: false)
                .padding(20)
        }
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}
