import Foundation

/// The colours of Nexus, written down once for the app and the Top Shelf extension.
///
/// Orange marks progress, switches, the current choice, labels and loading. Focus keeps the
/// artwork's own colours and a white ring. `AccentColor.colorset` repeats `orange`, since an asset
/// cannot read this file; `AccentHexTests` keeps the two together.
nonisolated enum NexusPalette {
    /// Highlights, and the light end of a gradient.
    static let amber: UInt32 = 0xFFA02E
    /// The main accent.
    static let orange: UInt32 = 0xFF6A13
    /// The dark end of the logo's gradient. Never alone: a plain red reads as an error.
    static let ember: UInt32 = 0xE0261B
    /// The lit tip of the logo, a step lighter than `amber`.
    static let logoLight: UInt32 = 0xFFB03A
    /// The accent where white text stands on it, or where it stands on light glass.
    static let deepOrange: UInt32 = 0xB8480A
    /// Text and glyphs on solid orange or amber.
    static let ink: UInt32 = 0x1B0C03
}
