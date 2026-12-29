//
//  ProgressionItemPictureView.swift
//  LicensePlateApp
//
//  The picture of an earned item. Decorative: the name stands next to it.
//

import SwiftUI

struct ProgressionItemPictureView: View {
    let picture: ProgressionItemPresentation.Picture
    /// Width of a license; an avatar is half as wide.
    var width: CGFloat = 168

    var body: some View {
        Group {
            switch picture {
            case .avatar(let id):
                AvatarImageView(avatarId: id, size: width / 2)
            case .licenseStyle(let id):
                UserDriversLicenseCard(
                    license: .stylePreview,
                    width: width,
                    style: LicenseCosmetic.first(id).style.staticPreview
                ) {
                    LicensePortraitPlaceholder()
                }
                .allowsHitTesting(false)   // no flip: it shows the style, not a license
            }
        }
        .accessibilityHidden(true)
    }
}

private extension UserDriversLicense {
    /// Nobody's license, to show a style on.
    static let stylePreview = UserDriversLicense(
        holderName: "RoadTrip Royale",
        userName: "roadtrip",
        issueDate: Date(timeIntervalSince1970: 1_767_268_800),
        rankLevel: 1,
        rankTitle: "rank.rookie_rider.title".localized,
        statesProvincesFound: 0,
        totalStatesProvinces: 101,
        platesFound: 0,
        tripsTaken: 0,
        gamesPlayed: 0,
        gamesWon: 0,
        xp: 0,
        score: 0
    )
}

#Preview("Item pictures") {
    VStack(spacing: 24) {
        ProgressionItemPictureView(picture: .licenseStyle(id: "carbon"))
        ProgressionItemPictureView(picture: .licenseStyle(id: "midnight"))
        ProgressionItemPictureView(picture: .avatar(id: "raccoon"))
    }
    .padding()
}
