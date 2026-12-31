#if os(tvOS)
import SwiftUI

/// The colours of a profile without a picture: always the same ones for the same profile, so that its
/// initials, its glow and the light on the title belong together.
nonisolated struct ProfileTone: Equatable {
    let light: ArtworkLight

    private static let all: [(UInt32, UInt32)] = [
        (0xFF9A3D, 0xC2410C), (0x5FB0FF, 0x2146B8), (0x7BE0A4, 0x0F7A56), (0xE58BFF, 0x7A26B8),
        (0xFF7D8E, 0xA3183F), (0xFFD25F, 0xA86A0B), (0x66DDE0, 0x12687F), (0xC9CCD6, 0x5B6070),
    ]

    /// Not `hashValue`, which is another one at every launch.
    init(userID: String) {
        let sum = userID.utf8.reduce(UInt32(5381)) { ($0 &* 33) ^ UInt32($1) }
        let (one, two) = Self.all[Int(sum % UInt32(Self.all.count))]
        light = ArtworkLight(one: Self.tone(one), two: Self.tone(two))
    }

    private static func tone(_ hex: UInt32) -> ArtworkLight.Tone {
        .init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255)
    }

    var fill: LinearGradient {
        LinearGradient(colors: [light.one.color, light.two.color], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A remembered profile's picture, or its initials on its own colours.
struct ProfilePicture: View {
    let userID: String
    let name: String
    let url: URL?
    let diameter: CGFloat

    var body: some View {
        ProfileAvatar(
            name: name, url: url, diameter: diameter,
            font: .system(size: diameter * 0.34, weight: .semibold, design: .rounded),
            fill: AnyShapeStyle(ProfileTone(userID: userID).fill), textStyle: AnyShapeStyle(.white)
        )
    }
}
#endif
