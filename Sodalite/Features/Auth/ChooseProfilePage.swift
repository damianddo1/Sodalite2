#if os(tvOS)
import SwiftUI

/// Choose Profile on Apple TV: the title in the light of whoever is selected, the profiles in one row,
/// and the server and Add Profile small at the bottom. What the choices do is `LaunchProfilePickerView`'s.
struct ChooseProfilePage<Card: View>: View {
    enum Stop: Hashable { case profile(String), server, add }

    let users: [RememberedUser]
    let serverName: String
    let picture: (RememberedUser) -> URL?
    @FocusState.Binding var focus: Stop?
    let namespace: Namespace.ID
    let openServers: (CGRect) -> Void
    let addProfile: () -> Void
    /// Who was chosen. Everybody else leaves at once, and `leave` runs when they have: the app is built
    /// behind a still picture instead of in the middle of a move.
    let chosenID: String?
    let leave: () -> Void
    /// A profile's button with whatever holding it offers.
    @ViewBuilder let card: (RememberedUser) -> Card

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Whose light the page is in. Stays while the focus is at the bottom.
    @State private var litID: String?
    @State private var centers: [String: CGFloat] = [:]
    @State private var readings: [String: ArtworkReading] = [:]
    @State private var serverPlace = CGRect.zero

    var body: some View {
        ZStack(alignment: .top) {
            ProfileGround()
            glow.opacity(chosenID == nil ? 1 : 0)
            VStack(spacing: 0) {
                NexusMark(width: 118)
                    .padding(.top, 84)
                    .accessibilityHidden(true)
                LitTitle(text: String(localized: "profile.launch.subtitle"), tone: litTone, center: litCenter)
                    .padding(.top, 26)
                Spacer(minLength: 0)
            }
            .opacity(chosenID == nil ? 1 : 0)
            row.padding(.top, ChooseProfileMetrics.rowTop - 60)
            bottom
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 84)
                .opacity(chosenID == nil ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .animation(.easeOut(duration: ProfileArrival.leaving), value: chosenID)
        .task(id: chosenID) {
            guard chosenID != nil else { return }
            try? await Task.sleep(for: .seconds(ProfileArrival.leaving + 0.03))
            leave()
        }
        .onChange(of: focus) { _, now in
            if case .profile(let id) = now, litID != id { litID = id }
        }
        .task(id: users.map(\.id)) { await readLight() }
    }

    // MARK: - Profiles

    private var row: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: ChooseProfileMetrics.gap) {
                ForEach(users) { user in
                    card(user)
                        .opacity(chosenID == nil || chosenID == user.id ? 1 : 0)
                        .focused($focus, equals: .profile(user.id))
                        .prefersDefaultFocus(user.id == litID, in: namespace)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { centers[user.id] = $0 }
                }
            }
            .padding(.horizontal, 100)
            .padding(.vertical, 60)
            // In the middle while they fit; more of them scroll.
            .containerRelativeFrame(.horizontal, alignment: .center) { width, _ in
                max(width, ChooseProfileMetrics.rowWidth(users.count))
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .focusSection()
        .loopsFocus(users.map { .profile($0.id) }, $focus, axis: .horizontal)
    }

    // MARK: - Light

    private func light(of user: RememberedUser) -> ArtworkLight {
        readings[user.id]?.light ?? ProfileTone(userID: user.id).light
    }

    private var litTone: Color {
        users.first { $0.id == litID }.map { light(of: $0).one.color } ?? .white
    }

    private var litCenter: CGFloat { litID.flatMap { centers[$0] } ?? 960 }

    /// The posters' glow, one finished picture for each profile, behind everything and cut off by nothing.
    private var glow: some View {
        ZStack {
            ForEach(users) { user in
                if let image = readings[user.id]?.glow, let x = centers[user.id] {
                    let side = ChooseProfileMetrics.diameter + 2 * ArtworkGlow.reach
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: side, height: side)
                        .position(x: x, y: ChooseProfileMetrics.rowTop + ChooseProfileMetrics.diameter / 2)
                        .opacity(focus == .profile(user.id) ? 1 : 0)
                        .animation(.easeOut(duration: ArtworkLightTiming.glow), value: focus)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func readLight() async {
        let size = CGSize(width: ChooseProfileMetrics.diameter, height: ChooseProfileMetrics.diameter)
        // Its own colours first: a glow never waits for a picture.
        for user in users where readings[user.id] == nil {
            readings[user.id] = await ProfileGlow.reading(ProfileTone(userID: user.id).light, size: size)
        }
        for user in users {
            guard let url = picture(user), let reading = await ArtworkReadings.light(of: [url], card: size, isRound: true),
                  reading.light != .neutral else { continue }
            readings[user.id] = reading
        }
    }

    // MARK: - Bottom

    private var bottom: some View {
        HStack(spacing: 14) {
            Button { openServers(serverPlace) } label: {
                HStack(spacing: 0) {
                    Image(systemName: "server.rack").font(.system(size: 24, weight: .medium)).frame(width: 62, height: 62)
                    Text(serverName)
                        .font(AppType.font(size: 25, weight: AppType.Weight.control))
                        .lineLimit(1)
                        .frame(maxWidth: 520)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.leading, -6)
                        .padding(.trailing, 28)
                }
                .foregroundStyle(focus == .server ? Color(red: 0.043, green: 0.043, blue: 0.059) : .white.opacity(0.77))
                .background { Capsule().fill(.white.opacity(focus == .server ? 0.95 : 0.07)) }
                .animation(.easeOut(duration: 0.22), value: focus)
            }
            .focused($focus, equals: .server)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { serverPlace = $0 }
            .accessibilityLabel(Text("multiServer.switchSheet.title"))
            .accessibilityValue(Text(verbatim: serverName))
            Button(action: addProfile) {
                WideningIcon(title: Text("profile.addAnother"), height: 62, isFocused: focus == .add, rest: (0.07, 0.77)) {
                    Image(systemName: "plus")
                }
            }
            .focused($focus, equals: .add)
        }
        .buttonStyle(PlainPressStyle())
        .frame(maxWidth: .infinity)
        .focusSection()
        .loopsFocus([.server, .add], $focus, axis: .horizontal)
    }
}

nonisolated enum ChooseProfileMetrics {
    static let diameter: CGFloat = 225
    static let gap: CGFloat = 96
    static let rowTop: CGFloat = 410

    /// What `count` profiles need, with the page's margins.
    static func rowWidth(_ count: Int) -> CGFloat {
        CGFloat(count) * diameter + CGFloat(max(0, count - 1)) * gap + 200
    }
}

/// The end of Choose Profile: a still of it stands over the app until the new Home has drawn, then fades.
enum ProfileArrival {
    static let leaving = 0.2

    static func holdStill() {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let window, let still = window.snapshotView(afterScreenUpdates: false) else { return }
        still.isUserInteractionEnabled = false
        window.addSubview(still)
        Task {
            // Home's first frames are the long ones. A task gets its turn after them.
            try? await Task.sleep(for: .milliseconds(120))
            UIView.animate(withDuration: 0.35, delay: 0, options: .curveEaseInOut) {
                still.alpha = 0
            } completion: { _ in still.removeFromSuperview() }
        }
    }
}

/// One profile: its picture, lifted and ringed when selected, and its name.
struct ChooseProfileCard: View {
    let user: RememberedUser
    let url: URL?
    let isFocused: Bool
    let isCurrent: Bool
    var isChosen = false

    @Environment(\.holdsMenu) private var holdsMenu
    private var isLit: Bool { isFocused || isChosen || holdsMenu }

    var body: some View {
        VStack(spacing: 34) {
            ProfilePicture(userID: user.id, name: user.name, url: url, diameter: ChooseProfileMetrics.diameter)
                .overlay { Circle().strokeBorder(.white.opacity(0.85), lineWidth: 3).padding(-3).opacity(isLit ? 1 : 0) }
                .scaleEffect(isLit ? 1.10 : 1)
                .animation(FocusResponse.card.animation, value: isFocused)
            Text(user.name)
                .font(AppType.font(size: 32, weight: AppType.Weight.control))
                .foregroundStyle(.white.opacity(isFocused ? 1 : 0.66))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                // A long name may reach into the gap on both sides.
                .frame(width: ChooseProfileMetrics.diameter + 72)
                .padding(.horizontal, -36)
                .opacity(isChosen ? 0 : 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: user.name))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }
}

/// The app's mark with a faint light of its own around it.
private struct NexusMark: View {
    let width: CGFloat

    /// Where the mark stands in the logo's square picture, and the play shape cut out of it.
    private static let bounds = CGRect(x: 165, y: 118, width: 694, height: 775)
    private static let hole = CGRect(x: 443, y: 298, width: 170, height: 194)
    private static let picture: CGFloat = 1024, reach: CGFloat = 60
    private static var glows: [CGFloat: UIImage] = [:]

    private var scale: CGFloat { width / Self.bounds.width }

    var body: some View {
        logo
            .background { if let glow { Image(uiImage: glow) } }
            .offset(x: -Self.bounds.minX * scale, y: -Self.bounds.minY * scale)
            .frame(width: width, height: Self.bounds.height * scale, alignment: .topLeading)
    }

    private var logo: some View {
        Image("Logo").resizable().frame(width: Self.picture * scale, height: Self.picture * scale)
    }

    /// Finished once. It leaves the play shape out, which shows the page's ground and nothing else.
    private var glow: UIImage? {
        if let known = Self.glows[width] { return known }
        let hole = Self.hole.applying(CGAffineTransform(scaleX: scale, y: scale))
        let renderer = ImageRenderer(content: Color(red: 1, green: 0.416, blue: 0.075).opacity(0.4)
            .mask { logo }
            .frame(width: Self.picture * scale, height: Self.picture * scale)
            .padding(Self.reach)
            .blur(radius: 17)
            .overlay(alignment: .topLeading) {
                Path { path in
                    path.move(to: CGPoint(x: hole.minX, y: hole.minY))
                    path.addLine(to: CGPoint(x: hole.maxX, y: hole.midY))
                    path.addLine(to: CGPoint(x: hole.minX, y: hole.maxY))
                    path.closeSubpath()
                }
                .offset(x: Self.reach, y: Self.reach)
                .blendMode(.destinationOut)
            }
            .compositingGroup())
        renderer.scale = UIScreen.main.scale
        let image = renderer.uiImage
        Self.glows[width] = image
        return image
    }
}

/// The title: white, with a wide band of the selected profile's colour that travels along with the focus.
private struct LitTitle: View {
    let text: String
    let tone: Color
    /// The selected picture's place on the screen.
    let center: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let band: CGFloat = 4992, height: CGFloat = 76

    /// Along with the selected picture, but never so far that the letters lose the colour.
    private var offset: CGFloat { min(max((center - 960) * 0.62, -560), 560) }

    var body: some View {
        title
            .foregroundStyle(.clear)
            .overlay {
                LinearGradient(
                    stops: [.init(color: .white, location: 0.3), .init(color: tone, location: 0.5), .init(color: .white, location: 0.7)],
                    startPoint: UnitPoint(x: 0, y: 0.2), endPoint: UnitPoint(x: 1, y: 0.8)
                )
                .frame(width: Self.band, height: Self.height)
                .offset(x: offset)
                .animation(reduceMotion ? nil : .timingCurve(0.3, 0.8, 0.3, 1, duration: 0.7), value: center)
                .animation(.easeOut(duration: 0.5), value: tone)
                .mask { title }
            }
            .background {
                Ellipse()
                    .fill(EllipticalGradient(colors: [tone.opacity(0.16), tone.opacity(0)], center: .center))
                    .padding(.horizontal, -70)
                    .padding(.vertical, -60)
                    .animation(.easeOut(duration: 0.5), value: tone)
            }
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityAddTraits(.isHeader)
    }

    private var title: some View {
        let sora = AppType.soraFont(size: 56, weight: 620, for: text)
        return Text(verbatim: text)
            .font(sora.map { Font($0) } ?? AppType.font(size: 60, weight: 620))
            .tracking(sora == nil ? -1.8 : -2.24)
            .lineLimit(1)
            .frame(height: Self.height)
    }
}

/// The glow of a profile without a picture, from its own two colours.
nonisolated enum ProfileGlow {
    @concurrent
    static func reading(_ light: ArtworkLight, size: CGSize) async -> ArtworkReading {
        ArtworkReading(light: light, glow: ArtworkGlow.glow(of: nil, card: size, light: light, isRound: true))
    }
}

/// The app icon's grey, very dark. Eight bits of colour show such a long, dark gradient as rings on a
/// large TV, so it is worked out finely once and rounded with a little noise.
struct ProfileGround: View {
    @State private var picture: CGImage?
    private static var known: CGImage?

    var body: some View {
        ZStack {
            Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0D / 255)
            if let picture = picture ?? Self.known {
                Image(decorative: picture, scale: 1).resizable()
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task {
            guard Self.known == nil else { return }
            Self.known = await ProfileGroundPicture.make()
            picture = Self.known
        }
    }
}

nonisolated enum ProfileGroundPicture {
    private static let stops: [(at: Float, color: SIMD3<Float>)] = [
        (0, [0x22, 0x22, 0x27]), (0.40, [0x15, 0x15, 0x18]), (0.74, [0x0B, 0x0B, 0x0D]), (1, [0x06, 0x06, 0x07]),
    ]

    /// The colour, in 255ths, at a distance from the light's centre (1 is the edge).
    static func color(at distance: Float) -> SIMD3<Float> {
        guard let next = stops.firstIndex(where: { $0.at >= distance }) else { return stops[stops.count - 1].color }
        guard next > 0 else { return stops[0].color }
        let from = stops[next - 1], to = stops[next]
        return from.color + (to.color - from.color) * ((distance - from.at) / (to.at - from.at))
    }

    @concurrent
    static func make(width: Int = 1920, height: Int = 1080) async -> CGImage? {
        // Centred at 50% across and 20% down, reaching 115% of the width and 90% of the height.
        let table = (0...2048).map { color(at: Float($0) / 2048) }
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        var seed: UInt32 = 0x2F6E_2B1
        func noise() -> Float {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return Float(seed & 0xFFFF) / 65536
        }
        pixels.withUnsafeMutableBufferPointer { out in
            for y in 0..<height {
                let dy = (Float(y) / Float(height) - 0.20) / 0.90
                for x in 0..<width {
                    let dx = (Float(x) / Float(width) - 0.5) / 1.15
                    let tone = table[min(2048, Int((dx * dx + dy * dy).squareRoot() * 2048))]
                    // Two throws together, so the noise is the same everywhere along the gradient.
                    let grain = noise() + noise() - 0.5
                    let at = (y * width + x) * 4
                    for channel in 0..<3 { out[at + channel] = UInt8(max(0, min(255, tone[channel] + grain))) }
                }
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)
    }
}
#endif
