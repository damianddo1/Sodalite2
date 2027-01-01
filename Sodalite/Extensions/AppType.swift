import CoreText
import SwiftUI

/// The app's text styles for the Sodalite2 look (DESIGN.md, "Type"): Inter, with exact weights off
/// its variable axis, in one place so no screen spells a size or a weight of its own.
///
/// Subtitles never come through here, they keep their own fonts. Where Inter cannot be loaded every
/// style falls back to the system font at the same size and the nearest weight.
nonisolated enum AppType {

    /// Weights between Apple's nine steps, which is what the variable font is bundled for.
    enum Weight {
        static let body: CGFloat = 480
        static let control: CGFloat = 540
        static let selected: CGFloat = 590
        static let heading: CGFloat = 650
        static let display: CGFloat = 720
    }

    /// The bundled font's PostScript name (`Resources/Fonts/Inter.ttf`).
    static let postScriptName = "Inter-Regular"

    // OpenType axis tags, as the four-character codes Core Text wants.
    private static let weightAxis = 0x7767_6874 // 'wght'
    private static let opticalAxis = 0x6F70_737A // 'opsz'

    /// Inter at an exact weight, or nil when the font is not in the bundle.
    static func interFont(size: CGFloat, weight: CGFloat) -> CTFont? {
        let variation: [Int: CGFloat] = [
            weightAxis: weight,
            // The axis runs 14 to 32; past that the display cut stays the display cut.
            opticalAxis: min(max(size, 14), 32),
        ]
        let attributes: [CFString: Any] = [
            kCTFontNameAttribute: postScriptName,
            kCTFontVariationAttribute: variation,
        ]
        let font = CTFontCreateWithFontDescriptor(
            CTFontDescriptorCreateWithAttributes(attributes as CFDictionary), size, nil
        )
        // Core Text answers an unknown name with a substitute rather than with nothing.
        guard CTFontCopyFamilyName(font) as String == "Inter" else { return nil }
        return font
    }

    /// Sora, for the title of Choose Profile and nothing else. nil where it is missing or has no letters for
    /// `text`: it writes Latin only, and the title is in the viewer's language.
    static func soraFont(size: CGFloat, weight: CGFloat, for text: String) -> CTFont? {
        let attributes: [CFString: Any] = [
            kCTFontNameAttribute: "Sora-Regular", kCTFontVariationAttribute: [weightAxis: weight],
        ]
        let font = CTFontCreateWithFontDescriptor(
            CTFontDescriptorCreateWithAttributes(attributes as CFDictionary), size, nil)
        guard CTFontCopyFamilyName(font) as String == "Sora" else { return nil }
        let letters = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: letters.count)
        return CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count) ? font : nil
    }

    static func font(size: CGFloat, weight: CGFloat) -> Font {
        if let inter = interFont(size: size, weight: weight) { return Font(inter) }
        return .system(size: size, weight: systemWeight(weight))
    }

    /// The nearest of Apple's steps, for the fallback.
    static func systemWeight(_ weight: CGFloat) -> Font.Weight {
        switch weight {
        case ..<450: .regular
        case ..<550: .medium
        case ..<680: .semibold
        default: .bold
        }
    }
}

// MARK: - Apple TV styles

#if os(tvOS)
extension AppType {
    /// A label in the top bar, at rest and on the selected tab. Same size on both, so only the
    /// weight changes as the droplet arrives.
    static let tab = font(size: 27, weight: Weight.control)
    static let tabSelected = font(size: 27, weight: Weight.selected)
    static let clock = font(size: 27, weight: Weight.control)

    static let button = font(size: 27, weight: Weight.selected)
    static let body = font(size: 28, weight: Weight.body)
    static let meta = font(size: 27, weight: Weight.control)

    static let rowTitle = font(size: 35, weight: Weight.heading)
    static let cardTitle = font(size: 25, weight: Weight.control)
    static let cardSubtitle = font(size: 22, weight: Weight.body)

    static let wideCardTitle = font(size: 28, weight: Weight.heading)

    static let railLetter = font(size: 22, weight: Weight.selected)

    /// The name of a page that is not a tab, such as a genre's.
    static let pageTitle = font(size: 60, weight: Weight.display)
    static let pageTitleTracking: CGFloat = 60 * -0.03

    /// The carousel's title where a title has no logo. Set with `displayTracking`.
    static let display = font(size: 80, weight: Weight.display)
    static let displayTracking: CGFloat = 80 * -0.03
}
#endif

// MARK: - iPhone styles

#if os(iOS)
/// The iPhone's text, set with `phoneText`. Every size grows with the text size chosen in Settings.
enum PhoneText {
    case pageTitle, rowTitle, body, control, facts
    case wideTitle, wideDetail, tileTitle
    case cardTitle, cardDetail, mark
    /// The banner's title where a title has no logo.
    case hero(CGFloat)

    var size: CGFloat {
        switch self {
        case .pageTitle: 32
        case .hero(let size): size
        case .tileTitle: 21
        case .rowTitle: 20
        case .wideTitle: 16
        case .body, .control: 15
        case .facts, .cardTitle: 14
        case .wideDetail, .cardDetail: 13
        case .mark: 11
        }
    }

    var weight: CGFloat {
        switch self {
        case .pageTitle, .hero: AppType.Weight.display
        case .tileTitle: 700
        case .rowTitle, .wideTitle: AppType.Weight.heading
        case .control, .mark: 600
        case .cardTitle: 560
        case .facts: AppType.Weight.control
        case .wideDetail: 500
        case .body, .cardDetail: AppType.Weight.body
        }
    }

    var tracking: CGFloat {
        switch self {
        case .pageTitle, .hero, .rowTitle, .tileTitle: -0.02
        default: 0
        }
    }

    private var grows: UIFont.TextStyle {
        switch self {
        case .pageTitle, .hero: .largeTitle
        case .tileTitle, .rowTitle: .title3
        default: .body
        }
    }

    private struct Key: Hashable { let size: CGFloat, weight: CGFloat }
    private static var fonts: [Key: Font] = [:]

    func scaled(_ textSize: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(textSize))
        return (UIFontMetrics(forTextStyle: grows).scaledValue(for: size, compatibleWith: traits) * 2).rounded() / 2
    }

    func font(_ textSize: DynamicTypeSize) -> Font {
        let key = Key(size: scaled(textSize), weight: weight)
        if let font = Self.fonts[key] { return font }
        let font = AppType.font(size: key.size, weight: weight)
        Self.fonts[key] = font
        return font
    }
}

private struct PhoneTextStyle: ViewModifier {
    let text: PhoneText
    var name: (words: String, width: CGFloat)?
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        let grown = text.scaled(textSize)
        // Only large text is held back, so a page at the usual size looks as it always did.
        let room = name.flatMap { textSize > .large ? PhoneText.room(for: $0.words, in: $0.width) : nil } ?? grown
        if room < grown {
            let size = max(room, text.size * 0.7)
            content.font(AppType.font(size: size, weight: text.weight)).tracking(size * text.tracking)
        } else {
            content.font(text.font(textSize)).tracking(grown * text.tracking)
        }
    }
}

extension PhoneText {
    /// The largest size at which the longest word still fits on a line. A narrow column breaks a longer
    /// one in the middle and does not try a smaller size first.
    static func room(for words: String, in width: CGFloat) -> CGFloat? {
        let font = UIFont.systemFont(ofSize: 100, weight: .heavy)
        let longest = words.split(whereSeparator: { $0.isWhitespace || $0 == "-" })
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        guard longest > 0, width > 0 else { return nil }
        return (width / (longest * 1.04) * 200).rounded(.down) / 2
    }
}

extension View {
    func phoneText(_ text: PhoneText) -> some View { modifier(PhoneTextStyle(text: text)) }

    /// A name beside a picture: large text grows only as far as its longest word stays whole.
    func phoneText(_ text: PhoneText, keeping name: String, in width: CGFloat) -> some View {
        modifier(PhoneTextStyle(text: text, name: (name, width)))
    }
}
#endif

extension View {
    /// The two lines under a card.
    func cardTitleStyle() -> some View {
        #if os(tvOS)
        font(AppType.cardTitle)
        #else
        font(.caption)
        #endif
    }

    func cardSubtitleStyle() -> some View {
        #if os(tvOS)
        font(AppType.cardSubtitle)
        #else
        font(.caption2)
        #endif
    }

    /// A Home row's heading: Inter on Apple TV, the size every other platform already had.
    func rowTitleStyle() -> some View {
        #if os(tvOS)
        font(AppType.rowTitle).tracking(-0.35)
        #else
        font(.title3).fontWeight(.semibold)
        #endif
    }
}
