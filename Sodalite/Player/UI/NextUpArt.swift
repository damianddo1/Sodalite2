#if os(tvOS)
import UIKit

/// The next episode screen's pictures, finished ahead of time and off the main thread: the backdrop
/// with its dark fades, the small picture's shadow and outline all in one, and the piece of it that
/// rounds the video's corners from above. The video itself is never masked, which keeps an HDR film on
/// the path it plays on.
nonisolated struct NextUpArt: Sendable {
    /// Where the running episode goes on a 1920 x 1080 screen.
    static let video = CGRect(x: 1010, y: 96, width: 816, height: 459)
    static let videoScale: CGFloat = 0.425
    static let corner: CGFloat = 24
    /// The outline's room around the video.
    static let edge: CGFloat = 4
    static let screen = CGSize(width: 1920, height: 1080)

    let itemID: String
    let backdrop: UIImage
    let corners: UIImage
    let logo: UIImage?

    @concurrent
    static func make(itemID: String, pictures: [URL], logo: URL?, auth: ImageAuth) async -> NextUpArt? {
        async let mark = logo == nil ? nil : CardArtwork.load([logo!], auth: auth)
        let picture = pictures.isEmpty ? nil : await CardArtwork.load(pictures, auth: auth)
        guard !Task.isCancelled else { return nil }
        let backdrop = backdrop(of: picture)
        return NextUpArt(itemID: itemID, backdrop: backdrop, corners: corners(of: backdrop), logo: await mark)
    }

    static func backdrop(of picture: UIImage?) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: screen, format: format).image { renderer in
            let context = renderer.cgContext
            UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: screen))
            if let picture, picture.size.width > 0, picture.size.height > 0 {
                let scale = max(screen.width / picture.size.width, screen.height / picture.size.height)
                let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
                picture.draw(in: CGRect(x: (screen.width - size.width) / 2, y: (screen.height - size.height) / 2,
                                        width: size.width, height: size.height))
            }
            // From the lower left, where the text stands, and up from the bottom.
            fade(context, from: CGPoint(x: 0, y: 1000), to: CGPoint(x: 1480, y: 600),
                 stops: [(0.05, 0.93), (0.4, 0.62), (0.95, 0)])
            fade(context, from: CGPoint(x: 0, y: 1080), to: CGPoint(x: 0, y: 590), stops: [(0, 0.6), (1, 0)])
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: 30), blur: 90,
                              color: UIColor.black.withAlphaComponent(0.85).cgColor)
            UIColor.black.setFill()
            UIBezierPath(roundedRect: video, cornerRadius: corner).fill()
            context.restoreGState()
            UIColor(white: 1, alpha: 0.85).setFill()
            UIBezierPath(roundedRect: video.insetBy(dx: -2.5, dy: -2.5), cornerRadius: corner + 2.5).fill()
            UIColor.black.setFill()
            UIBezierPath(roundedRect: video, cornerRadius: corner).fill()
        }
    }

    /// The backdrop around the video's rounded shape, with a hole for the video.
    static func corners(of backdrop: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        format.preferredRange = .standard
        let area = video.insetBy(dx: -edge, dy: -edge)
        return UIGraphicsImageRenderer(size: area.size, format: format).image { renderer in
            renderer.cgContext.translateBy(x: -area.minX, y: -area.minY)
            backdrop.draw(at: .zero)
            UIColor(white: 1, alpha: 0.85).setFill()
            UIBezierPath(roundedRect: video.insetBy(dx: -2.5, dy: -2.5), cornerRadius: corner + 2.5).fill()
            UIBezierPath(roundedRect: video, cornerRadius: corner).fill(with: .clear, alpha: 1)
        }
    }

    private static func fade(_ context: CGContext, from: CGPoint, to: CGPoint, stops: [(CGFloat, CGFloat)]) {
        let colors = stops.map { UIColor(white: 0, alpha: $0.1).cgColor } as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors,
                                        locations: stops.map(\.0)) else { return }
        context.drawLinearGradient(gradient, start: from, end: to,
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
}

/// Moves the running episode into its corner and back. AVKit's own containers are scaled as finished
/// pictures: nothing is laid out again, and the video never leaves its layer.
@MainActor
final class NextUpStage {
    private let backdrop = UIImageView()
    private let corners = UIImageView()
    private let cover = UIView()
    private(set) var isSmall = false
    /// Counts the changes, so a late step of an earlier one does nothing.
    private var turn = 0
    private var isLeaving = false
    private var uncoversOnceSettled = false

    static let transform = CGAffineTransform(
        translationX: NextUpArt.video.midX - NextUpArt.screen.width / 2,
        y: NextUpArt.video.midY - NextUpArt.screen.height / 2
    ).scaledBy(x: NextUpArt.videoScale, y: NextUpArt.videoScale)

    init() {
        backdrop.frame = CGRect(origin: .zero, size: NextUpArt.screen)
        backdrop.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)
        corners.frame = NextUpArt.video.insetBy(dx: -NextUpArt.edge, dy: -NextUpArt.edge)
        corners.alpha = 0
        cover.frame = backdrop.frame
        cover.backgroundColor = .black
        cover.alpha = 0
        for view in [backdrop, corners, cover] { view.isUserInteractionEnabled = false }
    }

    /// `videos` are the direct children of `root` that hold the picture; `overlay` is our own chrome.
    func shrink(_ videos: [UIView], in root: UIView, below overlay: UIView, art: NextUpArt?) {
        turn += 1
        let turn = turn
        isSmall = true
        isLeaving = false
        cover.alpha = 0
        root.insertSubview(backdrop, at: 0)
        root.insertSubview(corners, belowSubview: overlay)
        root.insertSubview(cover, belowSubview: overlay)
        corners.alpha = 0
        show(art)
        guard !UIAccessibility.isReduceMotionEnabled else {
            throughBlack(turn) {
                videos.forEach { $0.transform = Self.transform }
                self.corners.alpha = 1
            }
            return
        }
        move { videos.forEach { $0.transform = Self.transform } }
        UIView.animate(withDuration: 0.22, delay: 0.36, options: [.beginFromCurrentState, .curveLinear]) {
            self.corners.alpha = 1
        }
    }

    /// Back to the whole screen for the rest of the credits.
    func grow(_ videos: [UIView]) {
        guard isSmall else { return }
        turn += 1
        let turn = turn
        isSmall = false
        guard !UIAccessibility.isReduceMotionEnabled else {
            throughBlack(turn) { self.settle(videos) }
            return
        }
        UIView.animate(withDuration: 0.08, delay: 0, options: .beginFromCurrentState) { self.corners.alpha = 0 }
        move { videos.forEach { $0.transform = .identity } } completion: {
            if self.turn == turn { self.settle(videos) }
        }
    }

    /// On to the next episode: black at once, then everything back in place unseen. `uncover` ends it.
    func leave(_ videos: [UIView]) {
        guard isSmall else { return }
        turn += 1
        let turn = turn
        isSmall = false
        isLeaving = true
        uncoversOnceSettled = false
        UIView.animate(withDuration: 0.2, delay: 0, options: .beginFromCurrentState) {
            self.cover.alpha = 1
        } completion: { _ in
            guard self.turn == turn else { return }
            self.settle(videos, keepsCover: true)
            self.isLeaving = false
            if self.uncoversOnceSettled { self.uncover() }
        }
    }

    func uncover() {
        guard cover.superview != nil, !isSmall else { return }
        // The next episode can be there before the black is.
        guard !isLeaving else { uncoversOnceSettled = true; return }
        UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState) {
            self.cover.alpha = 0
        } completion: { _ in
            if !self.isSmall { self.cover.removeFromSuperview() }
        }
    }

    /// A picture that was not ready in time.
    func show(_ art: NextUpArt?) {
        guard backdrop.image !== art?.backdrop else { return }
        if backdrop.image == nil, isSmall, backdrop.superview != nil {
            let fade = CATransition()
            fade.duration = 0.3
            backdrop.layer.add(fade, forKey: "arrive")
        }
        backdrop.image = art?.backdrop
        corners.image = art?.corners
    }

    /// AVKit lays its containers out again now and then; the picture stays where it was put.
    func keep(_ videos: [UIView]) {
        guard isSmall else { return }
        for video in videos where video.transform != Self.transform { video.transform = Self.transform }
    }

    private func settle(_ videos: [UIView], keepsCover: Bool = false) {
        videos.forEach { $0.transform = .identity }
        backdrop.removeFromSuperview()
        corners.removeFromSuperview()
        backdrop.image = nil
        corners.image = nil
        if !keepsCover { cover.removeFromSuperview() }
    }

    private func move(_ change: @escaping () -> Void, completion: @escaping () -> Void = {}) {
        let curve = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.3, y: 0.9), controlPoint2: CGPoint(x: 0.25, y: 1))
        let animator = UIViewPropertyAnimator(duration: 0.7, timingParameters: curve)
        animator.addAnimations(change)
        animator.addCompletion { _ in completion() }
        animator.startAnimation()
    }

    private func throughBlack(_ turn: Int, _ change: @escaping () -> Void) {
        UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState) {
            self.cover.alpha = 1
        } completion: { _ in
            guard self.turn == turn else { return }
            change()
            UIView.animate(withDuration: 0.25) { self.cover.alpha = 0 }
        }
    }
}
#endif
