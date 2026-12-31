#if os(iOS)
import SwiftUI

/// One card on the iPhone. Pressing it makes it a little smaller; holding it opens Apple's own menu.
struct PhoneCard: View {
    let card: RowCard
    let metrics: PhoneMetrics
    let open: () -> Void
    /// Worked out when the menu opens, with what was marked a moment ago.
    let menu: (RowCard) -> GlassMenu?

    var body: some View {
        // Read here, so a mark draws this card again and no other.
        let card = shown
        Button(action: open) {
            PhoneCardFace(card: card, size: metrics.size(of: card))
        }
        .buttonStyle(PhonePressStyle())
        .modifier(PhoneCardMenu(isOffered: card.hasMenu || card.request != nil, corner: corner) { menu(shown) })
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityAction(.default, open)
    }

    private var corner: CGFloat {
        metrics.size(of: card).width == metrics.wide.width ? PhoneMetrics.wideCorner : PhoneMetrics.posterCorner
    }

    private var shown: RowCard {
        guard let item = card.item, let mark = PhoneMarks.shared.mark(of: item) else { return card }
        var card = card
        card.item = item.marked(mark)
        if let isPlayed = mark.isPlayed { card.isPlayed = isPlayed }
        if mark.isPlayed != nil || mark.hasNoPosition { card.progress = nil }
        return card
    }

    private var spoken: String {
        let card = shown
        if card.kind == .showAll { return String(localized: "home.showAll") }
        var parts = [card.title, card.subtitle]
        if case .ranked(let place) = card.kind { parts.insert(String(place), at: 0) }
        parts.append(card.progress?.remaining ?? "")
        parts.append(card.mark ?? "")
        parts.append(card.airs ?? "")
        if card.isPlayed { parts.append(String(localized: "accessibility.watched")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct PhonePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.2), value: configuration.isPressed)
    }
}

private struct PhoneCardMenu: ViewModifier {
    let isOffered: Bool
    let corner: CGFloat
    let menu: () -> GlassMenu?

    func body(content: Content) -> some View {
        if isOffered {
            content
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: corner))
                .contextMenu { PhoneMenu(menu: menu) }
                // The menu's symbols, which take the tint of what was held.
                .tint(.white)
        } else {
            content
        }
    }
}

/// The hold menu's groups in Apple's own menu, under the title's name.
struct PhoneMenu: View {
    let menu: () -> GlassMenu?

    var body: some View {
        if let menu = menu() {
            ForEach(menu.groups.indices, id: \.self) { group in
                if group == 0 {
                    Section { items(menu.groups[group]) } header: { Text(verbatim: menu.title) }
                } else {
                    Section { items(menu.groups[group]) }
                }
            }
        }
    }

    private func items(_ items: [GlassMenu.Item]) -> some View {
        ForEach(items.indices, id: \.self) { index in
            let item = items[index]
            Button(role: item.isDestructive ? .destructive : nil, action: item.run) {
                if case .symbol(let symbol) = item.icon {
                    Label { Text(verbatim: item.title) } icon: { Image(systemName: symbol) }
                } else {
                    Text(verbatim: item.title)
                }
            }
        }
    }
}

// MARK: - What it shows

private struct PhoneCardFace: View {
    let card: RowCard
    let size: CGSize

    var body: some View {
        switch card.kind {
        case .wide: wide
        case .tile, .library, .provider: tile
        case .person: person
        case .showAll: showAll
        case .ranked(let place):
            HStack(alignment: .top, spacing: 0) {
                RankNumber(rank: place, poster: size)
                    .frame(width: (size.width / 2).rounded(), alignment: .leading)
                captioned.zIndex(1)
            }
        case .poster: captioned
        }
    }

    private var wide: some View {
        picture(PhoneMetrics.wideCorner)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: card.title).phoneText(.wideTitle)
                    HStack(spacing: 8) {
                        Text(verbatim: card.subtitle).frame(maxWidth: .infinity, alignment: .leading)
                        if let left = card.progress?.remaining { Text(verbatim: left).fixedSize() }
                    }
                    .phoneText(.wideDetail)
                    .foregroundStyle(.white.opacity(0.88))
                    if let progress = card.progress { PhoneProgress(progress: progress, pictures: card.pictures).padding(.top, 7) }
                }
                .lineLimit(1)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 4.5, y: 1)
                .padding(.horizontal, 13)
                .padding(.bottom, 12)
            }
    }

    private var tile: some View {
        picture(PhoneMetrics.wideCorner, isDimmed: showsName || logo != nil)
            .overlay(alignment: logo == nil ? .bottomLeading : .center) {
                if let logo {
                    AsyncCachedImage(url: logo) { $0.resizable().scaledToFit() } placeholder: { name }
                        .frame(width: size.width * 0.56, height: size.height * 0.4)
                } else if showsName {
                    name.padding(.horizontal, 14).padding(.bottom, 12)
                }
            }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: card.title).phoneText(.tileTitle).lineLimit(2)
            if let server = card.server { Text(verbatim: server).phoneText(.wideDetail).opacity(0.8).lineLimit(1) }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 4.5, y: 1)
    }

    private var logo: URL? { if case .provider(let logo) = card.kind { logo } else { nil } }
    private var showsName: Bool { if case .library(let shows) = card.kind { shows || card.pictures.isEmpty } else { logo == nil } }

    private var captioned: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture(size.width > size.height ? PhoneMetrics.wideCorner : PhoneMetrics.posterCorner)
            // Two lines always, so every card in a row has the same height.
            Text(verbatim: card.title.isEmpty ? " " : card.title).phoneText(.cardTitle).padding(.top, 8)
            Text(verbatim: card.subtitle.isEmpty ? " " : card.subtitle)
                .phoneText(.cardDetail)
                .foregroundStyle(.white.opacity(0.68))
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .frame(width: size.width, alignment: .leading)
    }

    private var person: some View {
        VStack(spacing: 0) {
            PhonePicture(card: card, size: size)
                .frame(width: size.width, height: size.height)
                .clipShape(Circle())
            Text(verbatim: card.title).phoneText(.cardTitle).padding(.top, 8)
            Text(verbatim: card.subtitle.isEmpty ? " " : card.subtitle)
                .phoneText(.cardDetail).foregroundStyle(.white.opacity(0.68))
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .frame(width: size.width)
    }

    private var showAll: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.2x2").font(.system(size: 24, weight: .medium))
            Text("home.showAll").phoneText(.control).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.9))
        .frame(width: size.width, height: size.height)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: PhoneMetrics.posterCorner))
    }

    // MARK: - Pieces

    private func picture(_ corner: CGFloat, isDimmed: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner)
        return PhonePicture(card: card, size: size)
            .frame(width: size.width, height: size.height)
            .overlay {
                if card.kind == .wide {
                    LinearGradient(
                        stops: [.init(color: .black.opacity(0), location: 0.35), .init(color: .black.opacity(0.76), location: 1)],
                        startPoint: .top, endPoint: .bottom)
                } else if isDimmed {
                    LinearGradient(
                        colors: [.black.opacity(0.12), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
            .overlay(alignment: .topTrailing) { badge(card) }
            .overlay(alignment: .bottomLeading) {
                if card.kind != .wide, !card.pills.isEmpty || card.rating != nil {
                    PosterBadgePills(pills: card.pills, fontSize: 9, rating: card.rating).padding(7)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let airs = card.airs { PhoneMark(text: airs).padding(8) }
            }
    }

    @ViewBuilder
    private func badge(_ card: RowCard) -> some View {
        if let mark = card.mark ?? requestMark {
            PhoneMark(text: mark).padding(8)
        } else if card.isPlayed {
            Image(systemName: "checkmark")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Color.Theme.nexusInk)
                .frame(width: 21, height: 21)
                .background(Color.Theme.nexusOrange, in: Circle())
                .padding(9)
        }
    }

    /// A title Seerr knows, from a list kept elsewhere.
    private var requestMark: String? {
        guard card.request != nil else { return nil }
        switch card.status {
        case .pending, .processing: return String(localized: "discovery.mark.requested")
        case .available, .partiallyAvailable: return nil
        default: return String(localized: "discovery.mark.notInLibrary")
        }
    }
}

private struct PhoneMark: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .phoneText(.mark)
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.black.opacity(0.66), in: Capsule())
    }
}

/// The part of a title that was watched, in white that ends in the title's own color.
private struct PhoneProgress: View {
    let progress: RowCard.Progress
    let pictures: [URL]
    @State private var tone: Color = .white

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.32))
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(LinearGradient(
                            stops: [.init(color: .white, location: 0.55), .init(color: tone, location: 1)],
                            startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geometry.size.width * min(max(progress.fraction, 0), 1)))
                }
            }
            .frame(height: 4)
            .shadow(color: .clear, radius: 0)
            .task(id: pictures) {
                if let light = await PhoneGlow.reading(of: pictures, card: nil)?.light { tone = light.one.color }
            }
    }
}

private struct PhonePicture: View {
    let card: RowCard
    let size: CGSize

    var body: some View {
        AsyncCachedImage(url: card.pictures.first, fallbackURL: card.pictures.dropFirst().first) { image in
            image.resizable().aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height)
                .clipped()
        } placeholder: {
            ZStack {
                Rectangle().fill(Color.Theme.surface)
                if case .person(let initials) = card.kind {
                    Text(verbatim: initials).phoneText(.tileTitle).foregroundStyle(.white.opacity(0.7))
                } else if case .provider = card.kind {
                    // Its logo stands here.
                    EmptyView()
                } else if card.pictures.isEmpty {
                    Image(systemName: card.symbol).font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                }
            }
        }
        .spoilerVeil(isHidden: card.isVeiled, style: .image)
    }
}
#endif
