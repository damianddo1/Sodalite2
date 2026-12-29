#if os(tvOS)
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

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    shape.fill(Color(white: 0.13))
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
                .init(color: .white.opacity(0.23), location: 0),
                .init(color: .white.opacity(0.07), location: 0.45),
                .init(color: lit, location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }
}

extension View {
    func appGlass(in shape: some InsettableShape, light: ArtworkLight? = nil, shade: Double = 0,
                  isFrosted: Bool = false) -> some View {
        modifier(AppGlass(shape: shape, light: light, shade: shade, isFrosted: isFrosted))
    }
}
#endif
