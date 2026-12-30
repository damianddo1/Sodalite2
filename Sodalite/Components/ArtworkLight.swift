import CoreGraphics
import SwiftUI

/// The two colours a title gives off when it is selected (DESIGN.md, "Color from artwork"): the
/// strongest hue of its poster and a second one clearly apart from it. This is LIGHT, bright enough
/// to glow on a near-black page. `ArtworkTint` reads the opposite, a dark page colour off a
/// backdrop's bottom edge, and the two are kept apart on purpose.
nonisolated struct ArtworkLight: Equatable, Sendable {

    nonisolated struct Tone: Equatable, Sendable {
        var red: CGFloat
        var green: CGFloat
        var blue: CGFloat

        var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

        /// This tone with `amount` of itself left and the rest white.
        func overWhite(_ amount: CGFloat) -> Color {
            func mix(_ value: CGFloat) -> CGFloat { value * amount + (1 - amount) }
            return Color(.sRGB, red: mix(red), green: mix(green), blue: mix(blue))
        }
    }

    var one: Tone
    var two: Tone

    /// Warm white and cool grey, for artwork with almost no colour and for artwork not read yet.
    static let neutral = ArtworkLight(
        one: Tone(red: 0xEE / 255, green: 0xE9 / 255, blue: 0xE0 / 255),
        two: Tone(red: 0xAA / 255, green: 0xB6 / 255, blue: 0xCC / 255)
    )

    static let gridWidth = 24
    static let gridHeight = 36
    private static let binCount = 18
    /// Less summed weight than this over the whole grid, and there is no colour to speak of.
    private static let neutralGate: CGFloat = 16

    /// Off the main thread.
    @concurrent
    static func reading(_ image: PlatformImage) async -> ArtworkLight {
        image.cgImage.map(read) ?? .neutral
    }

    static func read(_ image: CGImage) -> ArtworkLight {
        var pixels = [UInt8](repeating: 0, count: gridWidth * gridHeight * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels, width: gridWidth, height: gridHeight, bitsPerComponent: 8,
                bytesPerRow: gridWidth * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return .neutral }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: gridWidth, height: gridHeight))
        return read(rgbx: pixels)
    }

    /// Hue groups of 20 degrees, each pixel weighted by its saturation and by how close it is to mid
    /// brightness, so neither black bars nor blown-out skies vote.
    static func read(rgbx pixels: [UInt8]) -> ArtworkLight {
        struct Bin {
            var weight: CGFloat = 0
            var x: CGFloat = 0, y: CGFloat = 0
            var saturation: CGFloat = 0, lightness: CGFloat = 0
        }
        var bins = [Bin](repeating: Bin(), count: binCount)
        for index in stride(from: 0, to: pixels.count - 3, by: 4) {
            let pixel = hsl(
                red: CGFloat(pixels[index]) / 255,
                green: CGFloat(pixels[index + 1]) / 255,
                blue: CGFloat(pixels[index + 2]) / 255
            )
            let weight = pixel.saturation * (1 - abs(2 * pixel.lightness - 1)) * (pixel.lightness > 0.12 ? 1 : 0.2)
            guard weight > 0 else { continue }
            let bin = min(binCount - 1, Int(pixel.hue * CGFloat(binCount)))
            let angle = pixel.hue * 2 * .pi
            bins[bin].weight += weight
            bins[bin].x += weight * cos(angle)
            bins[bin].y += weight * sin(angle)
            bins[bin].saturation += weight * pixel.saturation
            bins[bin].lightness += weight * pixel.lightness
        }
        guard bins.reduce(0, { $0 + $1.weight }) >= neutralGate else { return .neutral }

        let ranked = bins.indices.sorted { bins[$0].weight > bins[$1].weight }
        let first = ranked[0]
        let second = ranked.dropFirst().first { candidate in
            let apart = abs(candidate - first)
            return bins[candidate].weight > 0.12 * bins[first].weight && min(apart, binCount - apart) >= 2
        } ?? first

        func tone(_ bin: Bin) -> Tone {
            var hue = atan2(bin.y, bin.x) / (2 * .pi)
            if hue < 0 { hue += 1 }
            return Self.tone(
                hue: hue,
                saturation: bin.saturation / bin.weight,
                lightness: bin.lightness / bin.weight + 0.18
            )
        }
        return ArtworkLight(one: tone(bins[first]), two: tone(bins[second]))
    }

    /// Held inside what reads as light on a dark page: never grey, never dim, never white.
    static func tone(hue: CGFloat, saturation: CGFloat, lightness: CGFloat) -> Tone {
        let s = min(max(saturation, 0.45), 0.95)
        let l = min(max(lightness, 0.58), 0.72)
        let chroma = s * min(l, 1 - l)
        func channel(_ n: CGFloat) -> CGFloat {
            let k = (n + hue * 12).truncatingRemainder(dividingBy: 12)
            return l - chroma * max(-1, min(k - 3, 9 - k, 1))
        }
        return Tone(red: channel(0), green: channel(8), blue: channel(4))
    }

    static func hsl(red: CGFloat, green: CGFloat, blue: CGFloat)
        -> (hue: CGFloat, saturation: CGFloat, lightness: CGFloat) {
        let high = max(red, green, blue), low = min(red, green, blue)
        let lightness = (high + low) / 2
        let delta = high - low
        guard delta > 0 else { return (0, 0, lightness) }
        let hue = ArtworkTint.hsb(red: red, green: green, blue: blue).hue
        return (hue, delta / (1 - abs(2 * lightness - 1)), lightness)
    }
}

extension EnvironmentValues {
    /// The light of the artwork this view is part of, for its ring and its progress bar.
    @Entry var artworkLight = ArtworkLight.neutral
}
