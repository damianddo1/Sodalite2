#if os(tvOS) || os(iOS)
import AVKit
import UIKit
import CoreMedia
#if os(iOS)
import Combine
import MediaPlayer
#endif
import AetherEngine

/// View whose backing layer IS an AVPlayerLayer, so bounds changes track autoresizing without manual layout.
final class PiPSourceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Host-built PiP for the tvOS player: AVKit exposes no API to trigger its own PiP from custom chrome,
/// so this owns an AVPictureInPictureController around a second full-size AVPlayerLayer that covers
/// AVKit's render layer with identical content (same AVPlayer, decode happens once).
@MainActor
final class PlayerPiPController: NSObject {
    let sourceView = PiPSourceView()

    private var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?
    /// Bound SW-path bridge (sample-buffer mode); nil while in playerLayer mode.
    private var boundSoftwareSource: SoftwarePiPSource?

    #if os(iOS)
    /// iPhone: this controller is the only one, for both kinds of video. It starts by itself when the app
    /// is left, and follows a title that changes from one kind to the other. Off, iPad and live TV keep
    /// AVKit's window for native video and use this one for software video only.
    var isOnlyWindow = false
    /// Whether the iPhone's window opens by itself when the app is left.
    var startsByItself = true
    #endif

    var onPossibleChanged: ((Bool) -> Void)?
    var onWillStart: (() -> Void)?
    var onDidStart: (() -> Void)?
    var onFailedToStart: ((Error) -> Void)?
    /// AVKit's restore completion MUST be answered exactly once; forwarded to the session coordinator.
    var onRestoreRequested: ((@escaping (Bool) -> Void) -> Void)?
    var onDidStop: (() -> Void)?

    var isActive: Bool { controller?.isPictureInPictureActive ?? false }
    /// Sodalite#175 diagnostics: whether a PiP controller and its source layer still hold a player.
    var diagnosticFacts: String {
        "\(controller == nil ? "none" : (isActive ? "active" : "armed"))/layer=\(sourceView.playerLayer.player == nil ? "nil" : "set")"
    }
    var isPossible: Bool { controller?.isPictureInPicturePossible ?? false }

    /// (Re)binds the source layer to the engine's current AVPlayer; nil unbinds (SW path / teardown).
    /// Rebinding on the SAME controller keeps an active PiP window across engine reloads (audio switch,
    /// next episode); whether the window survives the player swap is a device-verify item.
    func bind(player: AVPlayer?) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        // A bound SW source owns the controller; the native sink's nil events must not clobber it.
        if boundSoftwareSource != nil, player == nil { return }
        guard let player else {
            // An engine reload publishes a nil gap (stopInternal) before the fresh player arrives; tearing
            // anything down here would close an open PiP window mid next-episode/audio-switch. While the
            // window is up, keep the controller AND the layer's old (stopped) player until the fresh bind
            // swaps it; a source layer without a player is a system reason to close the window.
            if !isActive {
                sourceView.playerLayer.player = nil
                possibleObservation?.invalidate()
                possibleObservation = nil
                controller = nil
                onPossibleChanged?(false)
            }
            return
        }
        sourceView.playerLayer.player = player
        #if os(iOS)
        if isOnlyWindow, let existing = controller, existing.contentSource?.sampleBufferDisplayLayer != nil {
            if existing.isPictureInPictureActive {
                LogTap.shared.note("[PiP] contentSource swap software -> native")
                existing.contentSource = .init(playerLayer: sourceView.playerLayer)
            } else {
                dropController()
            }
        }
        #endif
        guard controller == nil else { return }
        guard let pip = AVPictureInPictureController(playerLayer: sourceView.playerLayer) else {
            LogTap.shared.note("[PiP] controller init failed (layer rejected)")
            return
        }
        pip.delegate = self
        #if os(iOS)
        pip.canStartPictureInPictureAutomaticallyFromInline = isOnlyWindow && startsByItself
        #endif
        controller = pip
        possibleObservation = pip.observe(\.isPictureInPicturePossible, options: [.new, .initial]) { [weak self] pip, _ in
            let possible = pip.isPictureInPicturePossible
            LogTap.shared.note("[PiP] possible=\(possible)")
            Task { @MainActor [weak self] in self?.onPossibleChanged?(possible) }
        }
    }

    /// (Re)binds the sample-buffer ContentSource for the software path; nil unbinds. Mirrors
    /// bind(player:): the controller survives only while its window is open, and a fresh source
    /// rebuilds it. On iOS the controller also arms auto-PiP on swipe-home (AVKit parity).
    func bind(softwareSource: SoftwarePiPSource?) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        guard let source = softwareSource else {
            // Only tear down a SOFTWARE binding: every stopInternal publishes softwarePiPSource = nil
            // (native sessions included), and that event must not clobber a fresh playerLayer controller.
            guard boundSoftwareSource != nil else { return }
            boundSoftwareSource = nil
            if !isActive {
                possibleObservation?.invalidate()
                possibleObservation = nil
                controller = nil
                onPossibleChanged?(false)
            }
            return
        }
        boundSoftwareSource = source
        // Phase B: an active window survives a next-episode reload by swapping the ContentSource to
        // the fresh layer on the SAME controller (the SW reload rebuilds renderer+layer, so the bound
        // layer identity changes mid-window). Inactive controllers keep today's rebuild-on-nil flow.
        #if os(iOS)
        if isOnlyWindow, let existing = controller, !existing.isPictureInPictureActive,
           existing.contentSource?.sampleBufferDisplayLayer !== source.layer {
            dropController()
        }
        // The native title before this one must not stay on top of the software picture.
        defer { if isOnlyWindow { sourceView.playerLayer.player = nil } }
        #endif
        if let existing = controller {
            if existing.isPictureInPictureActive,
               existing.contentSource?.sampleBufferDisplayLayer !== source.layer {
                LogTap.shared.note("[PiP] sw contentSource swap (advance)")
                existing.contentSource = AVPictureInPictureController.ContentSource(
                    sampleBufferDisplayLayer: source.layer,
                    playbackDelegate: self
                )
            }
            return
        }
        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: source.layer,
            playbackDelegate: self
        )
        let pip = AVPictureInPictureController(contentSource: contentSource)
        pip.delegate = self
        #if os(iOS)
        pip.canStartPictureInPictureAutomaticallyFromInline = startsByItself
        #endif
        controller = pip
        possibleObservation = pip.observe(\.isPictureInPicturePossible, options: [.new, .initial]) { [weak self] pip, _ in
            let possible = pip.isPictureInPicturePossible
            LogTap.shared.note("[PiP] sw possible=\(possible)")
            Task { @MainActor [weak self] in self?.onPossibleChanged?(possible) }
        }
    }

    #if os(iOS)
    private func dropController() {
        possibleObservation?.invalidate()
        possibleObservation = nil
        controller = nil
    }
    #endif

    #if os(iOS)
    /// AVKit asks a software picture once whether it is paused and keeps the answer until told otherwise.
    /// Without this a paused video still opens a window on the way out of the app.
    func playbackStateChanged() {
        guard isOnlyWindow, boundSoftwareSource != nil else { return }
        controller?.invalidatePlaybackState()
    }
    #endif

    func start() { controller?.startPictureInPicture() }
    func stop() { controller?.stopPictureInPicture() }

    func setVideoGravity(_ gravity: AVLayerVideoGravity) {
        sourceView.playerLayer.videoGravity = gravity
    }
}

// @preconcurrency: AVKit delivers these on the main thread; the MainActor-isolated methods keep willStart
// synchronous so pipActive is set BEFORE the handoff dismiss runs (same ordering contract as the iOS
// AVKit delegate), and the restore completion crosses without a Sendable fight.
extension PlayerPiPController: @preconcurrency AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        LogTap.shared.note("[PiP] willStart")
        onWillStart?()
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        LogTap.shared.note("[PiP] didStart")
        onDidStart?()
    }

    func pictureInPictureController(
        _ c: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        LogTap.shared.note("[PiP] failedToStart: \(error.localizedDescription)")
        onFailedToStart?(error)
    }

    func pictureInPictureController(
        _ c: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        LogTap.shared.note("[PiP] restore requested")
        onRestoreRequested?(completionHandler)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        LogTap.shared.note("[PiP] didStop")
        onDidStop?()
    }
}

// Thin proxy onto the engine's SoftwarePiPSource; @preconcurrency for the same main-thread
// delivery contract as the window delegate above.
extension PlayerPiPController: @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
        boundSoftwareSource?.setPlaying(playing)
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        boundSoftwareSource?.timeRange() ?? CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool {
        boundSoftwareSource?.isPaused ?? true
    }

    func pictureInPictureController(
        _ c: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    func pictureInPictureController(
        _ c: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        boundSoftwareSource?.skip(by: skipInterval.seconds)
        completionHandler()
    }
}

/// A press on the lock screen or in Control Center, for video on iPhone (`PlayerNowPlaying`).
enum PiPRemoteCommand: Equatable, Sendable {
    case play, pause, toggle, skip(Double), move(to: Double)

    /// Nil for a press that moves nothing.
    func seekTarget(position: Double, duration: Double) -> Double? {
        let target: Double
        switch self {
        case .skip(let seconds): target = position + seconds
        case .move(let wanted): target = wanted
        case .play, .pause, .toggle: return nil
        }
        guard target.isFinite else { return nil }
        return duration > 0 ? min(max(0, target), duration) : max(0, target)
    }

    /// The system counts on from the last position it was given. True once the picture is somewhere else.
    static func positionJumped(published: Double, rate: Double, secondsSince: Double, now: Double) -> Bool {
        abs(now - (published + rate * max(0, secondsSince))) > 1.5
    }
}

#if os(iOS)
/// The lock screen and Control Center for native video on iPhone, full screen and in the app's own window.
/// AVKit publishes them only for a player it holds, and in the window it holds none, so its part is off
/// for the whole title (`updatesNowPlayingInfoCenter`) and this fills the card through the shared centers.
/// A `MPNowPlayingSession` of our own does not work, the system shows no card for it. Software video
/// needs none of this, the engine publishes it.
@MainActor
final class PlayerNowPlaying {
    static let skipInterval: Double = 10

    private let engine: AetherEngine
    private var isAttached = false
    private var subscriptions: Set<AnyCancellable> = []
    private var targets: [(command: MPRemoteCommand, token: Any)] = []
    private var published: (elapsed: Double, rate: Double, at: TimeInterval)?

    /// Title, second line and cover. Position and speed are added here.
    var info: [String: Any] = [:] {
        didSet { publish() }
    }

    init(engine: AetherEngine) { self.engine = engine }

    func attach() {
        guard !isAttached else { return publish() }
        isAttached = true
        bindCommands()
        // On the next turn: a published value arrives before the engine itself holds it.
        engine.$state.map { _ in () }
            .merge(with: engine.$duration.map { _ in () }, engine.$isBuffering.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.publish() }
            .store(in: &subscriptions)
        engine.clock.$currentTime
            .sink { [weak self] time in self?.follow(time) }
            .store(in: &subscriptions)
        publish()
    }

    /// The title is over. `clearsCard` false leaves it to the engine, which has already
    /// published the software video that follows.
    func detach(clearsCard: Bool = true) {
        guard isAttached else { return }
        isAttached = false
        subscriptions.removeAll()
        for (command, token) in targets { command.removeTarget(token) }
        targets.removeAll()
        published = nil
        if clearsCard { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
        LogTap.shared.note("[NowPlaying] own card ended")
    }

    private func publish() {
        guard isAttached else { return }
        let elapsed = engine.currentTime
        let speed = Double(engine.currentAVPlayer?.rate ?? 0)
        let rate = engine.state == .playing && !engine.isBuffering ? (speed > 0 ? speed : 1) : 0
        var card = info
        card[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        card[MPNowPlayingInfoPropertyPlaybackRate] = rate
        card[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
        if engine.duration > 0 { card[MPMediaItemPropertyPlaybackDuration] = engine.duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = card
        published = (elapsed, rate, ProcessInfo.processInfo.systemUptime)
    }

    private func follow(_ time: Double) {
        guard let published, PiPRemoteCommand.positionJumped(
            published: published.elapsed, rate: published.rate,
            secondsSince: ProcessInfo.processInfo.systemUptime - published.at, now: time) else { return }
        Task { @MainActor [weak self] in self?.publish() }
    }

    private func bindCommands() {
        let center = MPRemoteCommandCenter.shared()
        let interval = Self.skipInterval
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: interval)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: interval)]
        bind(center.playCommand) { _ in .play }
        bind(center.pauseCommand) { _ in .pause }
        bind(center.togglePlayPauseCommand) { _ in .toggle }
        bind(center.skipForwardCommand) { .skip(($0 as? MPSkipIntervalCommandEvent)?.interval ?? interval) }
        bind(center.skipBackwardCommand) { .skip(-(($0 as? MPSkipIntervalCommandEvent)?.interval ?? interval)) }
        bind(center.changePlaybackPositionCommand) {
            ($0 as? MPChangePlaybackPositionCommandEvent).map { .move(to: $0.positionTime) }
        }
    }

    private func bind(
        _ command: MPRemoteCommand, _ read: @escaping @Sendable (MPRemoteCommandEvent) -> PiPRemoteCommand?
    ) {
        command.isEnabled = true
        // @Sendable: MediaPlayer does not promise the main thread.
        let token = command.addTarget { @Sendable [weak self] event in
            guard let action = read(event) else { return .commandFailed }
            Task { @MainActor in self?.perform(action) }
            return .success
        }
        targets.append((command, token))
    }

    private func perform(_ command: PiPRemoteCommand) {
        guard isAttached else { return }
        LogTap.shared.note("[NowPlaying] own command \(command)")
        switch command {
        case .play:
            resume()
        case .pause:
            engine.pause()
        case .toggle:
            if engine.state == .paused { resume() } else { engine.togglePlayPause() }
        case .skip, .move:
            guard let target = command.seekTarget(position: engine.currentTime, duration: engine.duration)
            else { return }
            Task { [weak self, engine] in
                await engine.seek(to: target)
                self?.publish()
            }
        }
    }

    /// The system may have switched the sound off during a long pause.
    private func resume() {
        do { try AVAudioSession.sharedInstance().setActive(true) } catch {
            LogTap.shared.note("[NowPlaying] own audio session: \(error.localizedDescription)")
        }
        engine.play()
    }
}
#endif
#endif
