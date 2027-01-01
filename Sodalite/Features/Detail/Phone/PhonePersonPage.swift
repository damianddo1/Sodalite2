#if os(iOS)
import SwiftUI

/// A person: the photo, who they are, and what they are known for. Only the photo colors the page.
struct PhonePersonPage<Rows: View>: View {
    let facts: PersonFacts
    let state: PhoneTitleLight
    @ViewBuilder let rows: (PhonePageSpace) -> Rows

    var body: some View {
        ZStack {
            PhoneTitleGround(state: state, poster: facts.photos.first)
            PhoneTitlePage(state: state, hero: hero, rows: rows)
        }
        .hidesToolbarBackground()
    }

    private func hero(_ space: PhonePageSpace) -> some View {
        let metrics = PhonePersonMetrics(size: space.size, margin: space.metrics.margin)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: metrics.isOpen ? .center : .bottom, spacing: 0) {
                photo(metrics).frame(width: metrics.words - space.metrics.margin, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: facts.name)
                        .phoneText(
                            .hero(facts.name.count > 22 ? metrics.name - 5 : metrics.name), keeping: facts.name,
                            in: space.size.width - metrics.words - space.metrics.margin - space.rail)
                        .lineLimit(4)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    if let job = facts.job, !job.isEmpty {
                        Text(verbatim: job).phoneText(.rowTitle).fontWeight(.semibold).lineLimit(2).padding(.top, 6)
                    }
                    if !facts.life.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(lines, id: \.self) { Text(verbatim: $0) }
                        }
                        .phoneText(.facts)
                        .opacity(0.76)
                        .padding(.top, 9)
                    }
                    if metrics.isOpen { story(8).padding(.top, 16) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !metrics.isOpen { story(4) }
        }
        .padding(.top, metrics.top)
        .padding(.leading, space.metrics.margin)
        .padding(.trailing, space.metrics.margin + space.rail)
        .frame(maxWidth: .infinity, minHeight: metrics.height, alignment: .topLeading)
    }

    /// The place of birth stands on a line of its own, since it would break anywhere beside the photo.
    private var lines: [String] { Self.lines(of: facts.life) }

    static func lines(of life: [String]) -> [String] {
        life.flatMap { line -> [String] in
            let parts = line.components(separatedBy: "  ·  ")
            guard parts.count == 3 else { return [parts.joined(separator: " · ")] }
            return [parts[0] + " · " + parts[2], parts[1]]
        }
    }

    private func photo(_ metrics: PhonePersonMetrics) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15)
        return AsyncCachedImage(url: facts.photos.first, fallbackURL: facts.photos.dropFirst().first) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            PersonTile(light: state.light, iconSize: metrics.photo.width * 0.36)
        }
        .frame(width: metrics.photo.width, height: metrics.photo.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
        .background { shape.fill(.black.opacity(0.5)).shadow(color: .black.opacity(0.45), radius: 14, y: 10) }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func story(_ lines: Int) -> some View {
        if let text = facts.biography, !text.isEmpty { PhoneStory(text: text, lines: lines) }
    }
}
#endif
