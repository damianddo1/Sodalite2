#if !os(macOS)
import AetherEngine
import AVFoundation
import SwiftUI
import UIKit

/// The dimmed film and the strip of moments over it while the remote browses. Always mounted, so
/// opening it builds nothing.
struct Filmstrip: View {
    let viewModel: PlayerViewModel
    var style = FilmstripStyle.tv
    /// Seconds between two pictures; nil takes the length of a skip.
    var step: Double?

    var body: some View {
        let browse = viewModel.seekBrowse
        let provider = viewModel.scrubPreview
        FilmstripHost(
            provider: provider,
            isShown: browse != nil && viewModel.preferences.showScrubPreview,
            seconds: browse == nil ? 0 : Double(viewModel.scrubProgress) * viewModel.scrubReferenceDuration,
            duration: browse == nil ? 0 : viewModel.scrubReferenceDuration,
            style: style,
            back: step ?? Double(viewModel.preferences.skipSeconds(direction: -1) * (browse?.holdSteps ?? 1)),
            forward: step ?? Double(viewModel.preferences.skipSeconds(direction: 1) * (browse?.holdSteps ?? 1)),
            still: browse == nil ? nil : provider.previewImage,
            drawn: browse != nil && provider.showsPreviewView ? provider.previewView : nil
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FilmstripHost: UIViewRepresentable {
    let provider: ScrubPreviewProvider
    let isShown: Bool
    let seconds: Double
    let duration: Double
    let style: FilmstripStyle
    let back: Double
    let forward: Double
    /// Titles without server thumbnails: the newest frame decoded for the selection.
    let still: CGImage?
    /// Dolby Vision that only the system can color comes as a view.
    let drawn: AetherScrubPreviewView?

    func makeUIView(context: Context) -> FilmstripUIView { FilmstripUIView(provider: provider) }

    func updateUIView(_ view: FilmstripUIView, context: Context) {
        view.style = style
        guard isShown else { view.close(); return }
        view.show(seconds: seconds, duration: duration, back: back, forward: forward)
        view.setSelected(still: still, drawn: drawn)
    }
}

/// Seven picture views in fixed places; a step swaps their pictures and moves nothing.
final class FilmstripUIView: UIView {
    private let provider: ScrubPreviewProvider
    private let pictures: FilmstripPictures
    private let dim = UIView()
    private let strip = UIView()
    private let cards = (0..<FilmstripSlots.count).map { _ in UIImageView() }
    private let ring = UIView()
    private let glow = UIView()
    private struct Shown: Equatable {
        let key: Int
        let picture: ObjectIdentifier?
    }
    private var shown = [Shown?](repeating: nil, count: FilmstripSlots.count)
    private var slots = FilmstripSlots()
    private var layout = FilmstripLayout()
    private var steps: [Double] = []
    /// The iPhone turns and folds, so its strip can move while it is mounted.
    var style = FilmstripStyle.tv {
        didSet {
            guard style != oldValue else { return }
            layout = FilmstripLayout(aspect: layout.size.width / max(1, layout.size.height), style: style)
            applyShape()
            if isOpen { arrange() }
        }
    }
    private var isOpen = false
    private var sharpenTask: Task<Void, Never>?

    init(provider: ScrubPreviewProvider) {
        self.provider = provider
        pictures = FilmstripPictures(provider: provider)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isHidden = true
        dim.backgroundColor = UIColor(red: 5 / 255, green: 5 / 255, blue: 6 / 255, alpha: 1)
        dim.alpha = 0
        strip.alpha = 0
        addSubview(dim)
        addSubview(strip)
        for card in cards {
            card.contentMode = .scaleAspectFill
            card.clipsToBounds = true
            card.backgroundColor = UIColor(white: 0.13, alpha: 1)
            strip.addSubview(card)
        }
        // The frame around the selection.
        ring.layer.borderColor = UIColor(red: 1, green: 122 / 255, blue: 34 / 255, alpha: 1).cgColor
        ring.layer.zPosition = 2
        // Behind the selected picture, or it would color it.
        glow.layer.shadowColor = UIColor(red: 1, green: 106 / 255, blue: 19 / 255, alpha: 1).cgColor
        glow.layer.shadowOpacity = 0.45
        glow.layer.shadowOffset = .zero
        glow.layer.zPosition = 0.5
        strip.addSubview(glow)
        strip.addSubview(ring)
        pictures.didLoad = { [weak self] in self?.fill() }
        applyShape()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        strip.frame = bounds
    }

    func show(seconds: Double, duration: Double, back: Double, forward: Double) {
        guard duration > 0 else { return }
        if !isOpen {
            open(at: seconds, duration: duration, back: back, forward: forward)
        } else if seconds != slots.center || steps != [back, forward] {
            slots.show(seconds, back: back, forward: forward, duration: duration)
            arrange()
            settle()
        }
        steps = [back, forward]
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        sharpenTask?.cancel()
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveLinear]) {
            self.dim.alpha = 0
            self.strip.alpha = 0
        } completion: { _ in
            guard !self.isOpen else { return }
            self.isHidden = true
            self.pictures.clear()
            self.cards.forEach { $0.image = nil }
            self.setDrawn(nil)
        }
    }

    /// What the provider decoded for the selection, when there are no server thumbnails to cut from.
    func setSelected(still: CGImage?, drawn: AetherScrubPreviewView?) {
        setDrawn(drawn)
        guard provider.serverTiles == nil, drawn == nil, let still, let seconds = provider.previewSeconds else { return }
        let key = pictures.key(for: seconds)
        guard pictures.picture(for: key) !== still else { return }
        // Not from inside a SwiftUI update.
        Task { [pictures] in pictures.keep(still, as: key) }
        guard let index = slots.slots.firstIndex(where: { $0.offset == 0 }) else { return }
        // A frame that comes late, for a moment just passed, still beats an empty one.
        setImage(still, on: index, fades: false)
        shown[index] = shown[index]?.key == key || key == pictures.key(for: slots.center) ? Shown(key: key, picture: ObjectIdentifier(still)) : nil
    }

    // MARK: -

    private func open(at seconds: Double, duration: Double, back: Double, forward: Double) {
        isOpen = true
        isHidden = false
        slots.show(seconds, back: back, forward: forward, duration: duration)
        shown = shown.map { _ in nil }
        cards.forEach { $0.image = nil }
        if let aspect = provider.serverTiles?.aspect { reshape(aspect) }
        arrange()
        settle()
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .curveLinear]) {
            self.dim.alpha = self.style.dim
            self.strip.alpha = 1
        }
    }

    private func settle() {
        pictures.want(slots.moments)
        fill()
        sharpen()
    }

    /// Each picture in its place; past the beginning or the end a place is empty.
    private func arrange() {
        UIView.performWithoutAnimation {
            for (index, slot) in slots.slots.enumerated() {
                let card = cards[index]
                card.center = CGPoint(x: layout.x(offset: slot.offset), y: layout.y(offset: slot.offset))
                card.transform = slot.offset == 0 ? .identity
                    : CGAffineTransform(scaleX: FilmstripLayout.sideScale, y: FilmstripLayout.sideScale)
                card.layer.zPosition = slot.offset == 0 ? 1 : 0
                card.alpha = slot.seconds == nil ? 0 : FilmstripLayout.opacity(offset: slot.offset)
                if slot.seconds == nil { card.image = nil; shown[index] = nil }
            }
        }
    }

    private func fill() {
        guard isOpen else { return }
        for (index, slot) in slots.slots.enumerated() {
            guard let seconds = slot.seconds else { continue }
            let key = pictures.key(for: seconds)
            if let image = pictures.picture(for: key) {
                let best = Shown(key: key, picture: ObjectIdentifier(image))
                guard shown[index] != best else { continue }
                // The same moment, sharper, fades in; another moment is simply there.
                setImage(image, on: index, fades: shown[index]?.key == key)
                shown[index] = best
            }
            // Until it is there, the picture before it stays: an empty place would flicker.
        }
    }

    private func setImage(_ image: CGImage, on index: Int, fades: Bool) {
        if image.height > 0 { reshape(CGFloat(image.width) / CGFloat(image.height)) }
        if fades {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.18
            cards[index].layer.add(fade, forKey: "sharpen")
        }
        cards[index].image = UIImage(cgImage: image)
    }

    /// Once the selection rests: a frame from the film itself in place of the small server picture. The
    /// two beside it follow after a longer rest, and only where the server has no large pictures: a read
    /// still under way on Select would hold up the seek.
    private func sharpen() {
        sharpenTask?.cancel()
        guard provider.serverTiles != nil, let frame = provider.sharpFrame else { return }
        let moments = Array(slots.moments.prefix(provider.largeTiles == nil ? 3 : 1))
        sharpenTask = Task { [weak self] in
            for (index, seconds) in moments.enumerated() {
                try? await Task.sleep(for: .milliseconds(index == 1 ? 600 : index == 0 ? 200 : 0))
                guard !Task.isCancelled, let pictures = self?.pictures else { return }
                let key = pictures.key(for: seconds)
                guard index == 0 ? !pictures.hasFrame(at: seconds) : pictures.grade(for: key) != .film else { continue }
                guard let image = await frame(seconds), !Task.isCancelled, self?.isOpen == true else { continue }
                pictures.keep(image, as: key, grade: .film, seconds: seconds)
            }
        }
    }

    private func reshape(_ aspect: CGFloat) {
        let new = FilmstripLayout(aspect: aspect, style: style)
        // A server picture and a frame of the same film differ by a rounding.
        guard abs(new.size.height - layout.size.height) > 4 || abs(new.size.width - layout.size.width) > 4 else { return }
        layout = new
        applyShape()
        arrange()
    }

    private func applyShape() {
        UIView.performWithoutAnimation {
            for card in cards {
                card.bounds = CGRect(origin: .zero, size: layout.size)
                card.layer.cornerRadius = style.corner
            }
            let outline = CGRect(origin: .zero, size: layout.size).insetBy(dx: -style.ring, dy: -style.ring)
            ring.layer.borderWidth = style.ring
            ring.layer.cornerRadius = style.corner + style.ring
            glow.layer.shadowRadius = style.glow
            ring.bounds = CGRect(origin: .zero, size: outline.size)
            ring.center = CGPoint(x: layout.x(offset: 0), y: layout.centerY)
            glow.frame = ring.frame
            glow.layer.shadowPath = UIBezierPath(roundedRect: ring.bounds, cornerRadius: style.corner + style.ring).cgPath
            if let drawn { drawn.frame = ring.bounds.insetBy(dx: style.ring, dy: style.ring) }
        }
    }

    private weak var drawn: AetherScrubPreviewView?

    private func setDrawn(_ view: AetherScrubPreviewView?) {
        guard view !== drawn else { return }
        drawn?.removeFromSuperview()
        drawn = view
        guard let view else { return }
        view.videoGravity = .resizeAspectFill
        view.clipsToBounds = true
        view.layer.cornerRadius = style.corner
        view.frame = ring.bounds.insetBy(dx: style.ring, dy: style.ring)
        ring.insertSubview(view, at: 0)
    }
}
#endif
