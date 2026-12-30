#if os(tvOS)
import AetherEngine
import AVFoundation
import SwiftUI
import UIKit

/// The dimmed film and the strip of moments over it while the remote browses. Always mounted, so
/// opening it builds nothing.
struct Filmstrip: View {
    let viewModel: PlayerViewModel

    var body: some View {
        let browse = viewModel.seekBrowse
        let provider = viewModel.scrubPreview
        FilmstripHost(
            provider: provider,
            isShown: browse != nil && viewModel.preferences.showScrubPreview,
            seconds: browse == nil ? 0 : Double(viewModel.scrubProgress) * viewModel.scrubReferenceDuration,
            duration: browse == nil ? 0 : viewModel.scrubReferenceDuration,
            back: Double(viewModel.preferences.skipSeconds(direction: -1) * (browse?.holdSteps ?? 1)),
            forward: Double(viewModel.preferences.skipSeconds(direction: 1) * (browse?.holdSteps ?? 1)),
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
    let back: Double
    let forward: Double
    /// Titles without server thumbnails: the newest frame decoded for the selection.
    let still: CGImage?
    /// Dolby Vision that only the system can color comes as a view.
    let drawn: AetherScrubPreviewView?

    func makeUIView(context: Context) -> FilmstripUIView { FilmstripUIView(provider: provider) }

    func updateUIView(_ view: FilmstripUIView, context: Context) {
        guard isShown else { view.close(); return }
        view.show(seconds: seconds, duration: duration, back: back, forward: forward)
        view.setSelected(still: still, drawn: drawn)
    }
}

/// Seven picture views that Core Animation slides; a step costs the main thread a few assignments.
final class FilmstripUIView: UIView {
    private static let slide: TimeInterval = 0.2

    private let provider: ScrubPreviewProvider
    private let pictures: FilmstripPictures
    private let dim = UIView()
    private let strip = UIView()
    private let cards = (0..<FilmstripSlots.count).map { _ in UIImageView() }
    private let ring = UIView()
    private let glow = UIView()
    private var keys = [Int?](repeating: nil, count: FilmstripSlots.count)
    private var slots = FilmstripSlots()
    private var layout = FilmstripLayout()
    private var steps: [Double] = []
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
            card.layer.cornerRadius = 16
            card.backgroundColor = UIColor(white: 0.13, alpha: 1)
            strip.addSubview(card)
        }
        // The frame around the selection stays put while the pictures slide under it.
        ring.layer.borderColor = UIColor(red: 1, green: 122 / 255, blue: 34 / 255, alpha: 1).cgColor
        ring.layer.borderWidth = 5
        ring.layer.cornerRadius = 21
        ring.layer.zPosition = 2
        // Behind the selected picture, or it would color it.
        glow.layer.shadowColor = UIColor(red: 1, green: 106 / 255, blue: 19 / 255, alpha: 1).cgColor
        glow.layer.shadowOpacity = 0.45
        glow.layer.shadowRadius = 26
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
            let (shift, wrapped) = slots.move(to: seconds, back: back, forward: forward, duration: duration)
            UIView.performWithoutAnimation {
                for index in wrapped {
                    // In from beyond the edge it comes around to.
                    place(index, at: slots.slots[index].offset + shift)
                    cards[index].alpha = 0
                    cards[index].image = nil
                    keys[index] = nil
                }
            }
            slideIntoPlace(animated: shift != 0)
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
        keys[index] = keys[index] == key || key == pictures.key(for: slots.center) ? key : nil
    }

    // MARK: -

    private func open(at seconds: Double, duration: Double, back: Double, forward: Double) {
        isOpen = true
        isHidden = false
        slots.reset(to: seconds, back: back, forward: forward, duration: duration)
        keys = keys.map { _ in nil }
        cards.forEach { $0.image = nil }
        if let aspect = provider.serverTiles?.aspect { reshape(aspect) }
        slideIntoPlace(animated: false)
        settle()
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .curveLinear]) {
            self.dim.alpha = 0.84
            self.strip.alpha = 1
        }
    }

    private func settle() {
        pictures.want(slots.moments)
        fill()
        sharpen()
    }

    private func place(_ index: Int, at offset: Int) {
        let card = cards[index]
        card.center = CGPoint(x: layout.x(offset: offset), y: layout.centerY)
        card.transform = offset == 0 ? .identity
            : CGAffineTransform(scaleX: FilmstripLayout.sideScale, y: FilmstripLayout.sideScale)
    }

    private func slideIntoPlace(animated: Bool) {
        let move = {
            for (index, slot) in self.slots.slots.enumerated() {
                self.place(index, at: slot.offset)
                self.cards[index].layer.zPosition = slot.offset == 0 ? 1 : 0
                self.cards[index].alpha = slot.seconds == nil ? 0 : FilmstripLayout.opacity(offset: slot.offset)
            }
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            UIView.performWithoutAnimation(move)
            return
        }
        // From wherever they are, so a hold keeps up and nothing queues.
        UIView.animate(withDuration: Self.slide, delay: 0, options: [.beginFromCurrentState, .curveEaseOut],
                       animations: move)
    }

    private func fill() {
        guard isOpen else { return }
        for (index, slot) in slots.slots.enumerated() {
            guard let seconds = slot.seconds else { continue }
            let key = pictures.key(for: seconds)
            guard keys[index] != key else { continue }
            if let image = pictures.picture(for: key) {
                setImage(image, on: index, fades: false)
                keys[index] = key
            } else if slot.offset != 0, !pictures.isClose(seconds) {
                cards[index].image = nil
            }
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

    /// Once the selection rests: a frame from the film itself in place of the small server picture.
    private func sharpen() {
        sharpenTask?.cancel()
        guard provider.serverTiles != nil, let frame = provider.sharpFrame else { return }
        let seconds = slots.center
        sharpenTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let image = await frame(seconds), !Task.isCancelled,
                  let self, self.isOpen, self.slots.center == seconds,
                  let index = self.slots.slots.firstIndex(where: { $0.offset == 0 }) else { return }
            self.keys[index] = self.pictures.key(for: seconds)
            self.setImage(image, on: index, fades: true)
        }
    }

    private func reshape(_ aspect: CGFloat) {
        let new = FilmstripLayout(aspect: aspect)
        // A server picture and a frame of the same film differ by a rounding.
        guard abs(new.size.height - layout.size.height) > 4 || abs(new.size.width - layout.size.width) > 4 else { return }
        layout = new
        applyShape()
        slideIntoPlace(animated: false)
    }

    private func applyShape() {
        UIView.performWithoutAnimation {
            for card in cards { card.bounds = CGRect(origin: .zero, size: layout.size) }
            let outline = CGRect(origin: .zero, size: layout.size).insetBy(dx: -5, dy: -5)
            ring.bounds = CGRect(origin: .zero, size: outline.size)
            ring.center = CGPoint(x: layout.x(offset: 0), y: layout.centerY)
            glow.frame = ring.frame
            glow.layer.shadowPath = UIBezierPath(roundedRect: ring.bounds, cornerRadius: 21).cgPath
            if let drawn { drawn.frame = ring.bounds.insetBy(dx: 5, dy: 5) }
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
        view.layer.cornerRadius = 16
        view.frame = ring.bounds.insetBy(dx: 5, dy: 5)
        ring.insertSubview(view, at: 0)
    }
}
#endif
