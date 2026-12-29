//
//  AvatarVariant.swift
//  LicensePlateApp
//
//  The colors an avatar can be shown in. The picked one is `AppUser.equippedAvatarVariantId`, only
//  the id: how a variant is made (in code, a drawn image, later a mask for the outfit) is decided
//  here and can change without touching what is stored.
//  Gold and royal purple are kept for paying customers: no earned variant uses them.
//

import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

struct AvatarVariant: Identifiable, Equatable, Sendable, AvatarExtra {

    enum Art: Equatable, Sendable {
        /// The avatar as it is drawn.
        case original
        /// Made in code from the avatar's own image.
        case treatment(AvatarVariantTreatment)
        /// Avatar id to image name. The variant exists for these avatars only.
        case drawn([String: String])
    }

    let id: String
    let source: AvatarExtraSource
    let art: Art
    /// The avatars it works on; nil is all of them.
    var avatarIds: Set<String>? = nil

    var localizedName: String { "avatar_variant.\(id).name".localized }
    var itemRef: ProgressionCatalogItemRef { ProgressionCatalogItemRef(kind: .avatarVariant, id: id) }

    func applies(toAvatarId avatarId: String) -> Bool {
        if case .drawn(let images) = art, images[avatarId] == nil { return false }
        return avatarIds?.contains(avatarId) ?? true
    }

    /// An avatar to show the variant on where there is no player.
    var sampleAvatarId: String? {
        let ids = AvatarCatalog.guestAvatarIds + AvatarCatalog.allAvatars.map(\.id)
        return ids.first(where: applies(toAvatarId:))
    }
}

enum AvatarVariantTreatment: String, Sendable {
    /// Neutral silver with a cool tint.
    case steel
}

enum AvatarVariantCatalog {

    /// Never stored: a player with the plain avatar has no `equippedAvatarVariantId`.
    static let original = AvatarVariant(id: "original", source: .free, art: .original)

    // One sample; the real ones are the owner's.
    static let all: [AvatarVariant] = [
        original,
        AvatarVariant(id: "steel", source: .catalogOnly, art: .treatment(.steel)),
    ]

    static func definition(byId id: String) -> AvatarVariant? {
        all.first { $0.id == id }
    }

    /// The variant to draw for a stored pick. A pick that does not work on this avatar draws the
    /// original and stays stored: it is back when the player changes to an avatar it works on.
    static func shown(variantId: String?, onAvatarId avatarId: String?) -> AvatarVariant {
        guard let avatarId, let variant = variantId.flatMap({ definition(byId: $0) }),
              variant.applies(toAvatarId: avatarId) else { return original }
        return variant
    }
}

/// The avatar's picture in a variant. One made in code is made once per avatar and kept, not
/// worked out again for each row.
enum AvatarVariantImages {

    /// Large enough for the biggest avatar on screen (150 pt at 3x).
    private static let maxPixels: CGFloat = 512
    private static let context = CIContext()
    private static let cache = NSCache<NSString, UIImage>()

    /// Falls back to the plain avatar when the variant cannot be made.
    static func image(of avatar: AvatarItem, in variant: AvatarVariant) -> UIImage? {
        switch variant.art {
        case .original:
            return UIImage(named: avatar.assetName)
        case .drawn(let images):
            return images[avatar.id].flatMap { UIImage(named: $0) } ?? UIImage(named: avatar.assetName)
        case .treatment(let treatment):
            let key = "\(treatment.rawValue)|\(avatar.id)" as NSString
            if let kept = cache.object(forKey: key) { return kept }
            guard let plain = UIImage(named: avatar.assetName) else { return nil }
            guard let made = apply(treatment, to: plain) else { return plain }
            cache.setObject(made, forKey: key)
            return made
        }
    }

    private static func apply(_ treatment: AvatarVariantTreatment, to image: UIImage) -> UIImage? {
        let longest = max(image.size.width, image.size.height) * image.scale
        guard longest > 0 else { return nil }
        let factor = min(1, maxPixels / longest) * image.scale
        let size = CGSize(width: (image.size.width * factor).rounded(), height: (image.size.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let input = CIImage(image: small) else { return nil }

        let output: CIImage?
        switch treatment {
        case .steel:
            let tint = CIFilter.colorMonochrome()
            tint.inputImage = input
            tint.color = CIColor(red: 0.86, green: 0.90, blue: 0.95)
            tint.intensity = 1
            output = tint.outputImage
        }
        return output
            .flatMap { context.createCGImage($0, from: input.extent) }
            .map { UIImage(cgImage: $0) }
    }
}
