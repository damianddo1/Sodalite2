#if !os(macOS)
import SwiftUI
import UIKit

/// What the next episode screen says about the episode. Missing parts are left out.
struct NextUpLines: Equatable {
    let show: String
    var place: String?
    var title: String?
    var facts: String?
    var overview: String?

    init(item: JellyfinItem, spoilerPolicy: SpoilerPolicy, locale: Locale = .current) {
        if let series = item.seriesName {
            show = series
            if let season = item.parentIndexNumber, let episode = item.indexNumber {
                place = String(localized: "player.seasonEpisode \(season) \(episode)")
            }
            title = spoilerPolicy.visibleTitle(of: item)
        } else {
            show = spoilerPolicy.displayName(of: item)
        }
        var parts: [String] = []
        if let ticks = item.runTimeTicks, ticks > 0 { parts.append(ticks.ticksToDurationDisplay) }
        if let day = HomeUpcoming.airDay(item.premiereDate), let date = Calendar(identifier: .gregorian).date(from: day) {
            parts.append(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)))
        }
        if let rating = item.communityRating, rating > 0 {
            parts.append("★ " + rating.formatted(.number.precision(.fractionLength(1)).locale(locale)))
        }
        facts = parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
        if let text = item.overview, !text.isEmpty, !spoilerPolicy.isHidden(item, surface: .text) { overview = text }
    }
}

#if os(tvOS)
/// The words and the button beside the shrunken credits. The pictures and the video are the host's
/// (`NextUpStage`); every press is too.
struct NextUpView: View {
    let lines: NextUpLines
    let label: String
    let logo: UIImage?
    let run: NextEpisodeRun?
    /// The whole seconds left, nil without a countdown.
    let secondsLeft: Int?
    /// Autoplay or its countdown is off: the button is solid and waits.
    let isSolid: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            mark.padding(.bottom, 32)
            if let place = lines.place {
                Text(place).foregroundStyle(.white.opacity(0.79))
            }
            if let title = lines.title, !title.isEmpty {
                Text(title)
                    .font(AppType.font(size: 46, weight: 660))
                    .tracking(-0.9)
                    .lineLimit(2)
                    .padding(.top, 4)
            }
            if let facts = lines.facts {
                Text(facts).foregroundStyle(.white.opacity(0.79)).padding(.top, 12)
            }
            if let overview = lines.overview {
                Text(overview)
                    .lineSpacing(5)
                    .lineLimit(3)
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.top, 18)
            }
            button.padding(.top, 34)
        }
        .font(AppType.font(size: 29, weight: AppType.Weight.body))
        .foregroundStyle(.white)
        .frame(width: 820, alignment: .leading)
        .padding(.leading, 100)
        .padding(.bottom, 90)
        .frame(width: 1920, height: 1080, alignment: .bottomLeading)
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var mark: some View {
        if let logo {
            Image(uiImage: logo)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 620, maxHeight: 190, alignment: .bottomLeading)
                .accessibilityLabel(lines.show)
        } else {
            Text(lines.show)
                .font(AppType.font(size: 92, weight: 760))
                .tracking(-3.2)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
        }
    }

    private var button: some View {
        HStack(spacing: 18) {
            Image(systemName: "play.fill").font(.system(size: 27))
            Text(label).font(AppType.font(size: 31, weight: 620)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            if let secondsLeft {
                Text(verbatim: "\(secondsLeft)")
                    .font(AppType.font(size: 31, weight: 560))
                    .monospacedDigit()
                    .opacity(0.9)
            }
        }
        .padding(.horizontal, 34)
        .frame(width: 430, height: 84)
        .background { NextUpFill(run: run, isSolid: isSolid) }
        .overlay {
            Capsule().strokeBorder(Color(red: 1, green: 178 / 255, blue: 125 / 255).opacity(0.6), lineWidth: 2)
        }
    }
}
#endif

/// The button's fill. Core Animation carries it the whole way, so it never steps with the seconds.
struct NextUpFill: UIViewRepresentable {
    let run: NextEpisodeRun?
    let isSolid: Bool

    func makeUIView(context: Context) -> Bar { Bar() }
    func updateUIView(_ view: Bar, context: Context) { view.show(run, isSolid: isSolid) }

    final class Bar: UIView {
        private let fill = CAGradientLayer()
        private var shown: NextEpisodeRun?
        private var isSolid = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = UIColor(red: 1, green: 106 / 255, blue: 19 / 255, alpha: 0.32)
            clipsToBounds = true
            fill.colors = [UIColor(red: 1, green: 106 / 255, blue: 19 / 255, alpha: 1).cgColor,
                           UIColor(red: 1, green: 160 / 255, blue: 46 / 255, alpha: 1).cgColor]
            fill.startPoint = CGPoint(x: 0, y: 0.5)
            fill.endPoint = CGPoint(x: 1, y: 0.5)
            fill.anchorPoint = CGPoint(x: 0, y: 0.5)
            layer.addSublayer(fill)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layoutSubviews() {
            super.layoutSubviews()
            layer.cornerRadius = bounds.height / 2
            draw()
        }

        func show(_ run: NextEpisodeRun?, isSolid: Bool) {
            guard run != shown || isSolid != self.isSolid else { return }
            shown = run
            self.isSolid = isSolid
            draw()
        }

        private func draw() {
            guard bounds.width > 0 else { return }
            let now = shown?.fraction() ?? (isSolid ? 1 : 0)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.removeAnimation(forKey: "fill")
            fill.position = CGPoint(x: 0, y: bounds.midY)
            fill.bounds = CGRect(x: 0, y: 0, width: bounds.width * now, height: bounds.height)
            if let shown, shown.held == nil, now < 1 {
                let grow = CABasicAnimation(keyPath: "bounds.size.width")
                grow.fromValue = bounds.width * now
                grow.toValue = bounds.width
                grow.duration = shown.left() / .seconds(1)
                grow.timingFunction = CAMediaTimingFunction(name: .linear)
                fill.bounds.size.width = bounds.width
                fill.add(grow, forKey: "fill")
            }
            CATransaction.commit()
        }
    }
}
#endif
