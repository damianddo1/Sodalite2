#if os(iOS)
import SwiftUI

extension Color.Theme {
    /// The ground of every iPhone page.
    static let phoneGround = Color(red: 8 / 255, green: 8 / 255, blue: 11 / 255)
}

/// Behind the iPhone's Home: the picture of what lights the page, and its two colors. It stands still
/// while the page scrolls over it, and only finished pictures fade in it.
struct PhoneGround: View {
    let state: PhoneHomeLight

    var body: some View {
        PhonePicturedGround(
            art: state.art, light: state.light, height: state.metrics.art, isDimmed: state.lit != nil || !state.isAtBanner)
    }
}

/// The ground of Home and of every title's page.
struct PhonePicturedGround: View {
    let art: PhoneHomeLight.Art?
    let light: ArtworkLight
    let height: CGFloat
    let isDimmed: Bool

    var body: some View {
        GeometryReader { geometry in
            let height = min(height, geometry.size.height)
            ZStack(alignment: .top) {
                Color.Theme.phoneGround
                ZStack {
                    if let art {
                        PhoneArt(image: art.image)
                            .id(art.url)
                            .transition(.opacity)
                    }
                }
                .frame(width: geometry.size.width, height: height)
                .clipped()
                .opacity(isDimmed ? 0.22 : 1)
                .animation(.easeInOut(duration: 0.5), value: isDimmed)
                shades.frame(height: height)
                ZStack {
                    PhonePools(light: light)
                        .id("\(light)")
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shades: some View {
        let ground = Color.Theme.phoneGround
        return ZStack {
            LinearGradient(
                stops: [
                    .init(color: ground.opacity(0), location: 0.3), .init(color: ground.opacity(0.5), location: 0.74),
                    .init(color: ground.opacity(0.3), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            LinearGradient(
                stops: [.init(color: ground.opacity(0.42), location: 0), .init(color: ground.opacity(0), location: 0.62)],
                startPoint: .leading, endPoint: .trailing)
            LinearGradient(
                stops: [.init(color: ground.opacity(0), location: 0.45), .init(color: ground, location: 1)],
                startPoint: .top, endPoint: .bottom)
        }
    }
}

/// A picture filling its place, held a little right of its middle and above it, where faces are.
private struct PhoneArt: View {
    let image: UIImage

    var body: some View {
        GeometryReader { geometry in
            let box = geometry.size, own = image.size
            let ratio = max(box.width / max(own.width, 1), box.height / max(own.height, 1))
            let drawn = CGSize(width: own.width * ratio, height: own.height * ratio)
            Image(uiImage: image)
                .resizable()
                .frame(width: drawn.width, height: drawn.height)
                .offset(x: (box.width - drawn.width) * 0.62, y: (box.height - drawn.height) * 0.4)
        }
    }
}

private struct PhonePools: View {
    let light: ArtworkLight

    var body: some View {
        GeometryReader { geometry in
            pool(light.one.color, 0.34, CGSize(width: 0.80, height: 0.42), UnitPoint(x: 0.92, y: 0.04), geometry.size)
            pool(light.two.color, 0.50, CGSize(width: 0.95, height: 0.52), UnitPoint(x: 0, y: 1), geometry.size)
            pool(light.one.color, 0.52, CGSize(width: 0.90, height: 0.40), UnitPoint(x: 0.78, y: 1.08), geometry.size)
        }
        .clipped()
    }

    private func pool(
        _ color: Color, _ strength: Double, _ reach: CGSize, _ center: UnitPoint, _ page: CGSize
    ) -> some View {
        EllipticalGradient(
            colors: [color.opacity(strength), color.opacity(0)], center: .center,
            startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: page.width * reach.width * 2, height: page.height * reach.height * 2)
            .position(x: page.width * center.x, y: page.height * center.y)
    }
}

/// The glow of the lit card, on one layer behind all rows, so no row cuts it off.
struct PhoneGlowLayer: View {
    let state: PhoneHomeLight

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let lit = state.lit, let glow = lit.glow {
                PhoneGlowPicture(glow: glow, frame: lit.frame, slide: state.slide(of: lit.row))
                    .id(lit.turn)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PhoneGlowPicture: View {
    let glow: CGImage
    let frame: CGRect
    let slide: PhoneRowSlide

    var body: some View {
        let reach = PhoneGlow.reach
        Image(decorative: glow, scale: 1)
            .resizable()
            .frame(width: frame.width + 2 * reach, height: frame.height + 2 * reach)
            .opacity(0.85)
            .offset(x: frame.minX - reach - slide.offset, y: frame.minY - reach)
    }
}

/// Behind a page that has nothing on it yet.
struct PhoneLoadingGround: View {
    var body: some View {
        ZStack {
            Color.Theme.phoneGround
            RadialGradient(
                colors: [Color(red: 0.114, green: 0.129, blue: 0.188), .clear], center: UnitPoint(x: 0.92, y: 0),
                startRadius: 0, endRadius: 520)
            RadialGradient(
                colors: [Color(red: 0.141, green: 0.102, blue: 0.133), .clear], center: UnitPoint(x: 0, y: 1),
                startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }
}
#endif
