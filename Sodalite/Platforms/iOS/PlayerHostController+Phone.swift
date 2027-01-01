import UIKit

/// The iPhone's own player: the host gives the picture its place, everything else is drawn over it.
extension PlayerHostController {
    /// Reads the space there is and moves the picture. Called on every layout pass, so opening, closing,
    /// turning and folding during playback all come through here.
    func updatePhoneLayout() {
        guard viewModel.usesPhonePlayer else { return }
        let insets = view.window?.safeAreaInsets ?? view.safeAreaInsets
        let layout = PhonePlayerLayout(
            size: view.bounds.size,
            insets: .init(top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right),
            fold: viewModel.externalPlaybackDestination == nil ? viewModel.foldLayout : nil,
            corner: PhoneLayout.isPad ? windowButtons : 0, isPad: PhoneLayout.isPad)
        let before = viewModel.phoneLayout
        if layout != before {
            viewModel.phoneLayout = layout
            applyVideoGravity(for: viewModel.pictureMode)
            if before.map({ $0.isOpen != layout.isOpen }) == true { PlayerOrientation.screenChanged() }
        }
        placePhoneGround()
        // A turn animates by itself. The fold moves nothing but the picture, so that is done here.
        let folds = before.map { ($0.mode == .folded) != (layout.mode == .folded) } == true
        placePhonePicture(animated: folds && view.window != nil)
    }

    /// Moving a pointer over the film brings the controls, as a touch does.
    func observePhonePointer() {
        guard viewModel.usesPhonePlayer, PhoneLayout.isPad else { return }
        view.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(pointerMoved)))
    }

    @objc private func pointerMoved(_ hover: UIHoverGestureRecognizer) {
        // A Pencil held above the glass is on its way to a touch.
        guard hover.state == .changed, hover.zOffset == 0, !viewModel.isInputLocked, !viewModel.isDropdownOpen,
              !viewModel.isNextUpVisible, !viewModel.isSeekBrowsing, viewModel.errorMessage == nil else { return }
        viewModel.showControls ? viewModel.scheduleControlsHide() : viewModel.showControlsTemporarily()
    }

    /// What an iPad window's own buttons cover at the upper left.
    private var windowButtons: CGFloat {
        let clear = view.edgeInsets(for: .safeArea(cornerAdaptation: .horizontal)).left
        return max(0, clear - view.safeAreaInsets.left)
    }

    /// Apple's view brings its own black and moves with the picture, so the rest of the screen needs some too.
    private func placePhoneGround() {
        let ground = view.subviews.lazy.compactMap { $0 as? PhonePlayerGround }.first ?? {
            let ground = PhonePlayerGround()
            ground.backgroundColor = .black
            ground.isUserInteractionEnabled = false
            return ground
        }()
        if view.subviews.first !== ground { view.insertSubview(ground, at: 0) }
        if ground.frame != view.bounds { ground.frame = view.bounds }
    }

    func placePhonePicture(animated: Bool) {
        guard let layout = viewModel.phoneLayout else { return }
        let area = viewModel.isNextUpVisible ? layout.nextUpPicture
            : layout.videoArea(fills: viewModel.pictureMode == .fill && layout.allowsFill)
        let corner: CGFloat = viewModel.isNextUpVisible ? 18 : 0
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return placeVideo(in: area, corner: corner) }
        let curve = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.3, y: 0.9), controlPoint2: CGPoint(x: 0.25, y: 1))
        let move = UIViewPropertyAnimator(duration: PhonePlayerMotion.picture, timingParameters: curve)
        move.addAnimations { self.placeVideo(in: area, corner: corner) }
        move.startAnimation()
    }

    /// The picture also moves for the next episode's screen and for Fill, which change no layout.
    func observePhonePicture() {
        guard viewModel.usesPhonePlayer else { return }
        withObservationTracking {
            _ = (viewModel.isNextUpVisible, viewModel.pictureMode)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.placePhonePicture(animated: true)
                self.observePhonePicture()
            }
        }
    }
}

/// The black behind the picture.
final class PhonePlayerGround: UIView {}

enum PhonePlayerMotion {
    /// How long the picture takes from one place to another.
    static let picture: Double = 0.6
}
