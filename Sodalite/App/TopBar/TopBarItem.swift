#if os(tvOS)
import SwiftUI

/// Where focus can sit inside the top bar. The content's own focus stays the content's business.
enum TopBarFocus: Hashable {
    case item(ShellTab)
    /// The picture in the corner. Not a tab: the page stays as it is.
    case profile
}

/// One tab in the top bar: its title always, its icon where the design gives it one (DESIGN.md, "Top
/// bar"). The droplet behind the selected tab belongs to the bar, which slides one between items.
struct TopBarItem: View {
    let tab: ShellTab
    let isSelected: Bool
    /// The bar holds focus.
    let barIsFocused: Bool
    /// More tabs than fit with their titles: the others show their icon only, the way the bar always
    /// did before it had room for titles.
    var isCompact = false
    @Environment(\.barHasDiscover) private var barHasDiscover
    @FocusState.Binding var focus: TopBarFocus?
    let onClick: () -> Void

    private var isFocused: Bool { focus == .item(tab) }

    var body: some View {
        TopBarItemLabel(tab: tab, isSelected: isSelected, isCompact: isCompact)
            .contentShape(Capsule())
            // Only the selected tab takes focus while the bar is cold, so an up-press from the content
            // lands on it rather than on whichever tab happens to sit above (the sidebar's rule).
            .focusableSurface(barIsFocused || isSelected)
            .focused($focus, equals: .item(tab))
            .stableTap(isFocused: isFocused) {
                onClick()
            }
            .accessibilityLabel(tab.title(besideDiscover: barHasDiscover))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// What a tab draws, apart from its focus, so the bar can also measure a copy nobody can reach.
struct TopBarItemLabel: View {
    let tab: ShellTab
    let isSelected: Bool
    let isCompact: Bool
    @Environment(\.barHasDiscover) private var barHasDiscover

    private var showsTitle: Bool {
        tab != .settings && (!isCompact || isSelected)
    }

    private var showsIcon: Bool {
        !showsTitle || tab == .home || tab == .search || tab == .browse(.library)
    }

    var body: some View {
        HStack(spacing: TopBarMetrics.labelSpacing) {
            if showsIcon {
                // .monochrome: "tv" renders hierarchically and would otherwise ignore the colour.
                Image(systemName: tab.systemImage)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 25, weight: .medium))
                    .opacity(isSelected ? 1 : 0.77)
            }
            if showsTitle {
                // Both weights keep their place and only cross-fade, so a tab is as wide selected as
                // not and the bar never shifts under the droplet.
                let title = tab.title(besideDiscover: barHasDiscover)
                ZStack {
                    title.font(AppType.tabSelected).opacity(isSelected ? 1 : 0)
                    title.font(AppType.tab).opacity(isSelected ? 0 : 0.77)
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
        // Dimmed by opacity, not by colour: a colour in between is painted anew on every frame.
        .foregroundStyle(.white)
        .padding(.horizontal, TopBarMetrics.itemHorizontalPadding)
        .frame(height: TopBarMetrics.itemHeight)
    }
}

/// The soft glass droplet on the selected tab. Drawn, not `glassEffect`: it lies on the bar's glass,
/// and glass on glass is what the design rules out. Brighter while the bar holds focus, so the
/// remote's place is plain from the couch.
///
/// Shown as a finished, stretchable picture (`TopBarDroplet`). Drawn live, its gradients and shadows
/// were painted again on every frame of the slide from one tab to the next.
private struct TopBarDropletArt: View {
    let light: ArtworkLight
    let isFocused: Bool

    var body: some View {
        Capsule()
            .fill(LinearGradient(
                stops: [
                    .init(color: .white.opacity(isFocused ? 0.42 : 0.19), location: 0),
                    .init(color: .white.opacity(isFocused ? 0.22 : 0.08), location: 0.52),
                    .init(color: .white.opacity(isFocused ? 0.32 : 0.14), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            ))
            .overlay {
                // The artwork's colour, pooling along the lower edge.
                Capsule().fill(EllipticalGradient(
                    colors: [light.one.color.opacity(isFocused ? 0.62 : 0.42), light.one.color.opacity(0)],
                    center: UnitPoint(x: 0.5, y: 1.25), startRadiusFraction: 0, endRadiusFraction: 0.75
                ))
            }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(isFocused ? 0.85 : 0.48), location: 0),
                            .init(color: .white.opacity(isFocused ? 0.30 : 0.10), location: 0.38),
                            .init(color: .white.opacity(isFocused ? 0.26 : 0.08), location: 0.62),
                            .init(color: .white.opacity(isFocused ? 0.55 : 0.26), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: isFocused ? 2 : 1
                )
            }
            .shadow(color: .black.opacity(0.23), radius: 8, y: 3)
            .shadow(color: light.one.color.opacity(isFocused ? 0.45 : 0.16), radius: isFocused ? 16 : 11)
    }
}

struct TopBarDroplet: View {
    let light: ArtworkLight
    let isFocused: Bool

    /// Room for the soft light around the capsule.
    private static let margin: CGFloat = 40
    private static let width: CGFloat = 160
    private static var cache: [Key: UIImage] = [:]

    private struct Key: Hashable {
        let color: [Int]
        let isFocused: Bool
    }

    var body: some View {
        if let picture = Self.picture(light: light, isFocused: isFocused) {
            // Only the straight middle stretches; the round ends keep their shape at any width.
            StretchedPicture(picture: picture, cap: Self.margin + TopBarMetrics.itemHeight / 2 + 2)
                .padding(-Self.margin)
        }
    }

    /// A UIKit image view, whose stretching is the graphics chip's work. SwiftUI's own stretchable
    /// image is painted again by the processor for every width it passes through.
    private struct StretchedPicture: UIViewRepresentable {
        let picture: UIImage
        let cap: CGFloat

        func makeUIView(context: Context) -> UIImageView {
            let view = UIImageView()
            view.contentMode = .scaleToFill
            view.setContentHuggingPriority(.init(1), for: .horizontal)
            view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            return view
        }

        func updateUIView(_ view: UIImageView, context: Context) {
            guard context.coordinator.shown !== picture else { return }
            context.coordinator.shown = picture
            view.image = picture.resizableImage(
                withCapInsets: UIEdgeInsets(top: 0, left: cap, bottom: 0, right: cap), resizingMode: .stretch
            )
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIImageView, context: Context) -> CGSize? {
            proposal.replacingUnspecifiedDimensions()
        }

        func makeCoordinator() -> Coordinator { Coordinator() }

        final class Coordinator {
            var shown: UIImage?
        }
    }

    private static func picture(light: ArtworkLight, isFocused: Bool) -> UIImage? {
        let tone = light.one
        let key = Key(color: [tone.red, tone.green, tone.blue].map { Int($0 * 32) }, isFocused: isFocused)
        if let known = cache[key] { return known }
        let renderer = ImageRenderer(content: TopBarDropletArt(light: light, isFocused: isFocused)
            .frame(width: width, height: TopBarMetrics.itemHeight)
            .padding(margin))
        renderer.scale = 2
        let picture = renderer.uiImage
        if cache.count > 40 { cache.removeAll() }
        cache[key] = picture
        return picture
    }
}

/// The corner's soft shadows as finished pictures. The bar is on screen all the time, and drawn live they
/// took six passes of the graphics chip on every frame of every page.
@MainActor
enum TopBarShadows {
    static let margin: CGFloat = 20
    private static var shown: (text: String, picture: UIImage?)?

    static func clock(_ text: String) -> UIImage? {
        if let shown, shown.text == text { return shown.picture }
        let picture = render(Text(verbatim: text)
            .font(AppType.clock)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.78))
            .shadow(color: .black.opacity(0.4), radius: 6))
        shown = (text, picture)
        return picture
    }

    /// Only what falls outside the round picture it lies behind.
    static let avatar = render(Circle()
        .frame(width: TopBarMetrics.avatarDiameter, height: TopBarMetrics.avatarDiameter)
        .shadow(color: .black.opacity(0.4), radius: 6)
        .overlay { Circle().blendMode(.destinationOut) }
        .compositingGroup())

    /// Behind the picture while it is selected, in the app's orange. Grows with it.
    static let avatarGlow = render(Circle()
        .fill(Color(red: 1, green: 0.541, blue: 0.239).opacity(0.6))
        .frame(width: TopBarMetrics.avatarDiameter + 8, height: TopBarMetrics.avatarDiameter + 8)
        .blur(radius: 13), margin: 40)

    private static func render(_ view: some View, margin: CGFloat = margin) -> UIImage? {
        let renderer = ImageRenderer(content: view.padding(margin).fixedSize())
        renderer.scale = 2
        return renderer.uiImage
    }
}
#endif
