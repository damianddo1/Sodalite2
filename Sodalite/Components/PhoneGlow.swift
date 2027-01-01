#if os(iOS)
import CoreImage
import SwiftUI

/// The light around one card on the iPhone, drawn once into a small finished picture off the main
/// thread. Only that picture ever moves or fades, so nothing is blurred while the page scrolls.
nonisolated enum PhoneGlow {
    /// How far past the card the picture goes.
    static let reach: CGFloat = 170
    /// Points per pixel.
    private static let reduction: CGFloat = 4

    struct Reading: @unchecked Sendable {
        let light: ArtworkLight
        let glow: CGImage?
    }

    private struct Key: Hashable { let url: URL, width: Int, height: Int }
    private static let kept = LRUCostCache<Key, Reading>(costLimit: 12_000_000)

    /// The light of the first of these pictures that has arrived. Nil when none did, or nobody waits.
    @concurrent
    static func reading(of urls: [URL], card: CGSize?) async -> Reading? {
        for attempt in 0..<10 {
            for url in urls {
                let key = Key(url: url, width: Int(card?.width ?? 0), height: Int(card?.height ?? 0))
                if let known = kept.value(for: key) { return known }
                guard let art = ImageCache.shared.image(for: url)?.cgImage else { continue }
                let light = ArtworkLight.read(art)
                guard !Task.isCancelled else { return nil }
                let glow = card.flatMap { draw(art, card: $0, light: light) }
                let reading = Reading(light: light, glow: glow)
                kept.store(reading, for: key, cost: glow.map { $0.bytesPerRow * $0.height } ?? 256)
                return reading
            }
            try? await Task.sleep(for: .milliseconds(attempt < 4 ? 100 : 400))
            guard !Task.isCancelled else { return nil }
        }
        return nil
    }

    private static func draw(_ art: CGImage, card: CGSize, light: ArtworkLight) -> CGImage? {
        let scale = 1 / reduction
        let canvas = CGRect(
            x: 0, y: 0, width: (card.width + 2 * reach) * scale, height: (card.height + 2 * reach) * scale).integral
        let source = CGRect(
            x: canvas.midX - card.width * scale / 2, y: canvas.midY - card.height * scale / 2,
            width: card.width * scale, height: card.height * scale
        ).insetBy(dx: -7 * scale, dy: -7 * scale)

        func box(_ rect: CGRect, corner: CGFloat, _ color: CIColor) -> CIImage {
            CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
                kCIInputExtentKey: CIVector(cgRect: rect), kCIInputRadiusKey: corner * scale, kCIInputColorKey: color,
            ])?.outputImage ?? CIImage(color: color).cropped(to: rect)
        }
        /// `spread` and `sigma` as a style sheet's shadow has them, softened once more with the picture.
        func halo(_ tone: ArtworkLight.Tone, _ strength: CGFloat, spread: CGFloat, sigma: CGFloat) -> CIImage? {
            CIColor(red: tone.red, green: tone.green, blue: tone.blue, alpha: strength, colorSpace: ArtworkGlow.space)
                .map {
                    box(source.insetBy(dx: -spread * scale, dy: -spread * scale), corner: 20 + spread, $0)
                        .applyingGaussianBlur(sigma: sigma * scale)
                }
        }

        var result = CIImage(color: .clear).cropped(to: canvas)
        if let wide = halo(light.two, 0.24, spread: 30, sigma: 59) { result = wide.composited(over: result) }
        if let near = halo(light.one, 0.45, spread: 6, sigma: 30) { result = near.composited(over: result) }
        if let small = ArtworkGlow.filled(art, size: source.size) {
            result = CIImage(cgImage: small)
                .transformed(by: CGAffineTransform(
                    scaleX: source.width / CGFloat(small.width), y: source.height / CGFloat(small.height)))
                .transformed(by: CGAffineTransform(translationX: source.minX, y: source.minY))
                .applyingFilter("CISourceInCompositing", parameters: [
                    kCIInputBackgroundImageKey: box(source, corner: 20, .black),
                ])
                .applyingGaussianBlur(sigma: 22 * scale)
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.6])
                .composited(over: result)
        }
        return ArtworkGlow.context.createCGImage(
            result.cropped(to: canvas), from: canvas, format: .RGBA8, colorSpace: ArtworkGlow.space)
    }
}
#endif
