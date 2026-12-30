//
//  DriversLicenseWalletView.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 6/19/26.
//

//  A cosmetics catalog and a "locker" screen for browsing / equipping the
//  license skins defined by `LicenseStyle` (see UserDriversLicenseCard.swift).
//
//  Ownership is the host app's data — pass `ownedIDs` and bind `equippedID`.
//  The locker is purely a view over that state; it doesn't persist anything.
//
//      DriversLicenseWalletView(license: me,
//                        ownedIDs: player.ownedCosmeticIDs,
//                        equippedID: $player.equippedCosmeticID) {
//          Image("avatar").resizable().scaledToFill()   // the player's character
//      }
//

import SwiftUI

// MARK: - Rarity

enum LicenseRarity: Int, CaseIterable, Comparable {
    case common, rare, epic, legendary, mythic

    var title: String {
        switch self {
        case .common:    return "Common".localized
        case .rare:      return "Rare".localized
        case .epic:      return "Epic".localized
        case .legendary: return "Legendary".localized
        case .mythic:    return "Mythic".localized
        }
    }

    var color: Color {
        switch self {
        case .common:    return Color(red: 0.55, green: 0.58, blue: 0.62)
        case .rare:      return Color(red: 0.20, green: 0.62, blue: 0.92)
        case .epic:      return Color(red: 0.60, green: 0.32, blue: 0.86)
        case .legendary: return Color(red: 0.96, green: 0.66, blue: 0.12)
        case .mythic:    return Color(red: 0.95, green: 0.23, blue: 0.46)
        }
    }

    /// Check-mark color on `color`: dark on the light Legendary gold (white was unreadable).
    var glyphOnColor: Color { self == .legendary ? .black.opacity(0.75) : .white }

    static func < (lhs: LicenseRarity, rhs: LicenseRarity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Unlock source

/// How a license style unlocks. Starter and season styles are owned by everyone today
/// (`LicenseCosmeticStore.computeOwnedIDs`); a rank style is owned only once the progression
/// catalog grants it (the level or achievement lives there, never here); the account sources
/// unlock exactly like avatars of the same source — same rule, color, icon and label (`membership`).
enum UnlockSource {
    case starter
    case rankUp
    case seasonPass(String)
    case signedUp
    case gold
    case royale
    case family
    case founder

    /// The avatar unlock source with the same rule; nil for starter / rank / season.
    var membership: AvatarUnlockSource? {
        switch self {
        case .starter, .rankUp, .seasonPass: return nil
        case .signedUp: return .signedUp
        case .gold:     return .gold
        case .royale:   return .royale
        case .family:   return .family
        case .founder:  return .founder
        }
    }

    /// Same words and icons as the avatar groups (Starter = the guest avatars, Season = the
    /// seasonal ones), so the two screens never name one unlock type two ways.
    /// `lockText`: the catalog's words for a rank style ("Rank 5" or an achievement's title).
    func label(_ lockText: ProgressionItemLockText?) -> String {
        if let membership { return membership.localizedLabel }
        switch self {
        case .rankUp:                return (lockText ?? .unavailable).label
        case .seasonPass(let name):  return "Season · %@".localized(name.localized)
        default:                     return AvatarUnlockSource.guest.localizedLabel
        }
    }

    var icon: String {
        if let membership { return membership.lockIconName }
        switch self {
        case .rankUp:     return "chevron.up.circle.fill"
        case .seasonPass: return AvatarUnlockSource.seasonal.lockIconName
        default:          return AvatarUnlockSource.guest.lockIconName
        }
    }

    /// The unlock-type color (card source tag, popup capsule): the avatar color for account
    /// sources; starter green (as Free avatars), rank indigo, season cyan (as Seasonal avatars).
    var badgeTint: Color {
        if let membership { return membership.tint }
        switch self {
        case .rankUp:     return .indigo
        case .seasonPass: return AvatarUnlockSource.seasonal.tint
        default:          return AvatarUnlockSource.guest.tint
        }
    }

    /// Icon / text color on `badgeTint`.
    var badgeGlyph: Color { membership?.badgeGlyph ?? .white }
}

// MARK: - Catalog entry

struct LicenseCosmetic: Identifiable {
    let id: String
    let name: String
    let style: LicenseStyle
    let rarity: LicenseRarity
    let source: UnlockSource

    init(id: String, name: String, style: LicenseStyle,
         rarity: LicenseRarity, source: UnlockSource) {
        self.id = id
        self.name = name
        self.style = style
        self.rarity = rarity
        self.source = source
    }

    /// Display name in the app's language; `name` stays the English catalog key.
    var localizedName: String { name.localized }
}

extension LicenseCosmetic {

    /// The full grantable set. Add rows here as new passes / tiers ship.
    /// Which style needs which account (sign up, Gold, Royale, family, founder) was picked
    /// by hand on 2026-12-03 to exercise every source — change the `source` freely.
    static let catalog: [LicenseCosmetic] = [
        LicenseCosmetic(id: "standard", name: "Standard Issue", style: .standard,
                        rarity: .common, source: .starter),

        LicenseCosmetic(id: "carbon", name: "Carbon Edition", style: .carbonEdition,
                        rarity: .rare, source: .rankUp),
        LicenseCosmetic(id: "summer", name: "Summer Road", style: .summerRoad,
                        rarity: .rare, source: .signedUp),
        LicenseCosmetic(id: "emerald", name: "Emerald Trail", style: .emeraldTrail,
                        rarity: .rare, source: .family),

        LicenseCosmetic(id: "winter", name: "Winter Frost", style: .winterFrost,
                        rarity: .epic, source: .seasonPass("Winter Frost")),
        LicenseCosmetic(id: "gold", name: "Gold Foil", style: .goldFoil,
                        rarity: .epic, source: .gold),
        LicenseCosmetic(id: "platinum", name: "Platinum Foil", style: .platinumFoil,
                        rarity: .epic, source: .rankUp),

        LicenseCosmetic(id: "midnight", name: "Midnight Drive",
                        style: LicenseStyle(palette: .midnight, finish: .holographic,
                                            trim: .glow,
                                            emblem: LicenseEmblem(symbol: "moon.stars.fill"),
                                            animatedShine: true),
                        rarity: .legendary, source: .rankUp),
        LicenseCosmetic(id: "neon", name: "Neon Nights", style: .neonNights,
                        rarity: .legendary, source: .seasonPass("Neon Nights")),

        LicenseCosmetic(id: "founder", name: "Founder", style: .founder,
                        rarity: .mythic, source: .founder)
    ]

    static func first(_ id: String) -> LicenseCosmetic {
        catalog.first { $0.id == id } ?? catalog[0]
    }
}

extension LicenseStyle {
    /// A copy with the sweeping shine disabled — for grids / thumbnails where
    /// many simultaneous animations would be wasteful.
    var staticPreview: LicenseStyle {
        var copy = self
        copy.animatedShine = false
        return copy
    }
}

// MARK: - Tile

struct CosmeticTile<Portrait: View>: View {

    let cosmetic: LicenseCosmetic
    let license: UserDriversLicense
    let isOwned: Bool
    let isEquipped: Bool
    var cardWidth: CGFloat = 150
    /// The catalog's words for a rank style; nil for the other sources.
    var lockText: ProgressionItemLockText? = nil
    @ViewBuilder var portrait: () -> Portrait
    let onTap: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// At the regular text sizes several cards share a row: every text stays on one line and
    /// shrinks to fit, so the cards of a row keep one height in every language (owner 2026-12-30).
    /// At the accessibility sizes one card fills the row and its texts wrap at full size.
    private var keepsOneLine: Bool { !dynamicTypeSize.isAccessibilitySize }

    private var rarityColor: Color { cosmetic.rarity.color }
    private var sourceLabel: String { cosmetic.source.label(lockText) }
    /// VoiceOver: what to do while a rank style is locked, else where the style comes from.
    private var spokenSource: String { isOwned ? sourceLabel : (lockText?.instruction ?? sourceLabel) }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 9) {
                ZStack {
                    UserDriversLicenseCard(license: license, width: cardWidth,
                                    style: cosmetic.style.staticPreview) { portrait() }
                        .allowsHitTesting(false)          // tile owns the tap, not the flip
                        .saturation(isOwned ? 1 : 0)
                        .opacity(isOwned ? 1 : 0.5)

                    if !isOwned { lockOverlay }
                }
                .overlay(alignment: .topTrailing) {
                    if isEquipped { equippedCheck.padding(6) }
                }

                VStack(spacing: 4) {
                    if keepsOneLine {
                        OneLineLabel(text: cosmetic.localizedName, font: .subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    } else {
                        Text(cosmetic.localizedName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                    CardRarityLine(rarity: cosmetic.rarity, stateText: isEquipped ? "Equipped".localized : nil,
                                   singleLine: keepsOneLine)
                    // Where the style comes from. On a locked card it is grayed like the license
                    // above it (owner 2026-12-05 chose the gray; the avatar screen matches).
                    UnlockSourceTag(label: sourceLabel, systemImage: cosmetic.source.icon,
                                    tint: cosmetic.source.badgeTint, glyph: cosmetic.source.badgeGlyph,
                                    singleLine: keepsOneLine)
                        .saturation(isOwned ? 1 : 0)
                        .opacity(isOwned ? 1 : 0.5)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isEquipped ? rarityColor : rarityColor.opacity(0.22),
                              lineWidth: isEquipped ? 2.5 : 1))
            .shadow(color: isEquipped ? rarityColor.opacity(0.45) : .clear, radius: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(cosmetic.localizedName), \(cosmetic.rarity.title), \(spokenSource)")
        .accessibilityValue(
            isOwned
                ? (isEquipped ? "Equipped".localized : "Unlocked".localized)
                : "Locked".localized   // the label already names the unlock type
        )
        .accessibilityHint(isOwned ? "Double tap to select".localized : "Double tap for unlock options".localized)
    }

    private var lockOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cardWidth * 0.05, style: .continuous)
                .fill(.black.opacity(0.28))
            VStack(spacing: 4) {
                Image(systemName: cosmetic.source.icon).font(.system(size: 16, weight: .bold))
                Text(sourceLabel).font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .padding(6)
        }
    }

    private var equippedCheck: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .black))
            .foregroundStyle(cosmetic.rarity.glyphOnColor)
            .frame(width: 22, height: 22)
            .background(rarityColor, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
    }
}

// MARK: - Wallet screen

struct DriversLicenseWalletView<Portrait: View>: View {

    let license: UserDriversLicense
    var cosmetics: [LicenseCosmetic] = LicenseCosmetic.catalog
    let ownedIDs: Set<String>
    /// Per rank style id, how to earn it (`LicenseCosmeticStore.lockTexts`).
    var lockTexts: [String: ProgressionItemLockText] = [:]
    @Binding var equippedID: String
    /// Tapping a locked style — the host shows `LicenseStyleUnlockPopupView`.
    var onLockedTap: ((LicenseCosmetic) -> Void)? = nil
    /// The badge worn as the stamp on the front. With it the screen shows one part at a time, the
    /// styles or the badges; nil shows the styles only. The host shows a locked badge's explanation
    /// (`lockedItemExplanation`) and puts the picked badge on `license`.
    var badges: BadgePickerViewModel? = nil
    @ViewBuilder var portrait: () -> Portrait

    @State var part: Part = .style

    enum Part: String, CaseIterable, Identifiable {
        case style, badge
        var id: String { rawValue }

        /// Short, for the segment.
        var segmentTitle: String { "license_picker.part.\(rawValue)".localized }
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all, unlocked, locked
        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .all: return "All".localized
            case .unlocked: return "Unlocked".localized
            case .locked: return "Locked".localized
            }
        }
    }
    @State private var filter: Filter = .all

    private var equipped: LicenseCosmetic {
        cosmetics.first { $0.id == equippedID } ?? cosmetics[0]
    }

    private var visible: [LicenseCosmetic] {
        cosmetics
            .filter { c in
                switch filter {
                case .all:      return true
                case .unlocked: return ownedIDs.contains(c.id)
                case .locked:   return !ownedIDs.contains(c.id)
                }
            }
            .sorted { lhs, rhs in
                let lo = ownedIDs.contains(lhs.id), ro = ownedIDs.contains(rhs.id)
                if lo != ro { return lo && !ro }                  // owned first
                if lhs.rarity != rhs.rarity { return lhs.rarity > rhs.rarity }
                return lhs.name < rhs.name
            }
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// One card per row at accessibility text sizes, so names and tags are not broken mid-word.
    private var columns: [GridItem] {
        dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 168), spacing: 14)]
    }

    var body: some View {
        GeometryReader { geo in
            let heroWidth = min(geo.size.width - 32, 360)
            let tileWidth: CGFloat = dynamicTypeSize.isAccessibilitySize ? min(heroWidth - 40, 300) : 150
            ScrollView {
                VStack(spacing: 18) {

                    // Equipped hero — fully interactive (tap to flip).
                    UserDriversLicenseCard(license: license, width: heroWidth, style: equipped.style) {
                        portrait()
                    }
                    .padding(.top, 4)

                    if badges != nil { partPicker }

                    if part == .badge, let badges {
                        BadgePickerGrid(viewModel: badges)
                    } else {
                        styleGrid(tileWidth: tileWidth)
                    }
                }
                .padding(16)
            }
        }
    }

    @ViewBuilder private var partPicker: some View {
        let picker = Picker("license_picker.part.title".localized, selection: $part) {
            ForEach(Part.allCases) { Text($0.segmentTitle).tag($0) }
        }
        // A segment cannot wrap or grow with the text: a menu at accessibility text sizes.
        if dynamicTypeSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
                .tint(Color.Theme.primaryBlue)
                .frame(minHeight: 44)
        } else {
            picker.pickerStyle(.segmented)
        }
    }

    @ViewBuilder private func styleGrid(tileWidth: CGFloat) -> some View {
        header
        Picker("Filter".localized, selection: $filter) {
            ForEach(Filter.allCases) { Text($0.localizedTitle).tag($0) }
        }
        .pickerStyle(.segmented)

        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(visible) { cosmetic in
                CosmeticTile(cosmetic: cosmetic,
                             license: license,
                             isOwned: ownedIDs.contains(cosmetic.id),
                             isEquipped: cosmetic.id == equippedID,
                             cardWidth: tileWidth,
                             lockText: lockTexts[cosmetic.id],
                             portrait: portrait) {
                    guard ownedIDs.contains(cosmetic.id) else {
                        onLockedTap?(cosmetic)
                        return
                    }
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        equippedID = cosmetic.id
                    }
                }
            }
        }
    }

    /// Title left, count right; stacked at accessibility text sizes so neither is broken mid-word.
    private var header: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            VStack(alignment: .leading, spacing: 1) {
                Text("Explorers license styles".localized).font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text(equipped.localizedName)
                    .font(.subheadline).foregroundStyle(equipped.rarity.color)
                    .accessibilityLabel("\("Equipped".localized): \(equipped.localizedName)")
            }
            if !stacked { Spacer() }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 1) {
                Text("\(ownedIDs.count)/\(cosmetics.count)")
                    .font(.title3.weight(.heavy)).foregroundStyle(.primary)
                Text("Unlocked".localized.uppercased())
                    .font(.caption2.weight(.bold)).kerning(0.8).foregroundStyle(.secondary)
            }
            // Read as one line, as on the avatar screen: "Unlocked: 3/10".
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\("Unlocked".localized): \(ownedIDs.count)/\(cosmetics.count)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Locked style popup

/// Shown when a locked style is tapped; same look and buttons as `AvatarUnlockPopupView`.
/// The button comes from `LockedItemOfferPolicy` (SRS L37), passed in by the host: "Upgrade" for a
/// registered adult, "Create Account" for a guest, the parent notice for a child (COPPA F-7,
/// FR-34). Rank, season, family and founder styles explain only.
struct LicenseStyleUnlockPopupView: View {
    let cosmetic: LicenseCosmetic
    let onDismiss: () -> Void
    /// SRS L37: the host's answer from `LockedItemOfferPolicy` (via `PaywallViewModel`).
    let offer: LockedItemOffer
    /// A guest's line on a Gold or Royale style; replaces `message` when set.
    var guestNoteKey: String? = nil
    /// Called by "Upgrade" with `cosmetic.source.membership` when `offer == .paywall`.
    var onShowPaywall: ((AvatarUnlockSource) -> Void)? = nil
    /// Called by "Create Account" when `offer == .createAccount`.
    var onCreateAccount: (() -> Void)? = nil
    /// The catalog's words for a rank style.
    var lockText: ProgressionItemLockText? = nil

    private var title: String {
        switch cosmetic.source {
        case .starter:              return "Available to everyone".localized
        case .rankUp:               return (lockText ?? .unavailable).instruction
        case .seasonPass:           return "Seasonal unlock".localized
        case .signedUp:             return "Sign up to unlock".localized
        case .gold:                 return "Gold member style".localized
        case .royale:               return "Royale member style".localized
        case .family:               return "Join a family to unlock".localized
        case .founder:              return "Founder exclusive".localized
        }
    }

    private var message: String? {
        switch cosmetic.source {
        case .starter:              return nil
        case .rankUp:               return (lockText ?? .unavailable).message
        case .seasonPass(let name): return "This style comes with the %@ season.".localized(name.localized)
        case .signedUp:             return "Create an account to use this style and keep your progress on every device.".localized
        case .gold:                 return "Upgrade to Gold to unlock this style and more.".localized
        case .royale:               return "Upgrade to Royale for access to this style.".localized
        case .family:               return "Join or create a family to unlock family styles.".localized
        case .founder:              return "This style is for our founding members.".localized
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
                .accessibilityHidden(true)

            VStack(spacing: 14) {
                Text(cosmetic.localizedName)
                    .font(.system(.headline, design: .rounded))
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    Image(systemName: cosmetic.source.icon)
                    Text(cosmetic.source.label(lockText))
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(cosmetic.source.badgeGlyph)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(cosmetic.source.badgeTint, in: Capsule())
                .accessibilityElement(children: .combine)
                Text(title)
                    .font(.system(.subheadline, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .multilineTextAlignment(.center)
                if let message = guestNoteKey?.localized ?? message {
                    Text(message)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // COPPA F-7 (FR-34-amended/D-14): child sessions keep the CTA area
                // as parent-directed information above the Done button.
                if offer == .childNotice {
                    ChildPremiumInlineNotice(textKey: "child_gate.premium.license_style_inline")
                }

                UnlockPopupButtonRow {
                    Button {
                        onDismiss()
                    } label: {
                        Text("Done".localized)
                            .font(.system(.subheadline, design: .rounded))
                            .fontWeight(.medium)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .accessibleButton(label: "Done".localized, hint: "Dismiss".localized)

                    LockedItemOfferButton(
                        offer: offer,
                        onShowPaywall: {
                            if let source = cosmetic.source.membership { onShowPaywall?(source) }
                        },
                        onCreateAccount: { onCreateAccount?() }
                    )
                }
            }
            .unlockPopupCard()
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}

// MARK: - Previews

private struct DemoAvatar: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.95, green: 0.55, blue: 0.20),
                                    Color(red: 0.90, green: 0.30, blue: 0.45)],
                           startPoint: .top, endPoint: .bottom)
            GeometryReader { g in
                Image(systemName: "figure.wave")
                    .resizable().scaledToFit()
                    .frame(width: g.size.width * 0.55, height: g.size.height * 0.55)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(.white)
            }
        }
    }
}

private struct LockerDemo: View {
    var part: DriversLicenseWalletView<PreviewPortrait>.Part = .style
    @State private var equipped = "neon"
    @State private var locked: LicenseCosmetic?
    @StateObject private var badges = BadgePickerViewModel(
        user: AppUser(userName: "scout", avatarId: "raccoon", equippedBadgeId: "compass"),
        grants: ProgressionItemGrants(
            catalog: ProgressionCatalogProvider.shared.current, rankLevel: 4, earnedAchievementIds: []
        )
    )
    private let owned: Set<String> = ["standard", "summer", "winter", "midnight", "neon"]

    /// As the host does it: the picked badge is the card's stamp before it is saved.
    private var license: UserDriversLicense {
        var shown = UserDriversLicense.sample
        shown.stamp = badges.pickedId.flatMap(UserBadgeCatalog.definition(byId:)).map(UserDriversLicenseBuilder.stamp(for:))
        return shown
    }

    var body: some View {
        DriversLicenseWalletView(license: license, ownedIDs: owned, lockTexts: ["carbon": .previewRank], equippedID: $equipped,
                                 onLockedTap: { locked = $0 }, badges: badges, portrait: { PreviewPortrait() }, part: part)
        .lockedItemExplanation($badges.explained)
        .overlay {
            if let locked {
                LicenseStyleUnlockPopupView(cosmetic: locked, onDismiss: { self.locked = nil },
                                            offer: locked.source.membership.map {
                                                LockedItemOfferPolicy.offer(source: $0, isAnonymousOrLocalGuest: false,
                                                                            isCredentialed: true, posture: .confirmedNonChild)
                                            } ?? .explainOnly,
                                            onShowPaywall: { _ in self.locked = nil },
                                            lockText: locked.id == "carbon" ? .previewRank : nil)
            }
        }
    }
}

#Preview("Locker — Light") { LockerDemo() }

#Preview("Locker — Dark") { LockerDemo().preferredColorScheme(.dark) }

#Preview("Locker, badge part") { LockerDemo(part: .badge) }

#Preview("Locker, badge part, dark") { LockerDemo(part: .badge).preferredColorScheme(.dark) }

#Preview("Locker, badge part, largest text") { LockerDemo(part: .badge).dynamicTypeSize(.accessibility5) }

#Preview("Locked style popup — Founder") {
    LicenseStyleUnlockPopupView(cosmetic: LicenseCosmetic.first("founder"), onDismiss: {}, offer: .explainOnly)
}

#Preview("Locked style popup — Gold") {
    LicenseStyleUnlockPopupView(cosmetic: LicenseCosmetic.first("gold"), onDismiss: {}, offer: .paywall,
                                onShowPaywall: { _ in })
}

#Preview("Locked style popup — Gold (guest)") {
    LicenseStyleUnlockPopupView(cosmetic: LicenseCosmetic.first("gold"), onDismiss: {}, offer: .createAccount,
                                guestNoteKey: LockedItemOfferPolicy.guestPaidItemNoteKey, onCreateAccount: {})
}

#Preview("Locked style popup — Summer Road (guest), dark") {
    LicenseStyleUnlockPopupView(cosmetic: LicenseCosmetic.first("summer"), onDismiss: {}, offer: .createAccount,
                                onCreateAccount: {})
        .preferredColorScheme(.dark)
}

#Preview("Locked style popup — Gold (child), large text") {
    LicenseStyleUnlockPopupView(cosmetic: LicenseCosmetic.first("gold"), onDismiss: {}, offer: .childNotice)
        .dynamicTypeSize(.accessibility3)
}

#Preview("Locked style popup — Family") {
    LicenseStyleUnlockPopupView(cosmetic: LicenseCosmetic.first("emerald"), onDismiss: {}, offer: .explainOnly)
}

#Preview("Locked style popup — Rank") {
    LicenseStyleUnlockPopupView(cosmetic: LicenseCosmetic.first("carbon"), onDismiss: {}, offer: .explainOnly,
                                lockText: .previewRank)
}
