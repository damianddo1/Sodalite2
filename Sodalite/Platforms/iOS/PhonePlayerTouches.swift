import AetherEngine
import SwiftUI
import UIKit

/// Watches every finger on the iPhone's player and hands them to `PhoneTouchReader`. It sits on the whole
/// overlay, so two fingers mean the same over the picture, the bar and a button. It takes nothing away from
/// the buttons, except when a second finger joins: then whatever was being pressed is let go.
final class PhonePlayerTouches: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var viewModel: PlayerViewModel?
    private var reader = PhoneTouchReader()
    private var ids: [ObjectIdentifier: Int] = [:]
    private var nextID = 0
    private var clock: Task<Void, Never>?
    private var drag: PhoneBarDrag?
    private var barWidth: CGFloat = 0
    private var level: (isLeft: Bool, start: Double)?
    private let holdTap = UIImpactFeedbackGenerator(style: .medium)

    init(viewModel: PlayerViewModel) {
        self.viewModel = viewModel
        super.init(target: nil, action: nil)
        delegate = self
        delaysTouchesEnded = false
    }

    /// Buttons ask this first: a finger that was one of two pressed nothing.
    var isMuted: Bool { reader.isMuted(at: CACurrentMediaTime()) }

    /// Nothing else is held up by this, and nothing holds it up.
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    // MARK: - Fingers

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let viewModel, listens(viewModel) else { return }
        if let layout = viewModel.phoneLayout {
            reader.bounds = CGRect(origin: .zero, size: layout.size)
            reader.widestEdge = layout.isPad ? PhoneTouchNumbers.levelEdgePad : .infinity
            reader.picture = layout.picture(fills: viewModel.pictureMode == .fill && layout.allowsFill)
        }
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            nextID += 1
            ids[ObjectIdentifier(touch)] = nextID
            let ground = (touch.view as? PhoneTouchGroundView)?.ground ?? .control
            if ground == .bar { barWidth = touch.view?.bounds.width ?? 0 }
            perform(reader.began(nextID, at: touch.location(in: view), ground: ground, time: touch.timestamp), at: touch.timestamp)
        }
        // Ready in time for a hold, or the tap would come late.
        if ids.count == 1, mayHold { holdTap.prepare() }
        if ids.count == 2, state == .possible { state = .began }
        schedule()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            guard let id = ids[ObjectIdentifier(touch)] else { continue }
            perform(reader.moved(id, to: touch.location(in: view), time: touch.timestamp), at: touch.timestamp)
        }
        schedule()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            guard let id = ids.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            perform(reader.ended(id, time: touch.timestamp), at: touch.timestamp)
        }
        leave(.ended)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            guard let id = ids.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            perform(reader.cancelled(id, time: touch.timestamp), at: touch.timestamp)
        }
        leave(.cancelled)
    }

    override func reset() {
        super.reset()
        // Taken away by the system with fingers still down.
        if !ids.isEmpty {
            ids = [:]
            perform(reader.reset(), at: CACurrentMediaTime())
        }
        schedule()
    }

    private func leave(_ last: UIGestureRecognizer.State) {
        if ids.isEmpty { state = state == .possible ? .failed : last }
        schedule()
    }

    /// Holds and single taps are decided by time passing, not by a finger.
    private func schedule() {
        clock?.cancel()
        guard let deadline = reader.deadline else { return }
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, deadline - CACurrentMediaTime())))
            guard !Task.isCancelled, let self else { return }
            let now = max(deadline, CACurrentMediaTime())
            self.perform(self.reader.tick(at: now, mayHold: self.mayHold), at: now)
            self.schedule()
        }
    }

    // MARK: - What they do

    /// The error screen, the search for subtitles and the like take their own touches.
    private func listens(_ viewModel: PlayerViewModel) -> Bool {
        !viewModel.isInputLocked && viewModel.errorMessage == nil && !viewModel.subtitleSearchVisible
            && !viewModel.isSubtitleDeletePromptVisible && !(viewModel.isLoading && !viewModel.hasStartedPlaying)
    }

    private var mayHold: Bool {
        guard let viewModel else { return false }
        return viewModel.isPlaying && !viewModel.isDropdownOpen && !viewModel.isNextUpVisible && !viewModel.isLoading
    }

    private func perform(_ actions: [PhoneTouchReader.Action], at time: Double) {
        guard let viewModel else { return }
        for action in actions { perform(action, on: viewModel, at: time) }
    }

    private func perform(_ action: PhoneTouchReader.Action, on viewModel: PlayerViewModel, at time: Double) {
        let layout = viewModel.phoneLayout
        switch action {
        case .twoFingerTap:
            // The picture alone answers. Controls that happen to be up stay as they are.
            viewModel.togglePlayPause()
        case .toggleControls, .middle, .skip:
            if viewModel.isNextUpVisible { return }
            if viewModel.isDropdownOpen { return viewModel.leaveMenu() }
            switch action {
            case .middle: viewModel.togglePlayPause(raisesControls: true)
            case .skip(let direction): viewModel.seekJumpByConfiguredInterval(direction: direction)
            default: viewModel.showControls ? viewModel.hideControls() : viewModel.showControlsTemporarily()
            }
        case .holdBegan:
            viewModel.isHoldingFast = true
            viewModel.player.setRate(PhoneTouchNumbers.holdSpeed)
            holdTap.impactOccurred(intensity: PhoneTouchNumbers.holdTapStrength)
        case .holdEnded:
            guard viewModel.isHoldingFast else { return }
            viewModel.isHoldingFast = false
            viewModel.player.setRate(PlayerViewModel.speedOptions[viewModel.activeSpeedIndex])
        case .fill: if layout?.allowsFill == true, !viewModel.isDropdownOpen { viewModel.selectPictureMode(.fill) }
        case .fit: if layout?.allowsFill == true, !viewModel.isDropdownOpen { viewModel.selectPictureMode(.original) }
        case .barBegan(let x):
            viewModel.beginSeekBrowse()
            guard viewModel.isSeekBrowsing else { return }
            let duration = viewModel.scrubReferenceDuration
            drag = PhoneBarDrag(origin: Double(viewModel.scrubProgress) * duration, duration: duration,
                                width: barWidth, x: x, time: time)
        case .barMoved(let x):
            drag?.move(to: x, at: time)
            if let drag { viewModel.browse(toSeconds: drag.target) }
        case .barEnded:
            defer { drag = nil }
            guard drag != nil else { return }
            let isBack = viewModel.seekBrowse.map {
                abs(Double(viewModel.scrubProgress) * viewModel.scrubReferenceDuration - $0.originSeconds) < 0.5
            } ?? true
            isBack ? viewModel.cancelScrub() : viewModel.commitScrub(keepsPause: true)
        case .barCancelled:
            if drag != nil { viewModel.cancelScrub() }
            drag = nil
        case .levelBegan(let isLeft):
            let control: PlayerControl = isLeft ? .brightnessSwipe : .volumeSwipe
            guard viewModel.preferences.playerControls.isVisible(control, in: .gestures), !viewModel.isNextUpVisible,
                  !viewModel.isDropdownOpen,
                  !isLeft || ExternalPlaybackPresentation.localPictureControlsApply(destination: viewModel.externalPlaybackDestination)
            else { return }
            let brightness = view?.window?.windowScene?.screen.brightness ?? 0.5
            level = (isLeft, isLeft ? Double(brightness) : Double(PlayerSystemVolume.current))
        case .levelMoved(let down):
            guard let level else { return }
            let height = layout?.isWide == false ? layout?.picture(fills: false).height ?? 0 : view?.bounds.height ?? 0
            let value = level.start + PlayerTouchInput.levelDelta(translationY: down, height: height)
            level.isLeft ? viewModel.setBrightness(CGFloat(value)) : viewModel.setVolume(Float(value))
        case .levelEnded: level = nil
        }
    }
}

/// Tells `PhonePlayerTouches` what a finger came down on. Anything without one is a button's own.
final class PhoneTouchGroundView: UIView {
    var ground = PhoneTouchReader.Ground.picture
}

struct PhoneTouchGround: UIViewRepresentable {
    let ground: PhoneTouchReader.Ground

    func makeUIView(context: Context) -> PhoneTouchGroundView {
        let view = PhoneTouchGroundView()
        view.ground = ground
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: PhoneTouchGroundView, context: Context) { view.ground = ground }
}

extension EnvironmentValues {
    /// Set over the iPhone's player.
    @Entry var phoneTouches: PhonePlayerTouches?
}

extension PlayerViewModel {
    /// Out of an open menu altogether, whatever page it is on.
    func leaveMenu() {
        trackDropdown = .none
        scheduleControlsHide()
    }
}
