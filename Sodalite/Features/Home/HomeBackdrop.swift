#if os(tvOS)
import CoreImage
import SwiftUI

/// Home's page behind everything (DESIGN.md, "Background"): the selected title's backdrop fading
/// into near black, under soft pools of its colours. While a row is selected the art steps back and
/// the light carries the page.
struct HomeBackdrop: View {
    let stage: ArtworkStage
    /// What the banner shows, for as long as no card is selected.
    let heroURL: URL?
    let isDeep: Bool
    /// The backdrop of a selected title, already safe for a viewer who hides spoilers.
    let backdropURL: (JellyfinItem) -> URL?
    /// Tells the shell which light its bar is standing in.
    let onLight: (ArtworkLight) -> Void

    nonisolated static let base = CGColor(srgbRed: 8 / 255, green: 8 / 255, blue: 11 / 255, alpha: 1)

    private struct Request: Equatable {
        let art: URL?
        /// nil for the banner, whose light is read off the backdrop itself.
        let light: ArtworkLight?
    }

    private struct Layer: Identifiable {
        let id = UUID()
        let request: Request
        let picture: HomeBackdropPicture
    }

    @Environment(\.dependencies) private var dependencies
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Oldest first. Every layer is opaque, so the newest simply fades in over the rest.
    @State private var layers: [Layer] = []

    private var request: Request {
        if let selection = stage.selection {
            return Request(
                art: selection.source.backdropURL ?? selection.source.item.flatMap(backdropURL),
                light: selection.light
            )
        }
        return Request(art: heroURL, light: nil)
    }

    var body: some View {
        ZStack {
            Color(cgColor: Self.base)
            ForEach(layers) { layer in
                HomeBackdropLayer(picture: layer.picture, isDeep: isDeep)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: request) { await show(request) }
    }

    private func show(_ request: Request) async {
        guard request != layers.last?.request else { return }
        // The stage already waited for focus to rest; this lets the glow's own drawing go first.
        if !layers.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !Task.isCancelled else { return }
        if let url = request.art {
            await HomeBackdropPicture.load(url, auth: ImageAuth.snapshot(dependencies.sessionRegistry))
        }
        guard !Task.isCancelled else { return }
        let picture = await HomeBackdropPicture.make(art: request.art, light: request.light)
        guard !Task.isCancelled else { return }
        onLight(picture.light)
        let layer = Layer(request: request, picture: picture)
        withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 0.6)) {
            layers.append(layer)
        } completion: {
            guard let index = layers.firstIndex(where: { $0.id == layer.id }) else { return }
            layers.removeFirst(index)
        }
    }
}

struct HomeBackdropLayer: View {
    let picture: HomeBackdropPicture
    let isDeep: Bool

    var body: some View {
        ZStack {
            Color(cgColor: HomeBackdrop.base)
            if let art = picture.art {
                Image(decorative: art, scale: 1)
                    .resizable()
                    .opacity(isDeep ? 0.16 : 1)
                    .animation(.easeInOut(duration: 0.5), value: isDeep)
            }
            if let pools = picture.pools {
                Image(decorative: pools, scale: 1)
                    .resizable()
                    .interpolation(.high)
            }
        }
    }
}

/// One title's page, finished off the main thread: the art with its fades already in it, and the
/// colour pools. Two pictures to blend instead of seven full-screen gradients.
nonisolated struct HomeBackdropPicture: @unchecked Sendable {
    let art: CGImage?
    let pools: CGImage?
    let light: ArtworkLight

    private static let size = CGSize(width: 1920, height: 1080)
    private static let poolSize = CGRect(x: 0, y: 0, width: 240, height: 135)
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let context = CIContext(options: [
        .workingColorSpace: space, .workingFormat: CIFormat.RGBAh.rawValue, .cacheIntermediates: false,
    ])

    /// Until the picture is there. The banner may be fetching the same one, and a prefetch skips
    /// what another is already loading, so an answer without a picture means "wait", not "none".
    @MainActor
    static func load(_ url: URL, auth: ImageAuth) async {
        for _ in 0..<20 where ImageCache.shared.image(for: url) == nil {
            await ImageCache.prefetch([url], auth: auth)
            guard ImageCache.shared.image(for: url) == nil else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
        }
    }

    @concurrent
    static func make(art url: URL?, light known: ArtworkLight?) async -> HomeBackdropPicture {
        let source = url.flatMap { ImageCache.shared.image(for: $0)?.cgImage }
        let light = known ?? source.map(ArtworkLight.read) ?? .neutral
        return HomeBackdropPicture(art: source.flatMap(shaded), pools: pools(light), light: light)
    }

    /// The same page at a sixth of the size, for one that is covered by another: enough to come back
    /// to, at a thirty-sixth of the memory.
    @concurrent
    func thumbnail() async -> HomeBackdropPicture {
        let small = CGSize(width: Self.size.width / 6, height: Self.size.height / 6)
        guard let art, art.width > Int(small.width), let context = CGContext(
            data: nil, width: Int(small.width), height: Int(small.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: Self.space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return self }
        context.interpolationQuality = .medium
        context.draw(art, in: CGRect(origin: .zero, size: small))
        return HomeBackdropPicture(art: context.makeImage(), pools: pools, light: light)
    }

    /// The art fading out toward the bottom and the left, with a little shade under the bar.
    private static func shaded(_ source: CGImage) -> CGImage? {
        guard let filled = ArtworkGlow.filled(source, size: size, focusY: 0.22),
              let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }
        context.draw(filled, in: CGRect(origin: .zero, size: size))

        func fade(_ stops: [(at: CGFloat, alpha: CGFloat)], from: CGPoint, to: CGPoint) {
            let colors = stops.compactMap { HomeBackdrop.base.copy(alpha: $0.alpha) }
            guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops.map(\.at))
            else { return }
            context.drawLinearGradient(gradient, start: from, end: to, options: [])
        }
        // CoreGraphics counts from the bottom.
        fade([(0, 1), (0.58, 0), (1, 0)], from: .zero, to: CGPoint(x: 0, y: size.height))
        fade([(0, 0.85), (0.34, 0.55), (0.66, 0.12), (1, 0.20)], from: .zero, to: CGPoint(x: size.width, y: 0))
        fade([(0, 0.5), (0.22, 0), (1, 0)], from: CGPoint(x: 0, y: size.height), to: .zero)
        return context.makeImage()
    }

    /// Centre and reach of each pool as shares of the screen, from the top left.
    private static let layout: [(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, usesFirst: Bool)] = [
        (0.85, 0.10, 0.62 * 0.70, 0.74 * 0.70, true),
        (0.03, 0.93, 0.68 * 0.72, 0.74 * 0.72, false),
        (0.62, 1.18, 0.74 * 0.70, 0.62 * 0.70, true),
    ]

    private static func pools(_ light: ArtworkLight) -> CGImage? {
        var result = CIImage(color: .clear).cropped(to: poolSize)
        for pool in layout {
            let tone = pool.usesFirst ? light.one : light.two
            guard let lit = CIColor(red: tone.red, green: tone.green, blue: tone.blue, alpha: 0.5, colorSpace: space),
                  let unlit = CIColor(red: tone.red, green: tone.green, blue: tone.blue, alpha: 0, colorSpace: space),
                  let circle = CIFilter(name: "CIRadialGradient", parameters: [
                    "inputCenter": CIVector(x: 0, y: 0), "inputRadius0": 0, "inputRadius1": 100,
                    "inputColor0": lit, "inputColor1": unlit,
                  ])?.outputImage
            else { continue }
            let placed = CGAffineTransform(
                translationX: pool.x * poolSize.width, y: (1 - pool.y) * poolSize.height
            ).scaledBy(x: pool.width * poolSize.width / 100, y: pool.height * poolSize.height / 100)
            result = circle.transformed(by: placed).composited(over: result).cropped(to: poolSize)
        }
        return context.createCGImage(result, from: poolSize, format: .RGBAh, colorSpace: space)
    }
}
#endif
