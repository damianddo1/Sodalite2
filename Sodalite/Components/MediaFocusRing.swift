import SwiftUI

/// The ring half of the focus gesture. Its settle time is `FocusResponse.card`'s and not a literal:
/// the ring eased over 0.2 while every cast portrait and every Seerr episode still lifted over 0.15,
/// so the two halves of one gesture arrived at different times on the same element (Sodalite#130).
///
/// Prefer ``init(cornerRadius:isFocused:)``. The ring is drawn `outset` points OUTSIDE the content
/// it marks, and a rounded rectangle offset outward by d has radius `r + d`, so a ring that reuses
/// the content's radius rounds tighter than the corner it hugs and leaves the ground showing as a
/// dark crescent in each corner. Five of the seven rectangular sites did exactly that, because a
/// bare `Shape` parameter asks every call site to know a geometry rule that nothing states
/// (Sodalite#134). Passing the CONTENT's radius and letting the ring derive its own removes the
/// question. The shape initializer stays for `Capsule`, which is unaffected: a capsule offset
/// outward is still a capsule.
struct MediaFocusRing<Shape: InsettableShape>: View {
    let shape: Shape
    let isFocused: Bool

    /// How far outside the content the ring sits. Also its stroke width, since `strokeBorder`
    /// strokes inward from the path: the stroke therefore spans exactly the gap it is padded into,
    /// and its inner edge lands on the content's own edge.
    ///
    /// Thin on Apple TV, where the glow behind the card does the announcing (DESIGN.md).
    static var outset: CGFloat {
        #if os(tvOS)
        2
        #else
        4
        #endif
    }

    #if os(tvOS)
    @Environment(\.artworkLight) private var light
    @Environment(\.ringCastsShadow) private var castsShadow
    /// Mostly white, with about a third of the artwork's own colour.
    private var color: Color { light.one.overWhite(0.35) }
    #else
    @Environment(\.appearanceTheme) private var appearanceTheme
    private var color: Color { appearanceTheme.palette.focus.color }
    #endif

    @ViewBuilder
    var body: some View {
        #if os(tvOS)
        if let rectangle = shape as? RoundedRectangle {
            PreparedFocusRing(
                radius: rectangle.cornerSize.width, outset: Self.outset, color: color,
                castsShadow: castsShadow, isFocused: isFocused)
        } else {
            drawn
        }
        #else
        drawn
        #endif
    }

    private var drawn: some View {
        shape
            .strokeBorder(
                color,
                lineWidth: Self.outset
            )
            .padding(-Self.outset)
            .shadow(
                color: color.opacity(isFocused ? 0.32 : 0),
                radius: 9
            )
            .opacity(isFocused ? 1 : 0)
            .animation(FocusResponse.card.animation, value: isFocused)
            .accessibilityHidden(true)
    }
}

extension MediaFocusRing where Shape == RoundedRectangle {

    /// Rings a rounded-rectangular content of `cornerRadius`, staying concentric with it.
    init(cornerRadius: CGFloat, isFocused: Bool) {
        self.init(
            shape: RoundedRectangle(cornerRadius: cornerRadius + MediaFocusRing.outset),
            isFocused: isFocused
        )
    }
}

/// The on-panel focus stroke, the sibling of ``MediaFocusRing``. The two widths look like drift and
/// are not: the ring is drawn OUTSIDE artwork it must not cover, so it owns the 4pt it is padded
/// into, while this one is drawn INSIDE a panel's own edge, where 4pt would eat the padding the
/// content is laid out against. What was drift is that three rows carried 2 and one card carried 4
/// against 36 at 3 (Sodalite#134).
enum FocusStroke {
    /// Width of the tinted stroke on a panel, a row, a tile or a chip.
    static let width: CGFloat = 3
}

extension View {

    /// Draws the app's focus stroke on this view's own edge.
    func focusStroke<S: InsettableShape>(_ shape: S, isFocused: Bool) -> some View {
        overlay(
            shape
                .strokeBorder(.tint, lineWidth: FocusStroke.width)
                .opacity(isFocused ? 1 : 0)
        )
    }

    /// Convenience for the common rounded-rectangular panel.
    func focusStroke(cornerRadius: CGFloat, isFocused: Bool) -> some View {
        focusStroke(RoundedRectangle(cornerRadius: cornerRadius), isFocused: isFocused)
    }
}

#if os(tvOS)
/// The ring, its halo and the shadow under the lifted card as finished pictures, and nothing at all on a
/// card without the focus. Live, each card on screen cost the graphics chip about three extra passes on
/// every frame, for shadows that only one of them showed.
private struct PreparedFocusRing: View {
    let radius: CGFloat
    let outset: CGFloat
    let color: Color
    let castsShadow: Bool
    let isFocused: Bool

    var body: some View {
        Color.clear
            .overlay {
                if isFocused {
                    ZStack {
                        if castsShadow { FocusRingPicture(kind: .shadow, radius: radius, color: .black) }
                        // A new picture for a new colour, so that one fades into the other.
                        FocusRingPicture(kind: .ring, radius: radius, color: color)
                            .id(color)
                            .transition(.opacity)
                    }
                    .padding(-(outset + FocusRingPicture.margin))
                    .transition(.opacity)
                }
            }
            .animation(FocusResponse.card.animation, value: isFocused)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// One stretchable picture around a rounded rectangle of any size. Stretched by the graphics chip, like
/// the top bar's droplet.
struct FocusRingPicture: UIViewRepresentable {
    enum Kind: Hashable { case ring, shadow }

    let kind: Kind
    let radius: CGFloat
    let color: Color

    /// Room for the halo and the shadow around the shape.
    static let margin: CGFloat = 48
    /// From the corner's end to where the edge looks the same all along.
    private static let settle: CGFloat = 27
    private struct Key: Hashable {
        let kind: Kind
        let radius: CGFloat
        var isCircle = false
    }
    private static var known: [Key: UIImage] = [:]

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleToFill
        view.isUserInteractionEnabled = false
        view.image = Self.picture(kind, radius: radius)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        view.tintColor = UIColor(color)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    static func picture(_ kind: Kind, radius: CGFloat) -> UIImage? {
        let key = Key(kind: kind, radius: radius)
        if let picture = known[key] { return picture }
        let side = 2 * (radius + settle) + 2
        let renderer = ImageRenderer(content: Art(kind: kind, radius: radius)
            .frame(width: side, height: side)
            .padding(margin))
        renderer.scale = 2
        let cap = margin + radius + settle
        let picture = renderer.uiImage?
            .resizableImage(withCapInsets: UIEdgeInsets(top: cap, left: cap, bottom: cap, right: cap), resizingMode: .stretch)
            .withRenderingMode(.alwaysTemplate)
        known[key] = picture
        return picture
    }

    /// The same around a circle, in its own size.
    static func circle(_ kind: Kind, radius: CGFloat) -> UIImage? {
        let key = Key(kind: kind, radius: radius, isCircle: true)
        if let picture = known[key] { return picture }
        let renderer = ImageRenderer(content: Art(kind: kind, radius: radius, isCircle: true)
            .frame(width: 2 * radius, height: 2 * radius)
            .padding(margin))
        renderer.scale = 2
        let picture = renderer.uiImage?.withRenderingMode(.alwaysTemplate)
        known[key] = picture
        return picture
    }

    private struct Art: View {
        let kind: Kind
        let radius: CGFloat
        var isCircle = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: isCircle ? .circular : .continuous)
            switch kind {
            case .ring:
                shape.strokeBorder(.white, lineWidth: MediaFocusRing<RoundedRectangle>.outset)
                    .shadow(color: .white.opacity(0.32), radius: 9)
            case .shadow:
                // Cut out under the card, so it can lie over the artwork with the ring. A little
                // smaller than the role says: it grows with the card.
                let role = isCircle ? FocusResponse.card.withShadow(opacity: 0.3, radius: 10, y: 5) : .card
                if let shadow = role.shadow {
                    let growth = (1 + FocusResponse.card.scale) / 2
                    shape.fill(.black)
                        .shadow(color: .black.opacity(shadow.opacity), radius: shadow.radius / growth, y: shadow.y / growth)
                        .overlay { shape.fill(.black).blendMode(.destinationOut) }
                        .compositingGroup()
                }
            }
        }
    }
}
#endif
