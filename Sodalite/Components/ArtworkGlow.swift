#if !os(macOS)
import CoreImage
import SwiftUI

/// Draws a selected title's glow, and Home's page art, into small finished pictures off the main
/// thread. The screen then only ever composites a still image: a live blur of this size would be
/// redone by the GPU on every frame of every scroll.
nonisolated enum ArtworkGlow {

    /// How far past the card the picture reaches. The widest shadow has faded out by here, so its
    /// edge never shows as a line.
    static let reach: CGFloat = 560
    /// Points per pixel. Nothing in the glow is sharper than a 17 pt blur, so an eighth is plenty.
    private static let reduction: CGFloat = 8

    /// Blur and strength of each layer, widest first, and which of the two colours it carries.
    private static let halos: [(blur: CGFloat, opacity: CGFloat, usesFirst: Bool)] = [
        (600, 0.13, false), (340, 0.20, false), (180, 0.26, true), (84, 0.34, true), (34, 0.44, true),
    ]

    /// How large a selected card stands: `FocusResponse.card.lifted(width:)`, off the main thread.
    static func selectedScale(width: CGFloat) -> CGFloat { min(1.10, 1 + 2 * 11 / max(width, 1)) }

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    /// Composited in plain sRGB, like the browser the look was approved in, and in half floats: these
    /// gradients are long and dark, and 8 bits band visibly on a large TV.
    static let context = CIContext(options: [
        .workingColorSpace: space, .workingFormat: CIFormat.RGBAh.rawValue, .cacheIntermediates: false,
    ])

    /// Without `art`, a card that has none: the light alone, and nothing where the card stands, because
    /// glass or a thin fill would let it through. `isRound` is a portrait, `card` its circle's square.
    static func glow(of art: CGImage?, card: CGSize, light: ArtworkLight, isRound: Bool = false) -> CGImage? {
        let scale = 1 / reduction
        let canvas = CGRect(x: 0, y: 0, width: (card.width + 2 * reach) * scale, height: (card.height + 2 * reach) * scale)
            .integral
        let body = CGRect(
            x: canvas.midX - card.width * scale / 2, y: canvas.midY - card.height * scale / 2,
            width: card.width * scale, height: card.height * scale
        )
        var result = CIImage(color: .clear).cropped(to: canvas)
        func box(_ rect: CGRect, _ color: CIColor) -> CIImage {
            guard isRound else { return CIImage(color: color).cropped(to: rect) }
            return CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
                kCIInputExtentKey: CIVector(cgRect: rect), kCIInputRadiusKey: rect.height / 2, kCIInputColorKey: color,
            ])?.outputImage ?? CIImage(color: color).cropped(to: rect)
        }

        // The halos come off a box a little inside the card, so the card always covers their core.
        let source = body.insetBy(dx: body.width * 0.06, dy: body.height * 0.06)
        for halo in halos {
            let tone = halo.usesFirst ? light.one : light.two
            guard let color = CIColor(red: tone.red, green: tone.green, blue: tone.blue, alpha: halo.opacity, colorSpace: space)
            else { continue }
            result = box(source, color)
                .applyingGaussianBlur(sigma: halo.blur / 2 * scale)
                .composited(over: result)
        }

        // The blurred copy of the artwork is what gives each side of the card its own colour.
        let copy = body.insetBy(dx: -body.width * 0.07, dy: -body.height * 0.07)
        if let art, let small = filled(art, size: copy.size) {
            var picture = CIImage(cgImage: small)
                .transformed(by: CGAffineTransform(translationX: copy.minX, y: copy.minY))
            if isRound {
                picture = picture.applyingFilter(
                    "CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: box(copy, .black)])
            }
            result = picture
                .applyingGaussianBlur(sigma: 38 * scale)
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.7])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1.15, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 1.15, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 1.15, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.62),
                ])
                .composited(over: result)
        } else {
            let grown = selectedScale(width: card.width) - 1
            let covered = body.insetBy(dx: -body.width * grown / 2, dy: -body.height * grown / 2)
            result = result.applyingFilter(
                "CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: box(covered, .black)])
        }
        return context.createCGImage(result.cropped(to: canvas), from: canvas, format: .RGBAh, colorSpace: space)
    }

    /// Aspect-filled and cropped to `size` pixels, the way the card shows it.
    static func filled(_ image: CGImage, size: CGSize, focusY: CGFloat = 0.5) -> CGImage? {
        let width = max(1, Int(size.width.rounded())), height = max(1, Int(size.height.rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let ratio = max(CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
        let drawn = CGSize(width: CGFloat(image.width) * ratio, height: CGFloat(image.height) * ratio)
        context.interpolationQuality = .high
        // `focusY` counts from the top, CoreGraphics from the bottom.
        context.draw(image, in: CGRect(
            x: (CGFloat(width) - drawn.width) / 2, y: (CGFloat(height) - drawn.height) * (1 - focusY),
            width: drawn.width, height: drawn.height
        ))
        return context.makeImage()
    }
}

#if os(tvOS)
/// What has been read off one piece of artwork.
nonisolated struct ArtworkReading: @unchecked Sendable {
    let light: ArtworkLight
    /// nil where only the colours were asked for.
    let glow: CGImage?
}

/// Every reading of this run, by artwork and card size, so a title seen before lights up at once.
nonisolated enum ArtworkReadings {
    private struct Key: Hashable {
        /// nil for the neutral light, which cards of one size share.
        let url: URL?
        let width: Int
        let height: Int
        let isRound: Bool
    }

    /// About a hundred glows.
    private static let cache = LRUCostCache<Key, ArtworkReading>(costLimit: 24_000_000)

    private static func key(_ url: URL?, _ card: CGSize?, _ isRound: Bool) -> Key {
        Key(url: url, width: Int(card?.width ?? 0), height: Int(card?.height ?? 0), isRound: isRound)
    }

    /// What a card gives off, if it has been worked out before: a card without artwork has the neutral light.
    static func known(_ urls: [URL], card: CGSize?, isRound: Bool = false) -> ArtworkReading? {
        if urls.isEmpty { return cache.value(for: key(nil, card, isRound)) }
        return urls.lazy.compactMap { cache.value(for: key($0, card, isRound)) }.first
    }

    /// The light of a card, off the main thread: its artwork's, or the neutral one where it has none or
    /// none has come. nil only when the card was left in the meantime.
    @concurrent
    static func light(of urls: [URL], card: CGSize?, isRound: Bool = false) async -> ArtworkReading? {
        if !urls.isEmpty, let reading = await reading(of: urls, card: card, isRound: isRound) { return reading }
        guard !Task.isCancelled else { return nil }
        if let known = known([], card: card, isRound: isRound) { return known }
        return keep(ArtworkReading(
            light: .neutral, glow: card.flatMap { ArtworkGlow.glow(of: nil, card: $0, light: .neutral, isRound: isRound) }
        ), for: key(nil, card, isRound))
    }

    private static func keep(_ reading: ArtworkReading, for key: Key) -> ArtworkReading {
        cache.store(reading, for: key, cost: reading.glow.map { $0.bytesPerRow * $0.height } ?? 256)
        return reading
    }

    /// The first of `urls` whose picture is on screen, read off the main thread. Waits a little for
    /// a picture still loading, and gives up when the task is cancelled, which is what happens to
    /// every card a fast scroll passes over.
    @concurrent
    static func reading(of urls: [URL], card: CGSize?, isRound: Bool = false) async -> ArtworkReading? {
        for attempt in 0..<12 {
            guard !Task.isCancelled else { return nil }
            for url in urls {
                if let known = known([url], card: card, isRound: isRound) { return known }
                guard let art = ImageCache.shared.image(for: url)?.cgImage else { continue }
                let light = ArtworkLight.read(art)
                guard !Task.isCancelled else { return nil }
                let glow = card.flatMap { ArtworkGlow.glow(of: art, card: $0, light: light, isRound: isRound) }
                return keep(ArtworkReading(light: light, glow: glow), for: key(url, card, isRound))
            }
            try? await Task.sleep(for: .milliseconds(attempt < 4 ? 120 : 400))
        }
        return nil
    }
}
#endif
#endif
