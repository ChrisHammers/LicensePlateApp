//
//  LabelFit.swift
//  LicensePlateApp
//
//  One rule for a label (owner 2026-12-18 and 2026-12-19): a label is never cut.
//  - Where the row can grow taller (a Settings row): the label keeps its FULL size and wraps
//    onto as many lines as it needs. A single long word is broken by the system across lines
//    (the owner's choice C of 2026-12-19, the full wrap: a title shrunk small is of no use to
//    the person who chose a large text size).
//  - In a box of a fixed size (the three tiles of the trip and game screens, the game screen's
//    tabs): one word stays on one line, several words use at most `maxLines` lines, and the
//    label shrinks as far as it needs.
//

import SwiftUI

nonisolated enum LabelFit {

    /// How far a label in a fixed box may shrink. Owner 2026-12-18: a label is never cut; it
    /// takes the largest size that fits. 0.1 is "no practical limit": `minimumScaleFactor` must
    /// be above 0, and SwiftUI shrinks only as far as needed. (It was 0.7 at first; a word then
    /// ended in "…" at the large text sizes.)
    static let minimumScale: CGFloat = 0.1

    /// The limit the three tiles of the trip and game screens name at their call sites: the
    /// same value, kept as its own name so the tiles' rule can be read where it is used.
    static let tileMinimumScale: CGFloat = minimumScale

    /// Whether `text` is a single word: after trimming the ends, it has no breaking whitespace
    /// inside (space, tab, newline). A non-breaking space (U+00A0, U+202F, as in French "Quoi ?")
    /// does not split words, nor does a hyphen or a slash. The empty string is a single word.
    static func isSingleWord(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.unicodeScalars.contains { scalar in
            CharacterSet.whitespacesAndNewlines.contains(scalar) && !nonBreakingSpaces.contains(scalar)
        }
    }

    private static let nonBreakingSpaces: Set<Unicode.Scalar> = ["\u{00A0}", "\u{202F}", "\u{2007}"]
}

private struct LabelFitModifier: ViewModifier {
    let singleWord: Bool
    let alignment: TextAlignment
    let maxLines: Int?
    let minimumScale: CGFloat

    func body(content: Content) -> some View {
        if singleWord, maxLines != nil {
            content
                .lineLimit(1)
                .minimumScaleFactor(minimumScale)
        } else if let maxLines {
            // A tile of a fixed height: wrap, but stay inside it. Without the limit a caption of
            // several words grew past the tile (seen on the simulator 2026-12-18: "JUEGO
            // TERMINADO" in a narrow tile drew above and below its background).
            content
                .lineLimit(maxLines)
                .minimumScaleFactor(minimumScale)
                .multilineTextAlignment(alignment)
        } else {
            // Where the row can grow: full size, as many lines as needed, one word or several.
            // No `minimumScaleFactor` here: a self-sizing List row shrinks every label that is
            // allowed to shrink, even with room to spare (seen on the simulator 2026-12-18).
            content
                .multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    /// Applies the label-fit rule for `text` (the string this view shows). Leave `maxLines` nil
    /// where the row can grow taller: the label then keeps its full size and wraps with
    /// `alignment`. Give `maxLines` for a label inside a box of a fixed size (a tile, a tab): one
    /// word stays on one line, several words wrap onto at most that many lines, and the label
    /// shrinks as far as it needs, so it never draws outside its box and is never cut.
    /// `minimumScale` is how far it may shrink there: by default `LabelFit.minimumScale`, no
    /// practical limit.
    func labelFit(
        for text: String,
        alignment: TextAlignment = .center,
        maxLines: Int? = nil,
        minimumScale: CGFloat = LabelFit.minimumScale
    ) -> some View {
        modifier(LabelFitModifier(
            singleWord: LabelFit.isSingleWord(text),
            alignment: alignment,
            maxLines: maxLines,
            minimumScale: minimumScale
        ))
    }
}

// MARK: - A tile that follows its row

extension View {
    /// A tile that takes the size its row gives it without adding to that size. The content is
    /// laid out INSIDE the box: a caption of two lines makes the tile no taller than its
    /// neighbours, it shrinks to fit instead (owner 2026-12-18, the three tiles of the trip and
    /// game screens: "some other way to not allow the size to change. It should be static per
    /// screen size."). Use it for the tile whose words change (START / END / ENDED …); the
    /// tiles with a number set the row's height (`keepsHeight(of:)`). Put the tile's background
    /// after this.
    func followsRowSize() -> some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(self)
    }

    /// A tile whose size comes from `reference`, not from its own words: `reference` is laid out
    /// hidden and the tile's content is drawn inside the box it makes. Give it the tile's texts
    /// in a form that never shrinks or wraps (a digit over a digit): the row then has one height
    /// per screen and text size, in every language and state (owner 2026-12-18: "It should be
    /// static per screen size."). Without it a tile whose word shrinks is shorter than one whose
    /// word fits, so the row's height followed the words at the large text sizes (seen on the
    /// simulator 2026-12-18: the Spanish game screen's row was lower than the trip screen's).
    /// Used by the two count tiles; the middle tile follows them with `followsRowSize()`. Put
    /// the tile's background after this.
    func keepsHeight<Reference: View>(of reference: Reference) -> some View {
        reference
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(self)
    }
}

// MARK: - A text that is never cut

extension View {
    /// For a text that was seen cut off with "…" (owner 2026-12-30: a cut text is always fixed).
    /// At the regular text sizes it stays on one line and shrinks as far as it needs; at the
    /// accessibility sizes it wraps at full size, because a text shrunk small is of no use to the
    /// person who chose a large one.
    func neverCut() -> some View {
        modifier(NeverCutModifier())
    }
}

private struct NeverCutModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            content.fixedSize(horizontal: false, vertical: true)
        } else {
            content.lineLimit(1).minimumScaleFactor(LabelFit.minimumScale)
        }
    }
}

// MARK: - One line in a card of a grid

/// One line of text that shrinks as far as it needs to fit its width, and still takes the height
/// of a full-size line. For a card in a grid row: a second line makes that card taller than its
/// neighbours, and a shrunk text reports its smaller height, which makes it shorter (owner
/// 2026-12-30, the license style cards in Spanish: shrink to fit, no second line).
struct OneLineLabel: View {
    let text: String
    let font: Font

    var body: some View {
        ZStack {
            Text(" ").font(font).hidden().accessibilityHidden(true)
            Text(text).font(font).lineLimit(1).minimumScaleFactor(LabelFit.minimumScale)
        }
    }
}

// MARK: - Previews

#Preview("Never cut: one line that shrinks; wraps at the largest size") {
    VStack(alignment: .leading, spacing: 12) {
        Text("• Acceso anticipado a futuras ediciones limitadas").font(.subheadline).neverCut()
        Text("• Acceso anticipado a futuras ediciones limitadas").font(.subheadline).neverCut()
            .dynamicTypeSize(.accessibility3)
    }
    .frame(width: 272, alignment: .leading)
    .padding()
}

#Preview("One line label: same height, short and long") {
    HStack(alignment: .top, spacing: 8) {
        ForEach(["Founder", "Temporada · Escarcha de invierno"], id: \.self) { name in
            OneLineLabel(text: name, font: .caption2.weight(.semibold))
                .padding(6)
                .frame(width: 130)
                .background(Color.gray.opacity(0.2), in: Capsule())
        }
    }
    .padding()
}

#Preview("Label fit: narrow tile") {
    HStack(spacing: 8) {
        ForEach(["END", "FIN", "TERMINAR", "DÉMARRER", "Trip not started"], id: \.self) { caption in
            VStack(spacing: 6) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(.title2, design: .rounded))
                    .accessibilityHidden(true)
                Text(caption)
                    .font(.system(.caption, design: .rounded))
                    .fontWeight(.semibold)
                    .labelFit(for: caption, maxLines: 2, minimumScale: LabelFit.tileMinimumScale)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(width: 80, height: 90)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.red))
        }
    }
    .padding()
}

#if DEBUG
/// The row of three tiles of the trip and game screens, as they build it: two count tiles that
/// keep the height of a hidden "0" over "0", and a middle tile that follows the row.
private struct LabelFitTileRowPreview: View {
    let found: String
    let middle: String
    let remaining: String

    private func count(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(.title, design: .rounded))
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(LabelFit.tileMinimumScale)
                .layoutPriority(1)
            Text(caption)
                .font(.system(.caption, design: .rounded))
                .fontWeight(.medium)
                .labelFit(for: caption, maxLines: 2, minimumScale: LabelFit.tileMinimumScale)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
    }

    private func countTile(_ value: String, _ caption: String) -> some View {
        count(value, caption)
            .keepsHeight(of: count("0", "0"))
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.Theme.background))
    }

    var body: some View {
        HStack(spacing: 12) {
            countTile("0", found)
            VStack(spacing: 6) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(.title2, design: .rounded))
                    .accessibilityHidden(true)
                Text(middle)
                    .font(.system(.caption, design: .rounded))
                    .fontWeight(.semibold)
                    .labelFit(for: middle, maxLines: 2, minimumScale: LabelFit.tileMinimumScale)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .followsRowSize()
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.red))
            countTile("101", remaining)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 32)
    }
}

/// Every row must come out the same height, whatever its words.
private struct LabelFitTileRowsPreview: View {
    var body: some View {
        VStack(spacing: 24) {
            LabelFitTileRowPreview(found: "FOUND", middle: "END", remaining: "TOTAL")
            LabelFitTileRowPreview(found: "FOUND", middle: "GAME ENDED", remaining: "REMAINING")
            LabelFitTileRowPreview(found: "ENCONTRADAS", middle: "Viaje no iniciado", remaining: "RESTANTES")
            LabelFitTileRowPreview(found: "TROUVÉES", middle: "DÉMARRER", remaining: "RESTANTES")
        }
        .frame(width: 390)
    }
}

#Preview("Label fit: the row of three tiles") {
    LabelFitTileRowsPreview()
}

#Preview("Label fit: the row of three tiles, largest text") {
    LabelFitTileRowsPreview()
        .dynamicTypeSize(.accessibility5)
}
#endif

#Preview("Label fit: narrow settings rows") {
    List {
        SettingNavigationRow(
            title: "Privacy & Permissions",
            description: "Manage location, microphone, notifications, and other permissions",
            icon: "hand.raised.fill"
        ) {}
        SettingNavigationRow(
            title: "New Trip/Game Defaults",
            description: "Set default countries, tracking, and voice settings for new trips and games",
            icon: "plus.circle.fill"
        ) {}
        SettingNavigationRow(
            title: "Acknowledgements",
            description: "Open source libraries and SDKs we use",
            icon: "doc.text.fill"
        ) {}
    }
    .listStyle(.insetGrouped)
    .frame(width: 300)
}

#Preview("Label fit: settings rows, largest text (a long word wraps at full size)") {
    List {
        SettingNavigationRow(
            title: "Acknowledgements",
            description: "Open source libraries and SDKs we use",
            icon: "doc.text.fill"
        ) {}
        SettingNavigationRow(
            title: "Profile",
            description: "Edit username and manage account",
            icon: "person.crop.circle"
        ) {}
    }
    .listStyle(.insetGrouped)
    .frame(width: 390, height: 1200)
    .environment(\.dynamicTypeSize, .accessibility5)
}
