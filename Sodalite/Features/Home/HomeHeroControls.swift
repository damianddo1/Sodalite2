#if os(tvOS)
import SwiftUI

/// The banner's buttons (DESIGN.md): Play in white with dark text, the others in glass. Focus lifts
/// them and draws the thin white ring; nothing changes width, so the row never moves under the eye.
struct HomeHeroButtonStyle: ButtonStyle {
    var isPrimary = false
    var isCircle = false

    @Environment(\.isFocused) private var isFocused

    static let height: CGFloat = 66

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(AppType.button)
            .labelStyle(HomeHeroLabelStyle())
            .padding(.horizontal, isCircle ? 0 : 32)
            .frame(width: isCircle ? Self.height : nil, height: Self.height)

        Group {
            if isPrimary {
                label
                    .foregroundStyle(Color(red: 0.043, green: 0.043, blue: 0.059))
                    .background(Capsule().fill(.white.opacity(isFocused ? 1 : 0.86)))
            } else {
                label
                    .foregroundStyle(.white)
                    .background(Capsule().fill(.white.opacity(isFocused ? 0.20 : 0)))
                    .appGlass(in: Capsule())
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(.white, lineWidth: 2)
                .padding(-6)
                .opacity(isFocused ? 0.9 : 0)
        }
        .focusResponse(
            FocusResponse(
                scale: 1.06,
                shadow: .init(opacity: 0.3, radius: 14, y: 6),
                animation: FocusResponse.card.animation
            ),
            isFocused: isFocused, isPressed: configuration.isPressed, pressedScale: 0.96
        )
    }
}

private struct HomeHeroLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            configuration.icon.font(.system(size: 25, weight: .semibold))
            configuration.title.lineLimit(1)
        }
        .fixedSize()
    }
}

/// The facts and the two lines of story under the banner's title.
struct HomeHeroSummary: View {
    let item: JellyfinItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !facts.isEmpty {
                Text(verbatim: facts.joined(separator: "  ·  "))
                    .font(AppType.meta)
                    .foregroundStyle(.white.opacity(0.80))
                    .lineLimit(1)
            }
            if let overview = item.overview, !overview.isEmpty {
                Text(verbatim: overview)
                    .font(AppType.body)
                    .foregroundStyle(.white.opacity(0.88))
                    .lineSpacing(4)
                    .lineLimit(2)
            }
        }
        // The art behind the text is already dark on this side; this only holds bright skies off it.
        .shadow(color: .black.opacity(0.5), radius: 8, y: 1)
    }

    /// Whatever the server knows, in the order the reference has it.
    private var facts: [String] {
        var parts: [String] = []
        if let year = item.productionYear { parts.append(String(year)) }
        if let rating = item.officialRating, !rating.isEmpty { parts.append(rating) }
        if item.type == .movie, let runtime = item.runTimeTicks, runtime > 0 {
            parts.append(runtime.ticksToDurationDisplay)
        }
        let genres = (item.genres ?? []).prefix(3)
        if !genres.isEmpty { parts.append(genres.joined(separator: ", ")) }
        if let score = item.communityRating, score > 0 {
            parts.append("★ " + score.formatted(.number.precision(.fractionLength(1))))
        }
        return parts
    }
}
#endif
