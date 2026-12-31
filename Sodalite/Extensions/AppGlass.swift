#if !os(macOS)
import SwiftUI

/// The glass of the Sodalite2 look (DESIGN.md, "Glass"): Apple's own, with a hairline instead of an
/// outline and a hint of the selected title's colour. Never put one inside another.
struct AppGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    /// The title lighting this piece of glass; nil leaves the edge neutral.
    var light: ArtworkLight?
    /// Black under the text, for a bar bright artwork can pass behind. Nothing by default.
    var shade: Double = 0
    /// Apple's frosted glass instead of the clear one, where text would be read against text.
    var isFrosted = false
    /// Painted instead of live, for tiles that lie on a page's own quiet ground, where nothing passes
    /// behind them. Each live piece makes the graphics chip read the screen behind it again: the nine of
    /// Settings cost 63 ms at every visit, four frames of the Apple TV.
    var isDrawn = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    shape.fill(Color(white: 0.13))
                } else if isDrawn {
                    shape.fill(.black.opacity(0.18 + shade)).overlay { shape.fill(.white.opacity(0.055)) }
                } else {
                    Color.clear
                        .glassEffect((isFrosted ? Glass.regular : .clear).tint(.black.opacity(0.18 + shade)), in: shape)
                }
            }
            .overlay {
                // Changes at once, never through steps: a gradient edge is drawn by the processor, and
                // a fade would draw it again on every frame of a tab change.
                shape.strokeBorder(rim, lineWidth: 1).allowsHitTesting(false)
                    .transaction { $0.animation = nil }
            }
    }

    private var rim: LinearGradient {
        let lit = light.map { $0.one.color.opacity(0.42) } ?? .white.opacity(0.10)
        return LinearGradient(
            stops: [
                // Live glass has a glint of its own along the edge.
                .init(color: .white.opacity(isDrawn ? 0.36 : 0.23), location: 0),
                .init(color: .white.opacity(isDrawn ? 0.11 : 0.07), location: 0.45),
                .init(color: isDrawn && light == nil ? .white.opacity(0.17) : lit, location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }
}

extension View {
    func appGlass(in shape: some InsettableShape, light: ArtworkLight? = nil, shade: Double = 0,
                  isFrosted: Bool = false, isDrawn: Bool = false) -> some View {
        modifier(AppGlass(shape: shape, light: light, shade: shade, isFrosted: isFrosted, isDrawn: isDrawn))
    }
}
#endif
