#if !os(macOS)
// Player chrome for the UIKit host: it is display-only by construction, because
// PlayerHostController owns every press and moves a cursor through it. macOS has its own
// transport, whose controls handle their own clicks (Platforms/macOS/MacPlayerScreen.swift).
import SwiftUI
import AetherEngine
import AVFoundation
import AVKit
import Combine

// MARK: - Player View Controller

/// Full-screen video player that handles ALL Siri Remote input.
///
/// `showsPlaybackControls = true` is REQUIRED on tvOS to activate AVKit's internal Now Playing
/// session + AirPods detection + Atmos sync; all visible chrome is suppressed but the transport bar
/// flag stays ON so AVKit routes iPhone Control Center skip events into our delegate and keeps its
/// play/pause handler live (engine reconciles `state` from `timeControlStatus`, else rapid presses
/// get swallowed). Now Playing surfaces via AVKit reading `AVPlayerItem.externalMetadata`.
/// Failed alternatives: `showsPlaybackControls = false` killed the auto-session (c22b295); explicit
/// `MPNowPlayingSession(players:)` conflicted with AVKit's (CoreMediaErrorDomain -16046, d30bace);
/// manual `MPNowPlayingInfoCenter` writes tripped `_dispatch_assert_queue_fail`.
/// Presented via UIKit `present(_:animated:)` NOT SwiftUI fullScreenCover, which would steal Menu.
@MainActor
final class PlayerHostController: AVPlayerViewController {
    /// `internal` (not `private`) so cross-file extensions (PlayerHostController+SkipDelegate) can reach it.
    let viewModel: PlayerViewModel
    /// The whole theme, not just its tint: a UIHostingController mounted from UIKit starts from a
    /// blank environment, so `\.appearanceTheme` has to be put back by hand below.
    private let theme: ResolvedAppearanceTheme
    private let onDismiss: () -> Void
    let mode: PlayerPresentationMode
    /// Sodalite#175: the multiview coordinator takes the view model; set when Live TV hands this one over.
    /// Returns whether the coordinator took it; if not, this player carries on as it was.
    var onEnterMultiview: ((PlayerViewModel) -> Bool)?

    private var hasLaunched = false
    /// Set by handOffToMultiview so the dismiss that follows leaves the view model playing.
    private var handingOff = false
    /// An off-screen controller whose view model plays on elsewhere: its engine sinks must not take the surface back.
    private var detached = false
    /// Sodalite#175 diagnostics, see PlayerHostDiagnostics.
    nonisolated let diagnosticID: String
    private var playerBoundAt: Date?

    #if os(iOS)
    /// Orientation-session identity. The exit is terminal for it, so a lifecycle callback that still
    /// reaches this controller while it is going away cannot re-engage the landscape lock (Sodalite#54).
    /// A return from the picture in picture window starts a new one.
    private(set) var orientationSession = PlayerOrientation.newSession()

    /// Hardware-keyboard transport for iPad (AetherEngine #367); the handlers live in
    /// PlayerHostController+Keyboard. tvOS is excluded on purpose: there a UIPress is the Siri Remote
    /// and the gesture recognizers above already own it.
    var keyboardTransport = KeyboardTransportState()
    /// Pending tap-versus-hold decision for the arrow key currently down.
    var keyboardHoldTask: Task<Void, Never>?
    #endif

    /// Engine render surface, mounted into `contentOverlayView` only for the SW (dav1d) backend; the native path renders off `self.player`'s own AVPlayerLayer.
    private let aetherView = AetherPlayerView()
    /// AetherEngine#711 follow-up: where the engine holds the picture across the item swap of an audio
    /// switch. The native path renders through AVKit here, not through `aetherView`, so the engine
    /// needs a surface of its own above the video; top of `contentOverlayView`, under our overlay.
    private let stillView = AetherStillView()
    private var aetherViewMounted = false

    #if os(tvOS) || os(iOS)
    /// Host-built PiP: the native path on tvOS (AVKit's button there is unreachable behind our suppressed
    /// chrome), everything on iPhone, and the SW path only on iPad and for live TV, where AVKit's own PiP
    /// covers the native path.
    let pipController = PlayerPiPController()
    #endif

    /// Whether the window for native video is `pipController`'s, with AVKit's own switched off.
    #if os(tvOS)
    private let usesOwnPiP = true
    #else
    private let usesOwnPiP: Bool
    /// The next window was asked for with the button, not started by leaving the app.
    private var pipRequestedByButton = false
    private lazy var ownNowPlaying = PlayerNowPlaying(engine: viewModel.player)
    #endif

    /// Our recognizers, so suppressAVKitGestures can disable AVKit's own (arrow→10s skip, select→toggle, pan→scrub) which otherwise fire silently and eat presses before our handlers.
    private var ourGestureRecognizers: [UIGestureRecognizer] = []
    #if os(tvOS)
    /// Remote silence before the press being handled; see `LiveZapInput.wakeIdle`.
    private var remoteIdleBeforePress: TimeInterval = 0
    private let nextUpStage = NextUpStage()
    #endif

    #if os(tvOS)
    /// Sodalite#115: where on the 1st-generation remote's glass surface the click landed. UIKit reports
    /// every click as a plain `.select` regardless of thumb position, so the edge click that the button
    /// remote spells as a left/right press has no other source.
    private let remoteSurface = SiriRemoteSurfaceTracker()
    #endif

    /// Weak ref to our overlay's hosting view so suppressAVKitChrome's class-name heuristic skips it (it sits among AVKit's chrome views).
    private(set) weak var overlayHostingView: UIView?
    #if os(iOS)
    /// AVKit's own frames from before the picture moved above an iPhone Duo's fold, put back when it
    /// unfolds (`PlayerHostController+Fold`). Empty whenever the player is not split.
    var foldSavedFrames: [ObjectIdentifier: (frame: CGRect, filledScreen: Bool)] = [:]
    #endif

    /// Engine `$currentAVPlayer` (fires on every internal reload, e.g. selectAudioTrack rebuilds NativeAVPlayerHost; sink rebinds `.player`) + `$playbackBackend` (mounts aetherView for SW path).
    private var engineSubscriptions: Set<AnyCancellable> = []

    /// Diagnostic KVO on the AVPlayerLayer AVKit actually renders with; the engine's NativeAVPlayerHost.playerLayer is detached on the native path, so only THIS layer's first-frame readiness is authoritative for the audio-before-video gap.
    private var avkitLayerObservation: NSKeyValueObservation?
    /// 1 Hz startup sampler for the audio-before-video diagnosis: isReadyForDisplay can be true seconds before audio yet show black (readiness != composition), so it also logs layer identity (AVKit may swap layers on rebind), videoRect, and clock for 30s.
    private var avkitLayerSampler: Task<Void, Never>?

    /// True only between `didEnterBackground` and the next `didBecomeActive`; the app switcher (double Home) fires only willResignActive, so this stays false and we skip the reload-and-pause routine for it.
    private var wasFullyBackgrounded = false
    private var backgroundedAt: Date?
    private var backgroundPlayhead: Double = 0
    private var backgroundWasPlaying = false
    /// Sodalite#147: the pending server-side release of a live session that is on its way into
    /// suspension, and the assertion that keeps the app running long enough to send it.
    private var liveSuspensionRelease: Task<Void, Never>?
    private var liveSuspensionAssertion: UIBackgroundTaskIdentifier = .invalid
    private var liveSuspensionToken = UUID()
    private var shelfRefreshAssertion: UIBackgroundTaskIdentifier = .invalid
    /// Set synchronously by the AVKit PiP delegate (willStart) BEFORE PiP dismisses this VC, so
    /// viewWillDisappear can tell a PiP handoff from a real dismiss and not stopPlayback (which would
    /// idle the engine and immediately close PiP). nonisolated(unsafe): written from the nonisolated
    /// delegate + read on MainActor, both on the main thread in practice (iOS only).
    nonisolated(unsafe) var pipActive = false

    /// Sodalite#34: true while AVPlayer pushes video to an external screen (a wired HDMI adapter via
    /// usesExternalPlaybackWhileExternalScreenIsActive, or an AirPlay receiver). Set from the
    /// isExternalPlaybackActive KVO, combined with pipActive to decide native-subtitle rendering.
    private var externalPlaybackActive = false
    /// Applied state of the native WebVTT rendering switch, so syncNativeSubtitleRendering only calls the VM on a
    /// real transition of the combined "video left the app's view hierarchy" state (PiP or external playback).
    private var nativeSubtitleRenderingApplied = false
    #if os(iOS)
    /// Keeps the system's caption box off the picture while our own overlay draws the subtitles.
    private lazy var systemCaptionGuard = SystemCaptionGuard { [weak self] in await self?.switchOffSystemCaptions() }
    private var systemCaptionObservation: AnyCancellable?
    /// KVO on the AVPlayer's isExternalPlaybackActive (Sodalite#34); like PiP, external playback moves the video
    /// off-screen where the on-frame subtitle overlay can't draw, so it drives the same native-rendering switch.
    private var externalPlaybackObservation: NSKeyValueObservation?
    /// Sodalite#98: draws subtitles on a wired external screen when native renditions do not reach it.
    private let externalSubtitleWindow = ExternalSubtitleWindowController()
    /// UIScene connect/disconnect observer tokens, registered once per player bind (idempotent).
    private var externalScreenObservers: [NSObjectProtocol] = []
    /// Sodalite#189: the software path's picture on a wired external screen.
    private let externalSoftwareVideo = ExternalSoftwareVideoWindowController()
    private let externalDisplayAccessory = ExternalDisplaySceneAccessory()
    #endif

    init(
        viewModel: PlayerViewModel,
        theme: ResolvedAppearanceTheme,
        mode: PlayerPresentationMode = .standalone,
        onDismiss: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.theme = theme
        self.mode = mode
        self.onDismiss = onDismiss
        self.diagnosticID = PlayerHostDiagnostics.makeID()
        #if os(iOS)
        self.usesOwnPiP = mode.usesOwnPictureInPicture(
            isTouch: PhoneLayout.isOn, isLive: viewModel.isLiveSession)
        #endif
        super.init(nibName: nil, bundle: nil)
        PlayerHostDiagnostics.register(self)
        LogTap.shared.note("[NowPlaying] host \(diagnosticID) created mode=\(mode)")
    }

    deinit {
        LogTap.shared.note("[NowPlaying] host \(diagnosticID) deinit")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        #if os(tvOS)
        viewModel.offersMultiview = offersMultiview
        viewModel.multiviewReturnsToGrid = mode.returnsToMultiview
        viewModel.onMultiviewRequested = { [weak self] in
            guard let self else { return }
            if self.mode.returnsToMultiview { self.dismissPlayer() } else { self.handOffToMultiview() }
        }
        #endif

        #if os(iOS)
        // AetherEngine#1070: a screen mirror carries the software path's picture to the receiver, so the
        // engine must not report it as staying on the device. A recording reads as captured too, and there
        // is no telling the two apart here; a hint hidden by mistake is the cheaper error.
        viewModel.player.setScreenMirrored(traitCollection.sceneCaptureState == .active)
        registerForTraitChanges([UITraitSceneCaptureState.self]) { (self: Self, _: UITraitCollection) in
            self.viewModel.player.setScreenMirrored(self.traitCollection.sceneCaptureState == .active)
        }
        #endif

        // REQUIRED on tvOS for AVKit's Now Playing session + AirPods + Atmos sync; visible chrome is suppressed separately.
        showsPlaybackControls = true
        // Kept ON so AVKit dispatches iPhone Control Center 10s skip events into our delegate (timeToSeekAfterUserNavigatedFrom / skipToNextItem); without it the press lands nowhere. Our overlay covers the visible bar.
        #if os(tvOS)
        playbackControlsIncludeTransportBar = true
        playbackControlsIncludeInfoViews = false
        #endif
        // Engine is sole display-criteria writer (LoadOptions.suppressDisplayCriteria = false in PlayerViewModel); AVKit-auto would race the engine pre-flight apply() + waitForSwitch, and on tvOS 26.5+ the HLS variant validator rejects items at playlist-parse if no criteria are active for the master's VIDEO-RANGE (item.failed -11868). Tech Talk 503: criteria first, THEN AVPlayerItem. Don't flip to true without also flipping suppressDisplayCriteria, or dual writers bring back late re-negotiate (DrHurt Build 170).
        #if os(tvOS)
        appliesPreferredDisplayCriteriaAutomatically = false
        contextualActions = []
        #endif
        // Live TV uses AVKit-native PiP backed by the engine's background keepalive (AetherEngine
        // backgroundPlaybackEnabled + pictureInPictureActive): allowsPictureInPicturePlayback keeps the
        // player alive across backgrounding, canStartPictureInPictureAutomaticallyFromInline triggers PiP
        // on swipe-Home. A title on iPhone and iPad uses `pipController` for the button and for leaving the app, and
        // AVKit's stays off: two armed controllers were what broke the first attempt (ae327072).
        #if os(iOS)
        allowsPictureInPicturePlayback = mode.offersPictureInPicture && !usesOwnPiP
        let startsPiP = !PhoneLayout.isOn || viewModel.preferences.startsPictureInPicture
        canStartPictureInPictureAutomaticallyFromInline = mode.offersPictureInPicture && !usesOwnPiP && startsPiP
        pipController.startsByItself = startsPiP
        pipController.isOnlyWindow = usesOwnPiP
        // One publisher from start to finish: handing the card over at every window left it empty.
        updatesNowPlayingInfoCenter = !usesOwnPiP
        // Sodalite#189: unlike the per-player observers below, the software path binds no AVPlayer.
        for name in [UIScene.willConnectNotification, UIScene.didDisconnectNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(externalSceneDidChange(_:)), name: name, object: nil)
        }
        #else
        allowsPictureInPicturePlayback = false
        #endif

        // .skipItem routes AVKit skip events to delegate skipToNextItem/skipToPreviousItem instead of the default 10s seek (a no-op without track listings).
        #if os(tvOS)
        skippingBehavior = .skipItem
        #endif
        delegate = self

        if usesOwnPiP, let overlay = contentOverlayView {
            pipController.sourceView.frame = overlay.bounds
            pipController.sourceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.addSubview(pipController.sourceView)
        }
        if let overlay = contentOverlayView {
            stillView.frame = overlay.bounds
            stillView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.addSubview(stillView)
            viewModel.player.bindStillView(stillView)
        }

        // The nil case is load-bearing: the SW (dav1d/VP9) path never sets currentAVPlayer, so without `self.player = nil` AVKit keeps the old item-less player and renders its own spinner over our frames ("AV1 plays but loading never goes away").
        let engine = viewModel.player
        #if os(iOS)
        watchSystemCaptions()
        #endif
        engine.$currentAVPlayer
            .receive(on: DispatchQueue.main)
            .sink { [weak self] avPlayer in
                guard let self, !self.detached else { return }
                LogTap.shared.note("[NowPlaying] vc_rebind player=\(avPlayer == nil ? "nil" : "set") items=\(avPlayer?.currentItem?.externalMetadata.count ?? -1) host=\(self.diagnosticID)")
                if avPlayer != nil, self.playerBoundAt == nil { self.playerBoundAt = Date() }
                if let avPlayer {
                    // AirPlay enabled: the engine serves the loopback HLS over the LAN WiFi IP while external
                    // playback is active (AetherEngine #86), so the receiver reaches the engine-processed stream
                    // (DV/Atmos/subtitles preserved). Local playback stays on 127.0.0.1.
                    avPlayer.allowsExternalPlayback = true
                    // iOS wired HDMI (Sodalite#34): while a mirrored external screen is active AVPlayer stays in the
                    // small mirror window unless this is set, so the video renders in "Mirror Mode" instead of filling
                    // the TV. Setting it makes AVPlayer switch to external playback (full-screen out) on connect. This
                    // also flips isExternalPlaybackActive, but the engine tells a wired HDMI route from AirPlay and
                    // skips the #86 reload for it, so loopback and the DV/HDR master playlist stay in place.
                    #if os(iOS)
                    // Sodalite#98: not while the app itself owns the external screen, or the reload
                    // behind a next-episode/audio switch would take the display back mid-session.
                    if !self.externalSubtitleWindow.ownsExternalScreen {
                        avPlayer.usesExternalPlaybackWhileExternalScreenIsActive = true
                    }
                    self.externalSubtitleWindow.resetForNewPlayer()
                    #endif
                    #if os(iOS)
                    if self.usesOwnPiP { self.ownNowPlaying.attach() }
                    #endif
                    // While the video lives in the PiP window AVKit stays unbound (it pauses a bound
                    // player on app background); an engine reload mid-PiP (next episode, audio switch)
                    // must not re-bind it. pipDidEnd re-binds on restore.
                    if self.usesOwnPiP, self.pipActive {
                        self.keepEngineInPiP()
                        self.pipController.bind(player: avPlayer)
                        self.updatePiPAvailability()
                        return
                    }
                    self.player = avPlayer
                    // Each `self.player` assignment resets videoGravity to .resizeAspect, so re-apply the user's picture-mode after every rebind or an audio-switch reload silently drops fill mode.
                    self.applyVideoGravity(for: self.viewModel.pictureMode)
                    if self.usesOwnPiP {
                        self.pipController.bind(player: avPlayer)
                        self.updatePiPAvailability()
                    }
                    self.observeAVKitRenderLayer(for: avPlayer)
                    // Sodalite#65: textStyleRules are per ITEM, and every engine reload brings a new one, so
                    // the invisible styling has to be re-applied on each rebind. Without it the item is only
                    // styled when a subtitle pick happened to run, and anything that selects the rendition
                    // behind our back (iOS automatic captions) draws a caption box in fullscreen.
                    if !self.nativeSubtitleRenderingApplied {
                        self.viewModel.setNativeSubtitleRenditionVisible(false)
                    }
                    #if os(iOS)
                    self.observeExternalPlayback(for: avPlayer)
                    self.registerExternalScreenObservers()
                    #endif
                } else {
                    self.player = nil
                    if self.usesOwnPiP {
                        self.keepEngineInPiP()
                        self.pipController.bind(player: nil)
                        self.updatePiPAvailability()
                    }
                    self.avkitLayerObservation?.invalidate()
                    self.avkitLayerObservation = nil
                    self.avkitLayerSampler?.cancel()
                    self.avkitLayerSampler = nil
                    #if os(iOS)
                    self.externalPlaybackObservation?.invalidate()
                    self.externalPlaybackObservation = nil
                    self.externalPlaybackActive = false
                    self.syncNativeSubtitleRendering()
                    self.syncExternalPlaybackDestination()
                    self.externalSubtitleWindow.tearDown()
                    self.externalScreenObservers.forEach(NotificationCenter.default.removeObserver)
                    self.externalScreenObservers.removeAll()
                    #endif
                }
            }
            .store(in: &engineSubscriptions)

        // SW-PiP (Phase A): the software path's PiP source, the sample-buffer analog of the sink above.
        // iOS ONLY: tvOS AVKit never evaluates a sample-buffer ContentSource (isPictureInPicturePossible
        // stays false and the playback delegate is never called; framework limitation, device-verified
        // 2026-07-20 and documented in Apple Forums thread 706722 / jazzychad's PiPBugDemo), so tvOS
        // neither binds a dead controller nor shows a permanently dimmed button for SW titles.
        #if os(iOS)
        engine.$softwarePiPSource
            .receive(on: DispatchQueue.main)
            .sink { [weak self] source in
                guard let self else { return }
                LogTap.shared.note("[PiP] sw_source=\(source == nil ? "nil" : "set")")
                if self.usesOwnPiP { self.keepEngineInPiP() }
                // The engine publishes software video itself.
                if source != nil { self.ownNowPlaying.detach(clearsCard: false) }
                self.pipController.bind(softwareSource: source)
                if self.usesOwnPiP { self.updatePiPAvailability() }
            }
            .store(in: &engineSubscriptions)

        if usesOwnPiP {
            // On the next turn: a published value arrives before the engine itself holds it.
            engine.$state.map { _ in () }
                .merge(with: engine.$duration.map { _ in () })
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.pipController.playbackStateChanged() }
                .store(in: &engineSubscriptions)
        }
        #endif

        #if os(iOS)
        // Sodalite#98: a master-vs-media serving change means the engine rebuilt the item, so the window
        // has to be re-decided against the new player. The serving state itself is no longer an input
        // (see ExternalSubtitleWindowDecision). Set up once (not per player bind) so rebinds don't stack
        // duplicate subscriptions. Screen connect/disconnect observers are tied to the bound-player
        // lifecycle instead (registered on bind, removed on unbind, both here).
        engine.$nativeSubtitleRenditionsServed
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateExternalSubtitleWindow() }
            .store(in: &engineSubscriptions)
        #endif

        // Applied to AVPlayerViewController directly because AVKit's internal layer renders the native path; engine.videoGravity's layer is never mounted here.
        viewModel.onPictureModeChanged = { [weak self] mode in
            self?.applyVideoGravity(for: mode)
        }

        #if os(iOS)
        // Sodalite#98: turning subtitles on or off mid-playback flips one of the decision's inputs.
        viewModel.onSubtitleSelectionChanged = { [weak self] in self?.updateExternalSubtitleWindow() }
        #endif
        // Seed initial gravity: applyPictureMode may have fired before the callback was wired, else AVKit stays at default .resizeAspect.
        applyVideoGravity(for: viewModel.pictureMode)

        engine.$playbackBackend
            .receive(on: DispatchQueue.main)
            .sink { [weak self] backend in
                guard let self, !self.detached else { return }
                switch backend {
                case .software, .aether:
                    self.mountAetherViewIfNeeded()
                case .native, .none, .audio:
                    // .audio is the audio-only path: no video surface to mount.
                    self.unmountAetherViewIfNeeded()
                }
                #if os(iOS)
                self.updateExternalSoftwareVideo()
                #endif
            }
            .store(in: &engineSubscriptions)

        // End-of-content auto-dismiss: natural end-of-stream (state .idle after hasStartedPlaying, no next episode) leaves a black no-focus screen; route through dismissPlayer. Error paths take state .error (own overlay) and never reach here.
        viewModel.onPlaybackReachedEnd = { [weak self] in
            Task { @MainActor in
                self?.dismissPlayer()
            }
        }

        #if os(tvOS)
        viewModel.onPiPStartRequested = { [weak self] in self?.pipController.start() }
        // Availability (button visibility) comes from the player bind; this only tracks AVKit's possible
        // flag (button enabled/dimmed), which flickers during reloads.
        pipController.onPossibleChanged = { [weak self] possible in
            self?.viewModel.isPiPPossible = possible
        }
        pipController.onWillStart = { [weak self] in
            guard let self else { return }
            // Order matters: pipActive before the dismiss so viewWillDisappear skips stopPlayback (the
            // same handoff contract as the iOS AVKit delegate), engine flag before any backgrounding.
            self.pipActive = true
            self.viewModel.player.pictureInPictureActive = true
            self.syncNativeSubtitleRendering()
            PiPSessionCoordinator.shared.beginSession(player: self, viewModel: self.viewModel)
            self.viewModel.hideControls()
            // Same closure the normal exit uses: resets the launcher binding and dismisses this VC
            // (VOD tearDownPlayer / live host.dismiss); playback continues because pipActive is set.
            self.onDismiss()
            LogTap.shared.note("[PiP] handoff: after onDismiss presenting=\(self.presentingViewController != nil) beingDismissed=\(self.isBeingDismissed)")
            // The launcher holds this VC only weakly (and not at all after a coordinator re-present), so
            // the closure above may be a no-op; the handoff must never depend on it. Same fallback as
            // dismissPlayer.
            if self.presentingViewController != nil, !self.isBeingDismissed {
                LogTap.shared.note("[PiP] handoff: launcher path did not dismiss, self-dismissing")
                self.dismiss(animated: false)
            }
            // AVKit pauses a bound player on app background unless AVKit itself owns the PiP; ours is
            // host-built (allowsPictureInPicturePlayback stays false on tvOS), so unbind for the PiP
            // phase. The PiP window renders from our source layer, not from AVKit. Rebound in pipDidEnd.
            self.player = nil
        }
        pipController.onFailedToStart = { [weak self] _ in
            guard let self else { return }
            self.pipActive = false
            self.viewModel.player.pictureInPictureActive = false
            self.syncNativeSubtitleRendering()
        }
        pipController.onRestoreRequested = { completion in
            PiPSessionCoordinator.shared.restore(completion: completion)
        }
        pipController.onDidStop = {
            PiPSessionCoordinator.shared.handleDidStop()
        }
        viewModel.onPiPContentEnded = {
            PiPSessionCoordinator.shared.endActiveSession()
        }
        #endif

        #if os(iOS)
        if usesOwnPiP { wireOwnPiP() } else { wireSoftwareOnlyPiP() }
        #endif

        // Nothing of SodaliteApp's environment reaches a UIHostingController mounted from UIKit, so
        // both the tint and the theme are put back here, out of ONE value. The tint alone used to be,
        // which is how the transport bar's focused chip ended up system blue on a pink accent: it
        // reads `\.appearanceTheme`, and an unset environment key answers with its default rather
        // than with nothing.
        let tint = theme.palette.control.color
        #if os(iOS)
        let phoneTouches = viewModel.usesPhonePlayer ? PhonePlayerTouches(viewModel: viewModel) : nil
        #endif
        let overlay = PlayerOverlayView(
            viewModel: viewModel,
            onDismiss: { [weak self] in self?.dismissPlayer() },
            tintColor: tint
        )
            .tint(tint)
            .environment(\.appearanceTheme, theme)
            #if os(iOS)
            .environment(\.phoneTouches, phoneTouches)
            #endif
            .phoneLandscapeKeepsPhoneLayout()
        let hosting = UIHostingController(rootView: overlay)
        hosting.view.backgroundColor = .clear
        #if os(iOS)
        // iOS controls (buttons, scrubber) are SwiftUI-interactive; empty overlay regions pass touches
        // through to the host's screen gestures. tvOS stays display-only (the press machine drives input).
        hosting.view.isUserInteractionEnabled = true
        #else
        hosting.view.isUserInteractionEnabled = false
        #endif
        addChild(hosting)
        view.addSubview(hosting.view)
        hosting.view.frame = view.bounds
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hosting.didMove(toParent: self)
        overlayHostingView = hosting.view
        #if os(iOS)
        installFoldObservation()
        if let phoneTouches { hosting.view.addGestureRecognizer(phoneTouches) }
        observePhonePicture()
        observePhonePointer()
        #endif

        #if os(tvOS)
        // Siri Remote input. iOS touch transport is wired in Phase 3.
        // Short Select activates; held Select deletes the highlighted external subtitle (Feature #4). tap require(toFail:) hold so a quick click never deletes.
        let selectTap = addPressGesture(.select, action: #selector(selectTapped))
        let selectHold = addHoldGesture(.select, action: #selector(selectHeld(_:)))
        selectTap.require(toFail: selectHold)
        addPressGesture(.playPause, action: #selector(playPausePressed))
        addPressGesture(.menu, action: #selector(menuTapped))
        // left/right: short click = discrete skip, held = continuous spool (hold-to-seek). tap require(toFail:) hold so a quick click never spools.
        let leftTap = addPressGesture(.leftArrow, action: #selector(arrowTapped(_:)))
        let leftHold = addHoldGesture(.leftArrow, action: #selector(leftHeld(_:)))
        leftTap.require(toFail: leftHold)
        let rightTap = addPressGesture(.rightArrow, action: #selector(arrowTapped(_:)))
        let rightHold = addHoldGesture(.rightArrow, action: #selector(rightHeld(_:)))
        rightTap.require(toFail: rightHold)
        addPressGesture(.upArrow, action: #selector(arrowTapped(_:)))
        addPressGesture(.downArrow, action: #selector(arrowTapped(_:)))
        let down = PressDownGestureRecognizer(onDown: { [weak self] in self?.buttonWentDown($0) },
                                              onUp: { [weak self] in self?.stopRepeating() })
        view.addGestureRecognizer(down)
        ourGestureRecognizers.append(down)
        addPressGesture(.pageUp, action: #selector(pageUpPressed))
        addPressGesture(.pageDown, action: #selector(pageDownPressed))

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        view.addGestureRecognizer(pan)
        ourGestureRecognizers.append(pan)

        let rest = RestingTouchGestureRecognizer(onRest: { [weak self] in self?.surfaceRested() },
                                                 onTap: { [weak self] in
            // On a remote with a ring only the centre button brings the bar.
            guard let self, !self.remoteSurface.lastTouchWasOnRing else { return }
            self.surfaceTouched()
        })
        view.addGestureRecognizer(rest)
        ourGestureRecognizers.append(rest)

        remoteSurface.ringAccepts = { [weak self] in self?.ringSeeks ?? false }
        remoteSurface.onRing = { [weak self] in self?.ringChanged($0) }

        let activity = RemoteActivityGestureRecognizer { [weak self] idle in self?.remoteIdleBeforePress = idle }
        observeNextUp()
        view.addGestureRecognizer(activity)
        ourGestureRecognizers.append(activity)
        #else
        // iOS touch transport: screen gestures live in the SwiftUI overlay (PlayerGestureCatcher),
        // below the controls, so they coexist with the tappable widgets. Nothing to attach here.
        #endif

        // A multiview tile's session owns suspension and foreground retune for every tile.
        guard mode.observesAppLifecycle else { return }
        // Foreground reloads the pipeline at current position (VT + AVIO die in suspension).
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil
        )
        // didEnterBackground fires for a real background trip (Home/sleep), not the app switcher. Whether
        // the tvOS screensaver counts as one is exactly what Sodalite#149 turns on, hence the log lines below.
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
        // Sodalite#149: a screensaver that never reaches didEnterBackground leaves NO trace in the log at
        // all, so a report about one cannot be told apart from a truncated paste. This line is the trace.
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillResignActive),
            name: UIApplication.willResignActiveNotification, object: nil
        )
    }

    /// Apply picture-mode as videoGravity directly on this AVPlayerViewController, the surface AVKit renders the native path with (engine.nativeHost.playerLayer is unmounted here).
    func applyVideoGravity(for mode: PlaybackPreferences.PictureMode) {
        // Under a phone held upright the picture has a place of its own shape, so there is nothing to fill.
        let mode = viewModel.phoneLayout?.allowsFill == false ? .original : mode
        switch mode {
        case .original: self.videoGravity = .resizeAspect
        case .fill:     self.videoGravity = .resizeAspectFill
        }
        stillView.videoGravity = videoGravity
        // The PiP source layer covers AVKit's video; mismatched gravity would visibly double-expose.
        if usesOwnPiP { pipController.setVideoGravity(videoGravity) }
    }

    /// Mount aetherView in AVKit's contentOverlayView for the SW (dav1d) path. Idempotent. contentOverlayView sits between AVKit's player layer and chrome, so engine frames render above the empty player surface and below our overlay.
    private func mountAetherViewIfNeeded() {
        guard !aetherViewMounted else { return }
        let host = contentOverlayView ?? view!
        host.insertSubview(aetherView, at: 0)
        aetherView.frame = host.bounds
        aetherView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        viewModel.player.bind(view: aetherView)
        aetherViewMounted = true
        #if os(iOS)
        externalDisplayAccessory.setActive(true, on: self)
        #endif
    }

    private func unmountAetherViewIfNeeded() {
        #if os(iOS)
        if externalSoftwareVideo.isShowingVideo {
            externalSoftwareVideo.tearDown(engine: viewModel.player)
            syncExternalPlaybackDestination()
        }
        externalDisplayAccessory.setActive(false, on: self)
        #endif
        guard aetherViewMounted else { return }
        viewModel.player.unbind(view: aetherView)
        aetherView.removeFromSuperview()
        aetherViewMounted = false
    }

    /// Audio-before-video diagnostic: KVO `isReadyForDisplay` on the AVPlayerLayer bound to `avPlayer` (walked from the tree; AVKit creates it async after `self.player`, so retry). Diff against engine `timeControlStatus=playing` stamps = black-screen-with-audio window.
    /// Sodalite#34: the native WebVTT rendition is needed whenever the video leaves this VC's own view
    /// hierarchy, where the on-frame subtitle overlay can't draw: a PiP window (pipActive) or an external screen
    /// (externalPlaybackActive, wired HDMI adapter or AirPlay). Both sources funnel through here so deactivating
    /// one while the other is still active doesn't hand subtitles back to the invisible overlay; the overlay
    /// takes back over only once BOTH are inactive.
    func syncNativeSubtitleRendering() {
        let shouldRenderNatively = pipActive || externalPlaybackActive
        guard shouldRenderNatively != nativeSubtitleRenderingApplied else { return }
        nativeSubtitleRenderingApplied = shouldRenderNatively
        if shouldRenderNatively {
            viewModel.enterNativeSubtitleRendering()
        } else {
            viewModel.exitNativeSubtitleRendering()
            #if os(iOS)
            viewModel.setNativeSubtitleRenditionVisible(false)
            systemCaptionGuard.captionsMayHaveChanged()
            #endif
        }
    }

    #if os(iOS)
    private func watchSystemCaptions() {
        systemCaptionObservation = NotificationCenter.default
            .publisher(for: AVPlayerItem.mediaSelectionDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard let self, !self.detached, let item = note.object as? AVPlayerItem,
                      item === self.viewModel.player.currentAVPlayer?.currentItem else { return }
                self.systemCaptionGuard.captionsMayHaveChanged()
            }
    }

    /// The system draws the subtitles in picture in picture, on an external screen, and for a stream the
    /// server converts, where the app has none of its own to draw.
    private var systemDrawsSubtitles: Bool {
        pipActive || externalPlaybackActive || nativeSubtitleRenderingApplied
            || viewModel.nativeSubtitleRenderingActive
            || viewModel.player.currentAVPlayer?.isExternalPlaybackActive == true
            || viewModel.player.videoRoute == .remoteBypass
    }

    private func switchOffSystemCaptions() async {
        guard !detached, !systemDrawsSubtitles, let item = viewModel.player.currentAVPlayer?.currentItem,
              let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
              !detached, !systemDrawsSubtitles, item === viewModel.player.currentAVPlayer?.currentItem,
              let option = item.currentMediaSelection.selectedMediaOption(in: group) else { return }
        item.select(nil, in: group)
        LogTap.shared.note("[Subtitles] system captions switched off, our own overlay draws them")
        // The engine no longer reports the request here, and muted playback still counts on it.
        viewModel.handleSystemCaptionRequest(SystemCaptionRequest(language: option.extendedLanguageTag))
    }
    #endif

    /// Button visibility: native player only on tvOS, which never evaluates a sample-buffer ContentSource
    /// (framework limitation, see the softwarePiPSource sink comment), so SW titles get no button there;
    /// SW-PiP is iOS-only until the OS closes that gap.
    private func updatePiPAvailability() {
        #if os(iOS)
        let hasPicture = viewModel.player.currentAVPlayer != nil || viewModel.player.softwarePiPSource != nil
        #else
        let hasPicture = viewModel.player.currentAVPlayer != nil
        #endif
        viewModel.isPiPAvailable = mode.offersPictureInPicture
            && AVPictureInPictureController.isPictureInPictureSupported()
            && hasPicture
        if !viewModel.isPiPAvailable { viewModel.isPiPPossible = false }
        #if os(iOS)
        // A title that starts inside the window leaves AVKit's own flag as it was, so nothing would report
        // it again after the gap between two titles cleared ours.
        if usesOwnPiP, viewModel.isPiPAvailable { viewModel.isPiPPossible = pipController.isPossible }
        #endif
    }

    /// Ending a software session clears the engine's flag, also when the next episode follows in the same
    /// window; without it the engine would treat the backgrounded app as showing nothing.
    private func keepEngineInPiP() {
        #if os(iOS)
        if pipActive, !viewModel.player.pictureInPictureActive { viewModel.player.pictureInPictureActive = true }
        #endif
    }

    /// Coordinator callback when the PiP window ends (restore or close): clear the handoff flags, re-bind
    /// AVKit (unbound during PiP, see the handoff), and hand subtitles back to the on-frame overlay.
    func pipDidEnd() {
        pipActive = false
        viewModel.player.pictureInPictureActive = false
        if let avPlayer = viewModel.player.currentAVPlayer, player !== avPlayer {
            player = avPlayer
            // Each `self.player` assignment resets videoGravity to .resizeAspect.
            applyVideoGravity(for: viewModel.pictureMode)
            #if os(iOS)
            // Skipped for a player that arrived while the window was up.
            observeAVKitRenderLayer(for: avPlayer)
            observeExternalPlayback(for: avPlayer)
            registerExternalScreenObservers()
            #endif
        }
        #if os(iOS)
        // An episode that started inside the window switched the renditions on past our own flag.
        if !externalPlaybackActive, viewModel.nativeSubtitleRenderingActive { nativeSubtitleRenderingApplied = true }
        #endif
        syncNativeSubtitleRendering()
    }

    #if os(iOS)
    private func wireSoftwareOnlyPiP() {
        // iOS SW-PiP: AVKit parity. The VC stays presented (no handoff, no coordinator); the flags
        // feed the engine keepalive and the pause-safety exactly like the AVKit delegate does for
        // the native path. Restore is inline, answer AVKit immediately.
        pipController.onWillStart = { [weak self] in
            guard let self else { return }
            self.pipActive = true
            self.viewModel.player.pictureInPictureActive = true
        }
        pipController.onRestoreRequested = { completion in completion(true) }
        pipController.onFailedToStart = { [weak self] _ in
            guard let self else { return }
            self.pipActive = false
            self.viewModel.player.pictureInPictureActive = false
        }
        pipController.onDidStop = { [weak self] in
            guard let self else { return }
            self.pipActive = false
            self.viewModel.player.pictureInPictureActive = false
        }
    }

    /// The window is gone and its page left long ago: let go of everything before playback stops.
    func letGoAfterPiP() {
        pipActive = false
        viewModel.player.pictureInPictureActive = false
        unbindForDismissal(path: "pip", stops: true)
        #if os(iOS)
        viewModel.stopVolumeObservation()
        #endif
        externalPlaybackObservation?.invalidate()
        externalPlaybackObservation = nil
        externalScreenObservers.forEach(NotificationCenter.default.removeObserver)
        externalScreenObservers.removeAll()
        externalSubtitleWindow.tearDown()
    }

    /// iPhone: one window for the button and for leaving the app. With the button the page goes away and
    /// the coordinator keeps this controller; on the way out of the app it stays, ready to come back to.
    private func wireOwnPiP() {
        ownNowPlaying.info = viewModel.ownNowPlayingInfo
        viewModel.onOwnNowPlayingChanged = { [weak self] info in self?.ownNowPlaying.info = info }
        viewModel.onPiPStartRequested = { [weak self] in
            self?.pipRequestedByButton = true
            self?.pipController.start()
        }
        pipController.onPossibleChanged = { [weak self] possible in
            self?.viewModel.isPiPPossible = possible
        }
        pipController.onWillStart = { [weak self] in
            guard let self else { return }
            // The app is still active for the button and already on its way out for the other start.
            let byButton = self.pipRequestedByButton && UIApplication.shared.applicationState == .active
            self.pipRequestedByButton = false
            LogTap.shared.note("[PiP] own window, \(byButton ? "button" : "leaving the app")")
            // Before the dismiss, so viewWillDisappear leaves playback running.
            self.pipActive = true
            self.viewModel.player.pictureInPictureActive = true
            self.viewModel.hideControls()
            if byButton {
                PiPSessionCoordinator.shared.beginSession(player: self, viewModel: self.viewModel)
                self.stepAsideForPiP()
            } else {
                PiPSessionCoordinator.shared.beginInlineSession(player: self, viewModel: self.viewModel)
            }
            // AVKit pauses a player it holds once the app is in the background, and this window is not
            // its own. Bound again in pipDidEnd.
            self.player = nil
        }
        pipController.onDidStart = { [weak self] in
            guard let self, PiPSessionCoordinator.shared.owns(self) else { return }
            // Now, not at willStart: the early switch pulled sound and picture apart (#32). Software video
            // has its subtitles drawn into the frames by the engine.
            if self.viewModel.player.currentAVPlayer != nil { self.syncNativeSubtitleRendering() }
            PiPSessionCoordinator.shared.handleDidStart()
        }
        pipController.onFailedToStart = { [weak self] _ in
            guard let self else { return }
            self.pipRequestedByButton = false
            guard PiPSessionCoordinator.shared.owns(self) else { return }
            PiPSessionCoordinator.shared.handleStartFailed()
        }
        pipController.onRestoreRequested = { [weak self] completion in
            // A window closed for another title asks as well, and AVKit waits for its answer.
            guard let self, PiPSessionCoordinator.shared.owns(self) else { return completion(false) }
            PiPSessionCoordinator.shared.restore(completion: completion)
        }
        pipController.onDidStop = { [weak self] in
            guard let self, PiPSessionCoordinator.shared.owns(self) else { return }
            PiPSessionCoordinator.shared.handleDidStop()
        }
        viewModel.onPiPContentEnded = { [weak self] in
            guard let self, PiPSessionCoordinator.shared.owns(self) else { return }
            PiPSessionCoordinator.shared.endActiveSession()
        }
    }

    /// The page leaves, playback goes on. The orientation belongs to the app again while it is browsed.
    private func stepAsideForPiP() {
        PlayerOrientation.unlock(session: orientationSession)
        viewModel.stopVolumeObservation()
        endKeyboardTransport()
        onDismiss()
        // Same fallback as `dismissPlayer`: after a return the launcher no longer knows this controller.
        if presentingViewController != nil, !isBeingDismissed { dismiss(animated: false) }
    }

    /// Called before the page is presented again: UIKit checks the orientation at that moment.
    func prepareToReturnFromPiP() {
        orientationSession = PlayerOrientation.newSession()
        PlayerOrientation.engage(locked: viewModel.preferences.appliesRotationLock, session: orientationSession,
                                 followsWhenOpen: viewModel.usesPhonePlayer)
    }
    #endif

    #if os(iOS)
    /// Sodalite#34: wired HDMI (via usesExternalPlaybackWhileExternalScreenIsActive) and AirPlay both flip
    /// isExternalPlaybackActive, moving the video onto an external screen where the on-frame overlay isn't
    /// visible, exactly like PiP. Route it through the same native-rendering switch. `.initial` re-syncs after a
    /// player rebind (audio switch) that may land with an already-active external screen.
    private func observeExternalPlayback(for avPlayer: AVPlayer) {
        externalPlaybackObservation?.invalidate()
        externalPlaybackObservation = avPlayer.observe(
            \.isExternalPlaybackActive, options: [.new, .initial]
        ) { [weak self] player, _ in
            let active = player.isExternalPlaybackActive
            LogTap.shared.note("[AirPlay] external playback active=\(active)")
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.externalPlaybackActive = active
                self.syncNativeSubtitleRendering()
                self.updateExternalSubtitleWindow()
                self.syncExternalPlaybackDestination()
            }
        }
    }

    /// Sodalite#156: translate the flag into the destination the overlay's remote view names. Asked on
    /// every external-playback edge and on every route change, because switching receivers mid-session
    /// changes the name without touching the flag.
    private func syncExternalPlaybackDestination() {
        if externalSoftwareVideo.isShowingVideo {
            viewModel.setExternalPlaybackDestination(.externalDisplay)
            return
        }
        guard externalPlaybackActive else {
            viewModel.setExternalPlaybackDestination(nil)
            return
        }
        let ports = AVAudioSession.sharedInstance().currentRoute.outputs
            .map { (type: $0.portType, name: $0.portName) }
        viewModel.setExternalPlaybackDestination(ExternalPlaybackPresentation.destination(ports: ports))
    }

    /// Sodalite#189: the software path has no AVKit external playback, so a wired display only mirrors
    /// the device until the picture is moved into a window on the display's own scene.
    private func updateExternalSoftwareVideo(connecting: UIWindowScene? = nil) {
        guard !detached else { return }
        externalSoftwareVideo.update(engine: viewModel.player, viewModel: viewModel, connecting: connecting)
        syncExternalPlaybackDestination()
    }

    @objc private func externalSceneDidChange(_ note: Notification) {
        guard (note.object as? UIWindowScene)?.session.role == .windowExternalDisplayNonInteractive else { return }
        let event = note.name == UIScene.willConnectNotification ? "connect" : "disconnect"
        LogTap.shared.note("[ExternalVideo] scene \(event) backend=\(viewModel.player.playbackBackend)")
        // A disconnecting scene can still be listed among the connected ones while this runs.
        if note.name == UIScene.didDisconnectNotification {
            externalSoftwareVideo.tearDown(engine: viewModel.player)
            syncExternalPlaybackDestination()
            return
        }
        updateExternalSoftwareVideo(connecting: note.object as? UIWindowScene)
    }

    /// Sodalite#98: draw the subtitle overlay on a wired external screen, which the app can only do by
    /// owning that screen. Recomputed on external-playback changes, screen connect/disconnect, subtitle
    /// selection, and the engine's nativeSubtitleRenditionsServed signal (a serving change means a
    /// rebuilt item, so the decision is re-run against the new player).
    func updateExternalSubtitleWindow() {
        let scenePresent = ExternalSubtitleWindowController.currentExternalScene() != nil
        // While AVKit's external playback drives the display there is no scene to find, so a wired display
        // has to be recognised by its audio route (the engine's own wired-vs-AirPlay discriminator).
        // AirPlay is excluded by construction: it has no local screen to draw on.
        let externalDisplayAttached = scenePresent || (externalPlaybackActive && Self.wiredHDMIRouteActive())
        let subtitleSelected = viewModel.activeSubtitleIndex != nil
        let shouldOwn = ExternalSubtitleWindowDecision.shouldOwnExternalScreen(
            externalDisplayAttached: externalDisplayAttached,
            subtitleSelected: subtitleSelected,
            handoverFailed: externalSubtitleWindow.handoverFailed)
        // Every decision input, so a reporter's log says which one blocked the takeover instead of
        // leaving the silent no-op path unlogged. The serving state and the audio route are no longer
        // inputs but stay in the line: they are what tells a report on a display with no audio apart
        // from one where the route was fine and the scene never arrived.
        LogTap.shared.note(
            "[ExternalSubs] decide own=\(shouldOwn) attached=\(externalDisplayAttached) scene=\(scenePresent) sub=\(subtitleSelected) extPlayback=\(externalPlaybackActive) failed=\(externalSubtitleWindow.handoverFailed) nativeServed=\(viewModel.player.nativeSubtitleRenditionsServed) route=\(Self.audioRoutePorts()) scenes=\(ExternalSubtitleWindowController.connectedSceneRoles())")
        externalSubtitleWindow.update(
            shouldOwnExternalScreen: shouldOwn,
            player: viewModel.player.currentAVPlayer,
            viewModel: viewModel)
    }

    /// A wired HDMI adapter reports `.HDMI` as the audio output; a wireless AirPlay receiver reports
    /// `.airPlay`. Mirrors AetherEngine's `isWiredHDMIExternalDisplay`.
    private static func wiredHDMIRouteActive() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .HDMI }
    }

    /// Current audio output ports, for the decision log: an external display whose audio stays on the
    /// device (a monitor with no speakers) leaves `attached` false until its scene arrives, and only the
    /// route tells that apart from a display the app was simply never handed a scene for.
    private static func audioRoutePorts() -> String {
        let ports = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }
        return ports.isEmpty ? "none" : ports.joined(separator: ",")
    }

    private func registerExternalScreenObservers() {
        guard externalScreenObservers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [UIScene.willConnectNotification, UIScene.didDisconnectNotification] {
            let event = name == UIScene.willConnectNotification ? "connect" : "disconnect"
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    LogTap.shared.note("[ExternalSubs] scene \(event)")
                    self?.updateExternalSubtitleWindow()
                }
            }
            externalScreenObservers.append(token)
        }
        // Sodalite#156: switching from one receiver to another leaves isExternalPlaybackActive true
        // throughout, so the KVO never fires and only the route says the name changed.
        let routeToken = center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncExternalPlaybackDestination() }
        }
        externalScreenObservers.append(routeToken)
    }
    #endif

    private func observeAVKitRenderLayer(for avPlayer: AVPlayer, attempt: Int = 0) {
        avkitLayerObservation?.invalidate()
        avkitLayerObservation = nil

        func findLayer(_ layer: CALayer) -> AVPlayerLayer? {
            if let pl = layer as? AVPlayerLayer, pl.player === avPlayer { return pl }
            for sub in layer.sublayers ?? [] {
                if let hit = findLayer(sub) { return hit }
            }
            return nil
        }

        guard let root = viewIfLoaded?.layer, let layer = findLayer(root) else {
            guard attempt < 20 else {
                LogTap.shared.note("[AVKitLayer] render layer NOT found after \(attempt) attempts")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, self.player === avPlayer else { return }
                self.observeAVKitRenderLayer(for: avPlayer, attempt: attempt + 1)
            }
            return
        }

        let attachedAt = Date()
        LogTap.shared.note("[AVKitLayer] observing render layer (found on attempt \(attempt), ready=\(layer.isReadyForDisplay))")
        avkitLayerObservation = layer.observe(
            \.isReadyForDisplay, options: [.new, .initial]
        ) { layer, change in
            let elapsed = Date().timeIntervalSince(attachedAt)
            LogTap.shared.note(
                "[AVKitLayer] isReadyForDisplay=\(change.newValue ?? layer.isReadyForDisplay) t+\(String(format: "%.2f", elapsed))s after attach"
            )
        }

        avkitLayerSampler?.cancel()
        avkitLayerSampler = Task { @MainActor [weak self] in
            // Sample 1 Hz for 30s, emit only on state change (ready, videoRect, tcs, clock advancing) so steady-state repeats don't flood the log.
            var lastSignature: String?
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled, self.player === avPlayer else { return }
                let stamp = String(format: "%.0f", Date().timeIntervalSince(attachedAt))
                // Re-find each tick: AVKit may have swapped its internal layer (identity in log exposes it).
                guard let root = self.viewIfLoaded?.layer,
                      let current = findLayer(root) else {
                    let sig = "GONE"
                    if sig != lastSignature {
                        lastSignature = sig
                        LogTap.shared.note("[AVKitLayer] sample t+\(stamp)s: layer GONE")
                    }
                    continue
                }
                let r = current.videoRect
                let t = avPlayer.currentTime().seconds
                let tcs = avPlayer.timeControlStatus.rawValue
                // Quantize clock to "is it advancing" (whole seconds) so a normal tick isn't a change every sample but a stall collapses to one signature.
                let clockBucket = t.isFinite ? Int(t) : -1
                let sig = "\(ObjectIdentifier(current))|\(current.isReadyForDisplay)|\(Int(r.width))x\(Int(r.height))|\(tcs)|\(clockBucket > 0)"
                guard sig != lastSignature else { continue }
                lastSignature = sig
                LogTap.shared.note(
                    "[AVKitLayer] sample t+\(stamp)s layer=\(String(UInt(bitPattern: ObjectIdentifier(current).hashValue), radix: 16)) "
                    + "ready=\(current.isReadyForDisplay) videoRect=\(Int(r.width))x\(Int(r.height)) "
                    // -1.0, not -1: with CVarArg as the contextual type the
                    // ternary's branches coerce independently, so a bare -1
                    // becomes Int and mismatches "%.2f" at runtime (fired
                    // exactly when the clock went nan during a live stall).
                    + "clock=\(String(format: "%.2f", t.isFinite ? t : -1.0)) tcs=\(tcs)"
                )
            }
        }
    }

    #if os(iOS)
    // The session mask applies while a lock is engaged (during playback) and, on the way out, while the
    // exit rotation back to the entry orientation is in flight. Player and app root read that same mask,
    // so the dismiss transition always shares a common orientation with the app it returns to instead of
    // stalling on a black frame. Follow mode (mask nil) rotates freely the whole session. iPad allows all.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad { return .all }
        return PlayerOrientation.playerMask ?? .allButUpsideDown
    }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        PlayerOrientation.presentationOrientation
    }
    override var prefersInterfaceOrientationLocked: Bool { PlayerOrientation.isLockedByViewer }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    #endif

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        #if os(iOS)
        PlayerOrientation.engage(locked: viewModel.preferences.appliesRotationLock, session: orientationSession,
                                 followsWhenOpen: viewModel.usesPhonePlayer)
        viewModel.startVolumeObservation()
        #endif
        // Kick off playback as the modal starts appearing so network/demuxer work overlaps the present-then-layout sequence.
        guard !hasLaunched else { return }
        hasLaunched = true
        guard mode.launchesPlayback else { return }
        // Tracked launch: a back-press during loading cancels this task (latches teardown) so an in-flight load can't resume into player.load() after dismissal and leave audio behind a gone player.
        viewModel.beginPlayback()
    }

    @discardableResult
    private func addPressGesture(_ type: UIPress.PressType, action: Selector) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer(target: self, action: action)
        tap.allowedPressTypes = [NSNumber(value: type.rawValue)]
        view.addGestureRecognizer(tap)
        ourGestureRecognizers.append(tap)
        return tap
    }

    @discardableResult
    private func addHoldGesture(_ type: UIPress.PressType, action: Selector) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer(target: self, action: action)
        hold.allowedPressTypes = [NSNumber(value: type.rawValue)]
        hold.minimumPressDuration = 0.35
        view.addGestureRecognizer(hold)
        ourGestureRecognizers.append(hold)
        return hold
    }

    /// Disable every AVKit-owned recognizer (arrow→10s skip, pan→scrub, select→toggle) except ours; without this the hidden chrome's gestures still fire and eat presses. Idempotent.
    private func suppressAVKitGestures() {
        let ours = Set(ourGestureRecognizers.map { ObjectIdentifier($0) })
        Self.suppressGestures(on: view, exclude: ours, skippingSubtreesOf: ownedSubtrees)
    }

    /// The subtrees this walk must not enter, the same set `suppressAVKitChrome` preserves. They are
    /// ours: the engine's render surface and the SwiftUI overlay that draws the whole player UI.
    private var ownedSubtrees: Set<ObjectIdentifier> {
        var ids: Set<ObjectIdentifier> = [ObjectIdentifier(aetherView)]
        if let host = overlayHostingView { ids.insert(ObjectIdentifier(host)) }
        return ids
    }

    /// Disable every gesture recognizer AVKit owns, without descending into the subtrees we own
    /// (#121). The walk used to run the entire hierarchy, so each layout pass also switched off the
    /// recognizers SwiftUI had installed inside our overlay: the stats panel's scroll gesture and
    /// every button tap in it. That is invisible until something creates a recognizer and no rebuild
    /// follows to replace it, which is exactly a rotation with the panel already open. The panel
    /// stayed on screen, correctly laid out and reachable by hit testing, and dead.
    ///
    /// `exclude` remains for individual recognizers we install on AVKit's own view; the subtree skip
    /// is what protects everything SwiftUI creates and re-creates below us, which we can never
    /// enumerate ahead of time.
    static func suppressGestures(on v: UIView,
                                 exclude: Set<ObjectIdentifier>,
                                 skippingSubtreesOf skip: Set<ObjectIdentifier>) {
        if skip.contains(ObjectIdentifier(v)) { return }
        if let grs = v.gestureRecognizers {
            for gr in grs where !exclude.contains(ObjectIdentifier(gr)) {
                gr.isEnabled = false
            }
        }
        for sub in v.subviews {
            suppressGestures(on: sub, exclude: exclude, skippingSubtreesOf: skip)
        }
    }

    /// alpha=0 AVKit's chrome views (kept rendered because the transport-bar flag is needed for CC skips). The skip handler lives on AVPlayerViewController, not the chrome, so hiding optically doesn't break it. Class-name matching is runtime introspection (not private-API dispatch), App Store review allows it.
    private func suppressAVKitChrome() {
        let preserved: Set<ObjectIdentifier> = {
            var ids: Set<ObjectIdentifier> = [
                ObjectIdentifier(aetherView)
            ]
            if let host = overlayHostingView {
                ids.insert(ObjectIdentifier(host))
            }
            if let overlay = contentOverlayView {
                ids.insert(ObjectIdentifier(overlay))
            }
            return ids
        }()
        hideChrome(on: view, preserve: preserved)
    }

    private func hideChrome(on v: UIView, preserve: Set<ObjectIdentifier>) {
        if preserve.contains(ObjectIdentifier(v)) { return }
        let typeName = String(describing: type(of: v))
        // Sodalite#177: iOS 26+ draws a full-screen AVMobileGlassBackgroundDimmingView (black at 0.40)
        // under its controls, which darkened the picture to 60% for as long as AVKit showed them: a few
        // seconds on the native path, the whole session on the SW path (no player, controls never hide).
        // AVKit drives its alpha without a layout pass, so a zeroed alpha comes back; hidden sticks.
        if typeName.contains("Dimming") {
            v.isHidden = true
            return
        }
        // Keywords matched against AVKit's runtime view hierarchy: Controls (_AVPlayerControlsView), Transport (scrubber), Info (title/_AVPlayerInfoView), Menu (AVInfoMenuCell picker rows), Focus (_AVFocusContainerView). Match Focus not Container (too broad).
        let isChrome = typeName.contains("Controls")
            || typeName.contains("Transport")
            || typeName.contains("Chrome")
            || typeName.contains("Info")
            || typeName.contains("Focus")
            || typeName.contains("Menu")
        if isChrome {
            v.alpha = 0
            return
        }
        for sub in v.subviews {
            hideChrome(on: sub, preserve: preserve)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        PlayerModalPresence.notifyDidChange()
        suppressAVKitGestures()
        suppressAVKitChrome()
        #if os(tvOS)
        remoteSurface.start()
        #endif
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        PlayerModalPresence.notifyDidChange()
        #if os(tvOS)
        remoteSurface.stop()
        #endif
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // AVKit re-attaches recognizers and fades chrome back in on layout passes; re-suppress every pass.
        suppressAVKitGestures()
        suppressAVKitChrome()
        // Re-pin the overlay to the final bounds: autoresizing alone can inherit a transitional size
        // when the modal presents mid-rotation (follow-rotation mode presents in whatever orientation
        // the user holds), leaving the controls a few points wider than the screen in portrait.
        if let host = overlayHostingView, host.frame != view.bounds {
            host.frame = view.bounds
        }
        #if os(tvOS)
        nextUpStage.keep(pictureContainers)
        #endif
        #if os(iOS)
        updateFoldLayout()
        updatePhoneLayout()
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // HDR/SDR display-mode switches fire viewWillDisappear without dismissing; only stop playback on a real dismiss.
        // PiP also dismisses this VC on start (isBeingDismissed) but playback must continue in the PiP window,
        // so skip the stop while PiP is active (else the engine idles and PiP closes instantly).
        guard (isBeingDismissed || isMovingFromParent), !pipActive else { return }
        #if os(iOS)
        PlayerOrientation.unlock(session: orientationSession)
        endKeyboardTransport()
        #endif
        let stops = mode.stopsOnDismiss && !handingOff
        unbindForDismissal(path: "viewWillDisappear", stops: stops)
        // A tile or a hand-off leaves the view model playing; dropping this surface lets the grid's take the layer back.
        guard stops else {
            detached = true
            return
        }
        viewModel.stopPlayback()
        PlayerHostDiagnostics.noteAftermath("stop")
    }

    /// Takes the picture and AVKit's player away from this controller, and says so in the log with what
    /// AVKit believed either side of it (Sodalite#175 diagnostics).
    private func unbindForDismissal(path: String, stops: Bool) {
        #if os(iOS)
        ownNowPlaying.detach()
        #endif
        let before = nowPlayingFacts
        unmountAetherViewIfNeeded()
        viewModel.player.unbindStillView(stillView)
        player = nil
        let bound = playerBoundAt.map { String(format: "%.1fs", Date().timeIntervalSince($0)) } ?? "never"
        LogTap.shared.note(
            "[NowPlaying] host \(diagnosticID) unbind path=\(path) mode=\(mode) stops=\(stops) "
            + "engine=\(lifecycleSessionFacts) boundFor=\(bound) before[\(before)] after[\(nowPlayingFacts)] "
            + "live=[\(PlayerHostDiagnostics.liveSummary())]")
    }

    /// One controller in a `PlayerHostDiagnostics` listing.
    var diagnosticSummary: String {
        var facts = "\(diagnosticID) \(mode)"
        if detached { facts += " detached" }
        if handingOff { facts += " handedOff" }
        if pipActive { facts += " pipActive" }
        facts += presentingViewController == nil ? " offscreen" : " presented"
        return facts + " \(nowPlayingFacts)"
    }

    /// What this controller holds that could keep a Now Playing registration alive. The AVKit half reads
    /// internals by name, so it exists in Debug builds only: the App Store's static analysis finds the strings.
    private var nowPlayingFacts: String {
        var facts = "player=\(player == nil ? "nil" : "set")"
        facts += " pip=\(pipController.diagnosticFacts)"
        #if DEBUG
        func flag(_ object: NSObject, getter: String, key: String) -> String {
            guard object.responds(to: NSSelectorFromString(getter)) else { return "?" }
            return (object.value(forKey: key) as? Bool).map { $0 ? "1" : "0" } ?? "?"
        }
        facts += " avkitActive=\(flag(self, getter: "isActiveNowPlaying", key: "activeNowPlaying"))"
        facts += " otherVCActive=\(flag(self, getter: "_isAnotherPlayerViewControllerNowPlaying", key: "_isAnotherPlayerViewControllerNowPlaying"))"
        if let ivar = class_getInstanceVariable(AVPlayerViewController.self, "_mediaRemoteManager"),
           let manager = object_getIvar(self, ivar) as? NSObject {
            facts += " mgrNowPlaying=\(flag(manager, getter: "isNowPlaying", key: "nowPlaying"))"
            facts += " mgrPublishing=\(flag(manager, getter: "isPublishing", key: "publishing"))"
        } else {
            facts += " mgr=nil"
        }
        #endif
        return facts
    }

    /// Sodalite#175: give the playing view model to multiview. The coordinator dismisses this controller,
    /// and `handingOff` keeps that dismiss from stopping playback.
    func handOffToMultiview() {
        guard let onEnterMultiview else { return }
        // Set before the call: the coordinator's dismiss of this controller must already see a hand-off.
        handingOff = true
        detached = true
        guard onEnterMultiview(viewModel) else {
            handingOff = false
            detached = false
            return
        }
        // The session owns lifecycle from here; a still-alive controller must not retune tile 1 beside it.
        let center = NotificationCenter.default
        center.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
        center.removeObserver(self, name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.removeObserver(self, name: UIApplication.willResignActiveNotification, object: nil)
        unbindForDismissal(path: "handOff", stops: false)
        // The grid has no transport bar to focus, and no Play/Pause to take a paused channel out of its pause.
        viewModel.hideControls()
        if viewModel.player.state == .paused { viewModel.player.play() }
    }

    var offersMultiview: Bool { (mode.offersMultiview || mode.returnsToMultiview) && viewModel.isLiveSession }

    /// Sodalite#149: the one word that says which kind of trip this was, short enough to read next to a
    /// playhead in a log line.
    private var lifecycleSessionFacts: String {
        let state: String
        switch viewModel.player.state {
        case .idle: state = "idle"
        case .loading: state = "loading"
        case .playing: state = "playing"
        case .paused: state = "paused"
        case .seeking: state = "seeking"
        case .ended: state = "ended"
        case .error: state = "error"
        }
        return "state=\(state) backend=\(viewModel.player.playbackBackend.rawValue)"
    }

    /// Fires for the app switcher AND for the tvOS screensaver, neither of which reaches
    /// `didEnterBackground`. On its own it changes nothing; it is here so the log says the screensaver
    /// happened at all, which is the fork Sodalite#149 turns on.
    @objc private func appWillResignActive() {
        guard viewModel.hasStartedPlaying else { return }
        LogTap.shared.note("[Lifecycle] #149 resignActive: \(lifecycleSessionFacts)")
    }

    @objc private func appDidEnterBackground() {
        if viewModel.hasStartedPlaying {
            LogTap.shared.note("[Lifecycle] #149 background: \(lifecycleSessionFacts)")
        }
        wasFullyBackgrounded = true
        // Sodalite#104: what the session looked like on the way out, so the return can tell one that
        // kept playing from one that was suspended. See `liveForegroundReturn`.
        backgroundedAt = Date()
        backgroundPlayhead = viewModel.player.currentTime
        backgroundWasPlaying = viewModel.player.state == .playing
        // Background audio / PiP keep the session running on purpose; the outage watchdog must not end one
        // the viewer cannot see, so it stops probing until we are back.
        viewModel.setAppActive(false)
        // Sodalite#184: from here until the way back has asked the server, a session that is not
        // playing writes nothing. See `SuspendedSessionReturn`.
        if viewModel.hasStartedPlaying, !viewModel.isLiveSession {
            #if os(iOS)
            let backgroundAudio = backgroundWasPlaying && viewModel.player.playbackBackend != .none
            #else
            let backgroundAudio = false
            #endif
            viewModel.holdReportsForSuspension(
                pictureInPictureActive: viewModel.player.pictureInPictureActive,
                backgroundAudioPlaying: backgroundAudio)
        }
        armLiveSuspensionRelease()
        refreshTopShelfForSuspension()
    }

    /// Home pressed mid-title leaves the player without a stop report, so nothing told the shelf
    /// that this item's resume position moved, and its cell is named after the old one. tvOS asks the
    /// extension for the shelf about a second later, and the extension cannot render the missing
    /// cell itself (25 MB ceiling, see `ResumeBarArtwork.existing`). So the position goes to the
    /// server now and the app renders before it is suspended; the extension shows remote artwork for
    /// the moment in between and is asked again once the files are there.
    private func refreshTopShelfForSuspension() {
        #if os(tvOS)
        guard viewModel.hasStartedPlaying, !viewModel.isLiveSession, shelfRefreshAssertion == .invalid else { return }
        // Same strong captures as the live release below, for the same reason: an assertion nobody
        // ends is a termination.
        shelfRefreshAssertion = UIApplication.shared.beginBackgroundTask(withName: "topshelf-refresh") {
            self.endShelfRefreshAssertion()
        }
        Task { @MainActor in
            await self.viewModel.reportProgress(whileHeld: true)
            await TopShelfRefresher.refresh()
            self.endShelfRefreshAssertion()
        }
        #endif
    }

    private func endShelfRefreshAssertion() {
        guard shelfRefreshAssertion != .invalid else { return }
        UIApplication.shared.endBackgroundTask(shelfRefreshAssertion)
        shelfRefreshAssertion = .invalid
    }

    /// How long a backgrounded live session waits for the engine to give its pipeline up before the
    /// tuner is closed (#147). Comfortably past iOS's own 15 s paused-teardown grace window, and
    /// inside the background-task assertion that holds the app up for the wait, so the close has a
    /// runway rather than the last moment before suspension. tvOS tears down on the way in and never
    /// reaches the far end of this.
    static let liveSuspensionTeardownWait: TimeInterval = 18

    /// Sodalite#147: close a live session server-side when the app is going away rather than when the
    /// viewer leaves the player.
    ///
    /// A session that ends with the Apple TV (sleep, a television switched off, a kill while
    /// suspended) runs no teardown at all, and Jellyfin never reaps an open live stream, so the tuner
    /// and its growing `.ts` are held until the server restarts (#70). The app is still running at
    /// this moment, so this is the last point where anything can be said about it.
    private func armLiveSuspensionRelease() {
        viewModel.liveTunerReleasedWhileSuspended = false
        guard viewModel.isLiveSession, viewModel.activeLiveStreamID != nil else { return }
        liveSuspensionRelease?.cancel()
        // A second trip while the first release is still waiting: its assertion would be overwritten
        // below and never ended (audit PHOST-205).
        endLiveSuspensionAssertion()
        let token = UUID()
        liveSuspensionToken = token
        // Without the assertion the wait and the close both die at suspension, which is the same as
        // never having sent them. Both closures hold this controller strongly on purpose: an
        // assertion nobody ends is a termination, and a weak reference that has gone is exactly the
        // case where nobody would.
        liveSuspensionAssertion = UIApplication.shared.beginBackgroundTask(
            withName: "live-tuner-release"
        ) {
            self.liveSuspensionRelease?.cancel()
            self.endLiveSuspensionAssertion()
        }
        liveSuspensionRelease = Task { @MainActor in
            await self.viewModel.releaseLiveSessionForSuspension(
                waitingForTeardownUpTo: Self.liveSuspensionTeardownWait)
            // A newer arming owns the slot and the assertion by now.
            guard self.liveSuspensionToken == token else { return }
            self.liveSuspensionRelease = nil
            self.endLiveSuspensionAssertion()
        }
    }

    private func endLiveSuspensionAssertion() {
        guard liveSuspensionAssertion != .invalid else { return }
        UIApplication.shared.endBackgroundTask(liveSuspensionAssertion)
        liveSuspensionAssertion = .invalid
    }

    /// AetherEngine #127 host adoption: the engine's paused-background grace window (and PiP keepalive)
    /// can hold the pipeline alive across a real backgrounding; only a torn-down session (backend .none)
    /// pays the reload. Reloading a live pipeline would throw away exactly the rebuild the window avoided.
    nonisolated static func foregroundReturnNeedsReload(state: PlaybackState, backend: PlaybackBackend) -> Bool {
        state != .playing && backend == .none
    }

    /// Sodalite#104: what a LIVE session needs when the app comes back from a real backgrounding.
    ///
    /// A suspended app reads nothing, so a live session that was playing when it went away comes back
    /// behind reality by the whole suspension, and its producer's frontier is that far in the past.
    /// Nothing in the DVR window can close the gap, because the window holds what was READ and the
    /// reading stopped where the suspension began: the badge can even read LIVE, since the playhead
    /// really is next to a frontier that stopped moving. Only a tune reaches the broadcast again.
    /// That is the "turn the television off and on and the channel is behind, with no way back to
    /// live" half of the report.
    ///
    /// The signal is not the engine's state but whether the playhead MOVED across the gap: background
    /// audio and the tvOS PiP keepalive keep a session running, and one that kept playing is exactly
    /// as live as it was. A session the viewer had PAUSED keeps its position, because the pause is
    /// theirs and the engine's resume clamp already says what the buffer could still hold; a torn-down
    /// pipeline tunes whatever the intent was, since there is nothing left to resume.
    enum LiveForegroundReturn: Equatable { case retune, resume }

    /// A gap this short leaves the session inside one segment of live, which the edge tolerance
    /// covers, and a tune would cost a rebuffer for nothing.
    nonisolated static let liveForegroundStaleSeconds: TimeInterval = 5
    /// The playhead is sampled either side of a gap measured on a different clock, and a session that
    /// played through pays a moment of it to the resume itself.
    nonisolated static let liveForegroundAdvanceSlack: TimeInterval = 2

    /// Sodalite#104 round 4: whether a retune on the way back comes back paused.
    ///
    /// The retune used to take the VOD return's rule ("hold paused on the resumed frame, an auto-resume
    /// after a sleep gap is startling") whatever the viewer had left, so a channel that was PLAYING when
    /// the television went off came back paused. On the software path that pause landed before the tune
    /// had a frame, and the reporter got a black screen with a frozen clock and no way out but Back. A
    /// retune is not a resume at a position the viewer has to find again: it lands on the broadcast, so
    /// it keeps the transport the viewer left, and only a session they had paused comes back paused.
    nonisolated static func liveRetuneHoldsPaused(wasPlaying: Bool) -> Bool {
        !wasPlaying
    }

    nonisolated static func liveForegroundReturn(
        needsReload: Bool,
        tunerReleased: Bool = false,
        wasPlaying: Bool,
        backgroundSeconds: TimeInterval,
        playheadAdvance: TimeInterval
    ) -> LiveForegroundReturn {
        // Sodalite#147: the suspension closed this session server-side, so there is no stream left to
        // resume onto whatever the engine still believes about its own transport.
        if tunerReleased { return .retune }
        if needsReload { return .retune }
        guard wasPlaying, backgroundSeconds > liveForegroundStaleSeconds else { return .resume }
        return playheadAdvance >= backgroundSeconds - liveForegroundAdvanceSlack ? .resume : .retune
    }

    @objc private func appDidBecomeActive() {
        // Before every early return below: the watchdog is armed by the engine phase, not by this routine,
        // and it must resume probing on any return to the foreground.
        viewModel.setAppActive(true)
        // Cancels the WAIT only (#147). A release already past that point owns its own close, and the
        // flag it set is what the live branch below reads.
        liveSuspensionRelease?.cancel()
        guard viewModel.hasStartedPlaying else { return }

        // Sodalite#149: logged on EVERY return, including the one that goes on to do nothing. A trip that
        // never backgrounded the app leaves this routine at the guard below without a trace of its own, and
        // an absent reload then reads exactly like an absent log. This line tells the two apart.
        if wasFullyBackgrounded {
            let away = backgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
            LogTap.shared.note(String(format: "[Lifecycle] #149 active after a background trip of %.1fs: %@",
                                      away, lifecycleSessionFacts))
        } else {
            LogTap.shared.note(
                "[Lifecycle] #149 active, never backgrounded (screensaver or app switcher): "
                + lifecycleSessionFacts)
        }

        // App switcher lands here without didEnterBackground; decoders + audio are still alive, so nothing to rebuild.
        guard wasFullyBackgrounded else { return }
        wasFullyBackgrounded = false

        // Background playback (PiP / background audio) kept the pipeline alive + playing (nothing to
        // reload, must NOT force it paused), and a paused pipeline can survive a quick app switch inside
        // the engine's grace window (backend stays non-.none). Only the torn-down path (background
        // disabled, or the paused-in-background teardown after the window) needs the reload below.
        // Cross-platform since tvOS PiP keepalive (5.11.0): a fullscreen restore from the Home screen
        // arrives with a live, playing pipeline; the unconditional tvOS reload paused it for nothing.
        let needsReload = Self.foregroundReturnNeedsReload(state: viewModel.player.state,
                                                           backend: viewModel.player.playbackBackend)

        // A live session cannot be reloaded at a position, and this is where that used to end in a
        // spinner that never stopped. The direct-ingest path is a custom, forward-only source: the
        // engine's rebuild reopens the retained reader where the playhead was, which such an origin
        // cannot serve, so `reloadAtCurrentPosition` refuses. Measured on a device: a channel paused
        // for four minutes, the app backgrounded, the pipeline torn down by the engine's grace window
        // (#127), and on the way back the reload did nothing at all, silently, for twenty minutes.
        //
        // The answer for live is not a rebuild, it is a tune: the DVR window died with the producer,
        // so there is no position to come back to and the live edge is where the viewer is going.
        // Sodalite#104: and a live session that survived the backgrounding is not automatically live,
        // so the decision is `liveForegroundReturn` rather than the torn-down gate alone.
        if viewModel.isLiveSession {
            let gapSeconds = backgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
            let advance = viewModel.player.currentTime - backgroundPlayhead
            let tunerReleased = viewModel.liveTunerReleasedWhileSuspended
            let decision = Self.liveForegroundReturn(
                needsReload: needsReload,
                tunerReleased: tunerReleased,
                wasPlaying: backgroundWasPlaying,
                backgroundSeconds: gapSeconds,
                playheadAdvance: advance)
            // Always, whichever way it goes: the numbers are what tells a suspension apart from a
            // session that played through, and a report about one cannot be read without them.
            LogTap.shared.note(String(
                format: "[Live] #104 foreground return: away %.1fs, playhead %+.1fs, "
                + "was %@, pipeline %@, tuner %@ -> %@",
                gapSeconds, advance,
                backgroundWasPlaying ? "playing" : "paused",
                needsReload ? "torn down" : "alive",
                tunerReleased ? "released on the way out" : "held",
                decision == .retune ? "tuning again" : "resuming in place")
                + (viewModel.player.sessionReloadRefusal.map { " (engine refuses a rebuild: \($0))" }
                   ?? ""))
            guard decision == .retune else { return }
            // tvOS deactivates the AVAudioSession on background; without re-arming it the resume drives
            // a synchronizer with no live session (state .playing but no audio, no frames advance).
            try? AVAudioSession.sharedInstance().setActive(true)
            let holdPaused = Self.liveRetuneHoldsPaused(wasPlaying: backgroundWasPlaying)
            viewModel.beginBackgroundReload()
            Task { @MainActor in
                await viewModel.retuneLiveStream()
                viewModel.finishBackgroundReload(holdPaused: holdPaused)
            }
            return
        }

        guard needsReload else {
            viewModel.progressReportsHeldForSuspension = false
            return
        }

        // Real background return: VT + AVIO are dead, reload from current position then hold paused on the resumed frame (auto-resume after a sleep gap is startling). load() returns once the panel handshake settles, NOT once audio flows, so the trailing pause can land while AVPlayer is still waitingToPlayAtSpecifiedRate re-buffering the AVIO reconnect. If the user presses Play during the slow reload that intent must win or it clobbers the resume ("play does nothing, press again"); beginBackgroundReload/finishBackgroundReload arbitrate.
        // Sodalite#184: the server is asked first, since another client may have moved this item on
        // while the session slept. See `SuspendedSessionReturn`.
        let suspendedAt = backgroundedAt ?? Date()
        let awaySeconds = Date().timeIntervalSince(suspendedAt)
        let positionTicks = viewModel.currentPositionTicks
        viewModel.beginBackgroundReload()
        Task { @MainActor in
            let movedOn = await viewModel.serverMovedOnWhileSuspended(since: suspendedAt,
                                                                      positionTicks: positionTicks)
            // Back pressed while the server was being asked: that dismissal already ran, held.
            guard !viewModel.didStopPlayback else { return }
            let decision = SuspendedSessionReturn.decide(awaySeconds: awaySeconds, serverMovedOn: movedOn)
            LogTap.shared.note(String(
                format: "[Lifecycle] #184 return after %.0fs: server %@ -> %@",
                awaySeconds,
                movedOn.map { $0 ? "moved on" : "unchanged" } ?? "did not answer",
                decision.logLabel))
            switch decision {
            case .close(let reportsStop):
                if reportsStop {
                    viewModel.progressReportsHeldForSuspension = false
                } else {
                    viewModel.stopReportVetoed = true
                }
                dismissPlayer()
            case .reload:
                viewModel.progressReportsHeldForSuspension = false
                // tvOS deactivates the AVAudioSession on background; without re-arming it the post-reload resume drives a synchronizer with no live session (state .playing but no audio, no frames advance).
                try? AVAudioSession.sharedInstance().setActive(true)
                try? await viewModel.player.reloadAtCurrentPosition()
                viewModel.finishBackgroundReload()
            }
        }
    }

    // MARK: - Press Handlers (state machine)

    /// Stats panel captures every press while mounted (not SwiftUI-focusable; our @objc gestures sit between SwiftUI and the remote) so nav is routed at the press-handler level: up/down scroll, select/menu dismiss, left/right inert.
    private var statsOverlayCapturesPresses: Bool {
        viewModel.showStatsOverlay
    }

    /// Indices into `PlayerViewModel.statsSectionAnchors` currently rendered. Not a mirror of the panel's
    /// gates any more but the same set the panel renders from (`statsSectionAvailability`): mirroring it by
    /// hand is what let the two drift, and a cursor pointing at an anchor nobody drew makes scrollTo a no-op
    /// and the cursor "stick" (the "up doesn't work" repro).
    private var availableStatsSectionIndices: [Int] {
        viewModel.statsSectionAvailability.sorted()
    }

    /// Step the stats cursor by `delta` through `availableStatsSectionIndices`, clamped. If current index dropped out (e.g. subtitles toggled while open), snap to the closest available index instead of sticking.
    private func advanceStatsCursor(by delta: Int) {
        let avail = availableStatsSectionIndices
        guard !avail.isEmpty else { return }
        let current = viewModel.statsSectionIndex
        let pos: Int
        if let exact = avail.firstIndex(of: current) {
            pos = exact
        } else {
            pos = avail.enumerated().min(by: { abs($0.element - current) < abs($1.element - current) })?.offset ?? 0
        }
        let newPos = max(0, min(avail.count - 1, pos + delta))
        viewModel.statsSectionIndex = avail[newPos]
    }

    @objc private func selectPressed() {
        if viewModel.isSubtitleDeletePromptVisible { viewModel.subtitleDeletePromptConfirm(); return }
        if viewModel.subtitleSearchVisible { viewModel.subtitleSearchConfirm(); return }
        // Error screen: its buttons are SwiftUI, and the overlay takes no interaction on tvOS, so the press
        // machine has to press them. Below the subtitle overlays on purpose, they render above the error.
        if viewModel.errorMessage != nil {
            if viewModel.commitErrorFocus() == .dismiss { dismissPlayer() }
            return
        }
        // Stats panel open: Select closes it (like Menu); the transport chip still toggles only when closed.
        if statsOverlayCapturesPresses {
            viewModel.showStatsOverlay = false
            return
        }
        if viewModel.isQuietTransport, viewModel.swallowsRepeatedSelect { return }
        if viewModel.isNextUpVisible {
            viewModel.nextEpisodePressedAt = .now
            Task { await viewModel.playNextEpisode() }
            return
        }
        // Segment skip over a transient scrub: the touchpad reports a tiny pan before its click, past the 40pt threshold, flipping isScrubbing/showControls; without this the tap-to-skip lands in commit-scrub. scrubMovedMeaningfully separates a deliberate drag (which must commit to its target) from the pre-click jitter, so only jitter skips here.
        if viewModel.activeSkipSegment != nil && !viewModel.isDropdownOpen
           && (!viewModel.showControls || viewModel.controlsFocus == .progressBar)
           && !viewModel.scrubMovedMeaningfully && !viewModel.isScanLatched && !viewModel.isSeekBrowsing {
            if viewModel.isScrubbing { viewModel.cancelScrub() }
            viewModel.skipActiveSegment()
            return
        }

        // Next-episode commandeers Select only when transport is hidden, else a surprise next would clobber an active interaction.
        if !viewModel.showControls && !viewModel.isDropdownOpen {
            if viewModel.showNextEpisodeOverlay {
                Task { await viewModel.playNextEpisode() }
                return
            }
        }
        // Sodalite#115: an edge click on the 1st-generation remote's surface means what a left/right
        // press means on the button remote. Deliberately narrow: every branch above keeps the click,
        // so an edge click can never take a button activation, a dropdown confirm or a segment skip.
        // It sits ABOVE the scrub commit so the second click of a burst reaches seekJump again and
        // accumulates to +20 instead of committing the first jump (the coalescing from #114).
        #if os(tvOS)
        if !viewModel.isDropdownOpen,
           !viewModel.showControls || viewModel.controlsFocus == .progressBar,
           let direction = remoteSurface.consumeEdgeDirection() {
            if viewModel.isScanLatched {
                viewModel.stepLatchedScan(direction: direction)
            } else {
                viewModel.remoteSeekClick(direction: direction)
            }
            return
        }
        #endif
        if viewModel.isDropdownOpen {
            viewModel.confirmDropdownSelection()
        } else if viewModel.showControls && viewModel.controlsFocus != .progressBar {
            viewModel.activateControl(viewModel.controlsFocus)
        } else if viewModel.isScrubbing {
            // Sodalite#186 round 3: landing a scan plays from there, the way the system player does.
            viewModel.commitScrub(thenPlay: viewModel.isScanLatched && !viewModel.isPlaying)
        } else {
            // Sodalite#58, unconditional since #114: a click on hidden controls pauses or resumes, the
            // way the system player behaves, and brings up the bar. Live differs, see `hiddenControlsSelect`.
            switch Self.hiddenControlsSelect(isLive: viewModel.isLiveSession, controlsVisible: viewModel.showControls) {
            case .showControls: viewModel.showControlsTemporarily()
            case .togglePlayback: viewModel.togglePlayPause(raisesControls: true)
            }
        }
    }

    /// What a click does once nothing above it has claimed the press.
    ///
    /// On VOD, Up and Down open the bar without touching playback, so the click can pause. On live
    /// they change the channel (Sodalite#173), which left a long press as the only way to the bar.
    /// So on live the first click opens it, and the second, with the bar up on the progress bar,
    /// pauses as before.
    enum HiddenControlsSelect: Equatable {
        case showControls
        case togglePlayback
    }

    nonisolated static func hiddenControlsSelect(isLive: Bool, controlsVisible: Bool) -> HiddenControlsSelect {
        isLive && !controlsVisible ? .showControls : .togglePlayback
    }

    /// Sodalite#104: what the Play/Pause button means while a scrub is pending.
    ///
    /// A touchpad pan previews and waits for a confirming press; Select has always been able to give
    /// it (`selectPressed`), and Play was not, so it toggled the transport instead. Measured from a
    /// field log: the press PAUSED the session with the target still pending, the picture froze on
    /// the frame it stood on, the behind-live delta then grew a second per second, and two further
    /// presses were needed before anything moved. Play over a swiped-to position means go there and
    /// play, so it commits, and it resumes only if the session was not already running.
    enum PlayPausePress: Equatable {
        case toggle
        case commitScrub(thenPlay: Bool)
    }

    nonisolated static func playPausePress(isScrubbing: Bool, isPlaying: Bool) -> PlayPausePress {
        isScrubbing ? .commitScrub(thenPlay: !isPlaying) : .toggle
    }

    @objc private func playPausePressed() {
        if viewModel.isSubtitleDeletePromptVisible { return }
        if viewModel.subtitleSearchVisible { return }
        switch Self.playPausePress(isScrubbing: viewModel.isScrubbing, isPlaying: viewModel.isPlaying) {
        case .commitScrub(let thenPlay):
            viewModel.commitScrub(thenPlay: thenPlay)
        case .toggle:
            viewModel.togglePlayPause()
        }
    }

    @objc private func menuPressed() {
        if viewModel.isSubtitleDeletePromptVisible { viewModel.subtitleDeletePromptDismiss(); return }
        if viewModel.subtitleSearchVisible {
            viewModel.dismissSubtitleSearch()
            viewModel.scheduleControlsHide()
            return
        }
        // Cancel next-episode countdown only hijacks Menu when transport is hidden; with controls open Menu behaves normally and the countdown keeps running.
        if viewModel.showNextEpisodeOverlay && !viewModel.showControls && !viewModel.isDropdownOpen {
            viewModel.cancelNextEpisode()
            return
        }
        // Stats panel intercepts Menu when it's the only thing open: close it, don't exit the player.
        if viewModel.showStatsOverlay {
            viewModel.showStatsOverlay = false
            return
        }
        if viewModel.isDropdownOpen {
            viewModel.stepBackInMenu()
        } else if viewModel.isScrubbing {
            viewModel.noteScrubDiscarded("Menu")
            viewModel.cancelScrub()
        } else if viewModel.showControls {
            if viewModel.controlsFocus != .progressBar, !viewModel.isQuietTransport {
                viewModel.controlsFocus = .progressBar
            } else {
                viewModel.hideControls()
            }
        } else {
            dismissPlayer()
        }
    }

    #if os(tvOS)
    /// AVKit's direct children that hold the picture: the native player's layer, and the overlay with
    /// the software player's surface, the held still and the PiP source.
    private var pictureContainers: [UIView] {
        func holdsPlayer(_ layer: CALayer) -> Bool {
            if let found = layer as? AVPlayerLayer, found.player != nil, found.player === player { return true }
            return layer.sublayers?.contains(where: holdsPlayer) ?? false
        }
        return view.subviews.filter { child in
            guard child !== overlayHostingView else { return false }
            if let overlay = contentOverlayView, overlay.isDescendant(of: child) { return true }
            return child.alpha > 0 && holdsPlayer(child.layer)
        }
    }

    /// Follows the next episode screen: the credits into the corner, back, or on into the next episode.
    private func observeNextUp() {
        let (isUp, art, leaves, isRunning) = withObservationTracking {
            (viewModel.isNextUpVisible, viewModel.nextUpArt, viewModel.leavesNextUpForNext,
             (viewModel.hasStartedPlaying && !viewModel.isLoading) || viewModel.errorMessage != nil)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeNextUp() }
        }
        guard let overlay = overlayHostingView else { return }
        if isUp {
            if viewModel.showControls { viewModel.hideControls() }
            if nextUpStage.isSmall {
                nextUpStage.show(art)
            } else {
                nextUpStage.shrink(pictureContainers, in: view, below: overlay, art: art)
            }
        } else if nextUpStage.isSmall {
            if leaves { nextUpStage.leave(pictureContainers) } else { nextUpStage.grow(pictureContainers) }
        } else if leaves, isRunning {
            nextUpStage.uncover()
            viewModel.leavesNextUpForNext = false
        }
    }

    /// The button that already acted when it went down, so its release does not act again.
    private var spentOnDown: UIPress.PressType?
    private var lastDownStep = Date.distantPast

    private func buttonWentDown(_ type: UIPress.PressType) {
        stopRepeating()
        spentOnDown = nil
        let isFree = viewModel.errorMessage == nil && !viewModel.isSubtitleDeletePromptVisible
            && !viewModel.subtitleSearchVisible && !statsOverlayCapturesPresses && !viewModel.isNextUpVisible
        let hasButtonFocus = viewModel.showControls && viewModel.controlsFocus != .progressBar
        let isOnButtons = isFree && hasButtonFocus
        let isOnTimeline = isFree && !hasButtonFocus && !viewModel.isDropdownOpen && !viewModel.isScanLatched
        guard TransportPressDown.acts(on: type, isQuiet: viewModel.isQuietTransport, isOnButtons: isOnButtons,
                                      isOnTimeline: isOnTimeline, isMenuPress: isOnButtons && isMenuPress(type)) else { return }
        spentOnDown = type
        switch type {
        case .select: selectPressed()
        case .menu: menuPressed()
        default:
            lastDownStep = .now
            step(type)
            repeatInMenu(type)
        }
    }

    private func isMenuPress(_ type: UIPress.PressType) -> Bool {
        if type == .menu { return viewModel.menu != nil }
        // Holding Select on a downloaded subtitle offers to delete it.
        if viewModel.menu != nil { return viewModel.deletableMenuSubtitle == nil }
        return [.subtitleButton, .audioButton, .moreButton].contains(viewModel.controlsFocus)
    }

    private var repeatTask: Task<Void, Never>?

    /// Up and Down held in a menu run through it until the button comes up or the list ends.
    private func repeatInMenu(_ type: UIPress.PressType) {
        guard type == .upArrow || type == .downArrow, viewModel.menu != nil else { return }
        repeatTask = Task { [weak self] in
            var repeats = 0
            while true {
                try? await Task.sleep(for: TransportPressDown.repeatDelay(after: repeats))
                guard !Task.isCancelled, let self, let before = viewModel.menu else { return }
                viewModel.moveInMenu(by: type == .upArrow ? -1 : 1)
                guard viewModel.menu != before else { return }
                repeats += 1
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }

    @objc private func selectTapped() {
        guard spentOnDown != .select else { spentOnDown = nil; return }
        selectPressed()
    }

    @objc private func menuTapped() {
        guard spentOnDown != .menu else { spentOnDown = nil; return }
        menuPressed()
    }

    @objc private func arrowTapped(_ tap: UITapGestureRecognizer) {
        guard let raw = tap.allowedPressTypes.first?.intValue, let type = UIPress.PressType(rawValue: raw) else { return }
        guard spentOnDown != type else { spentOnDown = nil; return }
        step(type)
    }

    private func step(_ type: UIPress.PressType) {
        // The next episode screen has one button. An arrow must not skip, cancel or bring the bar.
        if viewModel.isNextUpVisible { return }
        switch type {
        case .leftArrow: leftPressed()
        case .rightArrow: rightPressed()
        case .upArrow: upPressed()
        case .downArrow: downPressed()
        default: break
        }
    }

    /// Swiping between the bar and its buttons takes less travel than a swipe over the bare picture,
    /// where a drifting thumb must not raise the bar.
    private var navigationSwipeThreshold: CGFloat {
        viewModel.isQuietTransport && viewModel.showControls ? 70 : Self.verticalFireThreshold
    }
    private var navigationSwipeVelocity: CGFloat {
        viewModel.isQuietTransport && viewModel.showControls ? 250 : Self.stepMinVelocity
    }

    private var swipeFollowsPress: Bool { Date.now.timeIntervalSince(lastDownStep) < TransportPressDown.swipePause }
    #else
    private var navigationSwipeThreshold: CGFloat { Self.verticalFireThreshold }
    private var navigationSwipeVelocity: CGFloat { Self.stepMinVelocity }
    private let swipeFollowsPress = false
    #endif

    private func leftPressed() {
        if viewModel.isSubtitleDeletePromptVisible { viewModel.subtitleDeletePromptToggleFocus(); return }
        if viewModel.subtitleSearchVisible { viewModel.subtitleSearchMoveLeft(); return }
        // Behind an error screen the session is over; without this the press seeks a dead player.
        if viewModel.errorMessage != nil { viewModel.moveErrorFocus(by: -1); return }
        // Stats panel: horizontal nav is inert (no rows behind it to target).
        if statsOverlayCapturesPresses { return }
        if viewModel.isDropdownOpen { stepHighlightedSubtitleOffset(by: -1); return }
        if viewModel.isScanLatched { viewModel.stepLatchedScan(direction: -1); return }
        if viewModel.showControls && viewModel.controlsFocus != .progressBar {
            stepTransportFocus(direction: -1)
            viewModel.scheduleControlsHide()
        } else {
            viewModel.remoteSeekClick(direction: -1)
        }
    }

    private func rightPressed() {
        if viewModel.isSubtitleDeletePromptVisible { viewModel.subtitleDeletePromptToggleFocus(); return }
        if viewModel.subtitleSearchVisible { viewModel.subtitleSearchMoveRight(); return }
        if viewModel.errorMessage != nil { viewModel.moveErrorFocus(by: 1); return }
        if statsOverlayCapturesPresses { return }
        if viewModel.isDropdownOpen { stepHighlightedSubtitleOffset(by: 1); return }
        if viewModel.isScanLatched { viewModel.stepLatchedScan(direction: 1); return }
        if viewModel.showControls && viewModel.controlsFocus != .progressBar {
            stepTransportFocus(direction: 1)
            viewModel.scheduleControlsHide()
        } else {
            viewModel.remoteSeekClick(direction: 1)
        }
    }

    /// Left/right are otherwise inert in a dropdown; on the subtitle menu's timing row they step it,
    /// and on the audio menu's shaping rows they step the setting one value (a hold too).
    private func stepHighlightedSubtitleOffset(by steps: Int) {
        if viewModel.menu != nil {
            // The press already took its step; a hold only adds to the timing.
            if abs(steps) > 1 { viewModel.holdInMenu(direction: steps.signum()) } else { viewModel.stepInMenu(by: steps) }
            return
        }
        if case .audio(let idx) = viewModel.trackDropdown {
            let rows = viewModel.audioMenuRows
            guard rows.indices.contains(idx) else { return }
            viewModel.stepAudioSetting(rows[idx], by: steps.signum())
            return
        }
        guard case .subtitle(let idx) = viewModel.trackDropdown,
              viewModel.subtitleMenuRows.indices.contains(idx),
              viewModel.subtitleMenuRows[idx] == .offset else { return }
        viewModel.stepSubtitleOffset(by: steps)
    }

    @objc private func leftHeld(_ gesture: UILongPressGestureRecognizer) {
        handleHold(gesture, direction: -1)
    }

    @objc private func rightHeld(_ gesture: UILongPressGestureRecognizer) {
        handleHold(gesture, direction: 1)
    }

    /// Sodalite#104 round 3: what a Select press held past the hold threshold means.
    ///
    /// The hold exists to delete a highlighted external subtitle (Feature #4), and the short tap waits
    /// for it to fail before it fires. So a click held a third of a second anywhere else used to do
    /// nothing at all: over a pending scrub no seek, no pause and no log line, which a device capture
    /// cannot tell from a press that never arrived. A hold with nothing to delete is a click.
    enum SelectHold: Equatable {
        case deleteSubtitle(streamIndex: Int)
        case click
    }

    static func selectHold(dropdown: PlayerViewModel.TrackDropdown,
                           rows: [SubtitleMenuRow],
                           externalStreamIndices: Set<Int>) -> SelectHold {
        guard case .subtitle(let idx) = dropdown, rows.indices.contains(idx),
              case .track(let streamIndex) = rows[idx],
              externalStreamIndices.contains(streamIndex) else { return .click }
        return .deleteSubtitle(streamIndex: streamIndex)
    }

    /// Set when a hold began with nothing to delete, so its release is taken as the click it was.
    private var selectHoldIsClick = false

    @objc private func selectHeld(_ gesture: UILongPressGestureRecognizer) {
        #if os(tvOS)
        // The press acted when it went down; what it opened must not take the rest of it as a hold.
        guard spentOnDown != .select else { return }
        #endif
        switch gesture.state {
        case .began:
            if let stream = viewModel.deletableMenuSubtitle {
                selectHoldIsClick = false
                viewModel.requestSubtitleDeletion(streamIndex: stream)
                return
            }
            let external = Set(viewModel.displaySubtitleStreams.filter { $0.isExternal == true }.map(\.index))
            switch Self.selectHold(dropdown: viewModel.trackDropdown, rows: viewModel.subtitleMenuRows,
                                   externalStreamIndices: external) {
            case .deleteSubtitle(let streamIndex):
                selectHoldIsClick = false
                viewModel.requestSubtitleDeletion(streamIndex: streamIndex)
            case .click:
                selectHoldIsClick = true
            }
        case .ended:
            guard selectHoldIsClick else { return }
            selectHoldIsClick = false
            LogTap.shared.note("[Remote] Select held past the hold threshold with nothing to delete: taken as a click")
            selectPressed()
        case .cancelled, .failed:
            selectHoldIsClick = false
        default:
            break
        }
    }

    /// A directional long press: on live a scan that keeps running after the release (Sodalite#186), on a stored title repeated steps that stop on the thumbnail. Gated like the tap-skip path so a hold while navigating buttons or with stats/dropdown up is ignored.
    private func handleHold(_ gesture: UILongPressGestureRecognizer, direction: Int) {
        switch gesture.state {
        case .began:
            if viewModel.isNextUpVisible { return }
            // A held press on the timing row jumps a whole second instead of spooling the video.
            if viewModel.isDropdownOpen { stepHighlightedSubtitleOffset(by: direction * 10); return }
            if statsOverlayCapturesPresses || viewModel.isDropdownOpen || viewModel.subtitleSearchVisible || viewModel.isSubtitleDeletePromptVisible { return }
            if viewModel.showControls && viewModel.controlsFocus != .progressBar { return }
            viewModel.remoteSeekHoldBegan(direction: direction)
        case .ended, .cancelled, .failed:
            viewModel.remoteSeekHoldEnded()
        default:
            break
        }
    }

    /// Step focus through transport buttons, built dynamically so a stream missing audio/subtitle tracks has no dead stops.
    private func stepTransportFocus(direction: Int) {
        // Live has its own control row (LiveTransportBar); the VOD list does not apply.
        let order = viewModel.isLiveSession ? viewModel.liveTransportFocusOrder
            : viewModel.isQuietTransport ? viewModel.barFocusOrder : viewModel.transportFocusOrder
        if let next = PlayerViewModel.steppedTransportFocus(
            order: order, current: viewModel.controlsFocus, direction: direction) {
            viewModel.controlsFocus = next
        }
    }

    #if os(tvOS)
    private func routeLiveZap(_ key: LiveZapInput.Key) -> Bool {
        let action = LiveZapInput.action(
            for: key, isLive: viewModel.isLiveSession, showControls: viewModel.showControls,
            errorVisible: viewModel.errorMessage != nil,
            overlayCapturesInput: viewModel.isSubtitleDeletePromptVisible || viewModel.subtitleSearchVisible
                || statsOverlayCapturesPresses || viewModel.isDropdownOpen,
            remoteIdle: remoteIdleBeforePress)
        switch action {
        case .zap(let delta): viewModel.requestZap(by: delta); return true
        case .wake: viewModel.showZapWakeBanner(); return true
        case .ignore: return true
        case .passThrough: return false
        }
    }

    @objc private func pageUpPressed() { _ = routeLiveZap(.pageUp) }
    @objc private func pageDownPressed() { _ = routeLiveZap(.pageDown) }
    #endif

    private func upPressed() {
        // A latched scan keeps the bar up and the focus on it until it lands or is thrown away.
        if viewModel.isScanLatched { return }
        #if os(tvOS)
        if routeLiveZap(.up) { return }
        #endif
        upNavigate()
    }

    private func upNavigate() {
        // Focus stays on the bar while a thumbnail waits for Select or Back.
        if viewModel.isSeekBrowsing { return }
        if viewModel.isSubtitleDeletePromptVisible { return }
        if viewModel.subtitleSearchVisible { viewModel.subtitleSearchMoveUp(); return }
        if viewModel.errorMessage != nil { return }
        // Stats panel: step the section cursor (advanceStatsCursor skips unrendered anchors, see availableStatsSectionIndices).
        if statsOverlayCapturesPresses {
            advanceStatsCursor(by: -1)
            return
        }
        if viewModel.isDropdownOpen {
            moveDropdownHighlight(by: -1)
        } else if viewModel.showControls {
            switch viewModel.controlsFocus {
            case .progressBar:
                // Live: Up lands on the leftmost rendered control, whichever that is for this channel.
                // Reading the same order the bar renders from is what keeps the two in step.
                if viewModel.isLiveSession {
                    if let first = viewModel.liveTransportFocusOrder.first {
                        viewModel.controlsFocus = first
                    }
                    viewModel.scheduleControlsHide()
                    break
                }
                // Read the rendered order rather than restate its gates: this used to be a hand-written
                // chain that had to be kept in step with two other copies, and drifting from them is
                // how Up lands on a button that is not on screen. With every control hidden
                // (Sodalite#194) there is nothing above the bar, so focus stays on it.
                let landing = viewModel.isQuietTransport
                    ? PlayerViewModel.barLanding(in: viewModel.barFocusOrder, last: viewModel.lastMenuButton)
                    : PlayerViewModel.upLanding(in: viewModel.transportFocusOrder)
                if let landing {
                    viewModel.controlsFocus = landing
                }
                viewModel.scheduleControlsHide()
            case .restartButton, .skipSegmentButton, .nextEpisodeButton, .chapterButton, .episodeButton, .audioButton, .subtitleButton, .qualityButton, .speedButton, .pictureButton, .upscaleButton, .pipButton, .multiviewButton, .infoButton, .returnToLiveButton, .moreButton:
                viewModel.scheduleControlsHide()
            }
        } else {
            viewModel.showControlsTemporarily()
        }
    }

    #if os(tvOS)
    /// Sodalite#167: a thumb resting on the clickpad lands on Up's reveal from hidden.
    private func surfaceRested() {
        // A thumb on the way to Play/Pause must not raise the bar: a tap, Select or an arrow does.
        guard !viewModel.isQuietTransport else { return }
        surfaceTouched()
    }

    /// A light tap on the clickpad brings the bar, and playback goes on.
    private func surfaceTouched() {
        guard !viewModel.isNextUpVisible, SiriRemoteRestingTouch.revealsTransport(
            showControls: viewModel.showControls,
            overlayCapturesInput: viewModel.isSubtitleDeletePromptVisible || viewModel.subtitleSearchVisible
                || viewModel.errorMessage != nil || statsOverlayCapturesPresses || viewModel.isDropdownOpen,
            nextEpisodePromptVisible: viewModel.showNextEpisodeOverlay
        ) else { return }
        viewModel.showControlsTemporarily()
    }
    #endif

    #if os(tvOS)
    /// Turning the ring moves through a stored title while the bar is up and the timeline has the focus.
    private var ringSeeks: Bool {
        viewModel.preferences.ringSensitivity != .off && !viewModel.isLiveSession
            && viewModel.showControls && viewModel.controlsFocus == .progressBar
            && !viewModel.isDropdownOpen && !viewModel.isNextUpVisible && viewModel.errorMessage == nil
            && !viewModel.isSubtitleDeletePromptVisible && !viewModel.subtitleSearchVisible
            && !statsOverlayCapturesPresses
    }

    private func ringChanged(_ event: RingGesture.Event) {
        switch event {
        case .began: viewModel.remoteSeekSwipeBegan()
        case .turned(let turns): viewModel.browse(byTurns: turns)
        case .ended: viewModel.scrubPanEnded()
        case .none: break
        }
    }
    #endif

    private func downPressed() {
        if viewModel.isScanLatched { return }
        #if os(tvOS)
        if routeLiveZap(.down) { return }
        #endif
        downNavigate()
    }

    private func downNavigate() {
        if viewModel.isSeekBrowsing { return }
        if viewModel.isSubtitleDeletePromptVisible { return }
        if viewModel.subtitleSearchVisible { viewModel.subtitleSearchMoveDown(); return }
        if viewModel.errorMessage != nil { return }
        if statsOverlayCapturesPresses {
            advanceStatsCursor(by: 1)
            return
        }
        if viewModel.isDropdownOpen {
            moveDropdownHighlight(by: 1)
        } else if viewModel.showControls {
            if viewModel.controlsFocus != .progressBar {
                viewModel.controlsFocus = .progressBar
                viewModel.scheduleControlsHide()
            } else {
                viewModel.hideControls()
            }
        } else {
            viewModel.showControlsTemporarily()
        }
    }

    // MARK: - Dropdown highlight navigation (tvOS arrow presses)

    private func moveDropdownHighlight(by offset: Int) {
        switch viewModel.trackDropdown {
        case .chapter(let idx):
            let count = viewModel.chapters.count
            guard count > 0 else { return }
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .chapter(highlighted: newIdx)
        case .episode(let idx):
            let count = viewModel.seasonEpisodes.count
            guard count > 0 else { return }
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .episode(highlighted: newIdx)
        case .audio(let idx):
            let count = viewModel.audioMenuRows.count
            guard count > 0 else { return }
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .audio(highlighted: newIdx)
        case .subtitle(let idx):
            let count = viewModel.subtitleMenuRows.count
            guard count > 0 else { return }
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .subtitle(highlighted: newIdx)
        case .secondarySubtitle(let idx):
            // Back + Off + candidate streams
            let count = viewModel.secondarySubtitleCandidates.count + 2
            guard count > 0 else { return }
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .secondarySubtitle(highlighted: newIdx)
        case .speed(let idx):
            let count = PlayerViewModel.speedOptions.count
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .speed(highlighted: newIdx)
        case .quality(let idx):
            let count = viewModel.pickerQualities.count
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .quality(highlighted: newIdx)
        case .picture(let idx):
            let count = PlaybackPreferences.PictureMode.allCases.count
            let newIdx = max(0, min(count - 1, idx + offset))
            viewModel.trackDropdown = .picture(highlighted: newIdx)
        case .menu:
            viewModel.moveInMenu(by: offset, isNewPress: true)
        case .none:
            break
        }
    }

    func dismissPlayer() {
        #if os(iOS)
        // Ended from elsewhere (a session given up after a long stay away) with the window still open.
        if usesOwnPiP, pipController.isActive, PiPSessionCoordinator.shared.owns(self) {
            pipActive = false
            pipController.stop()
        }
        // End the orientation session before the dismissal starts. The mask itself stays in force until
        // the modal is off screen, so this VC and the app root keep agreeing on an orientation for the
        // whole transition (a disagreement there stalls the rotation, leaving the video black + the modal up).
        PlayerOrientation.unlock(session: orientationSession)
        viewModel.stopVolumeObservation()
        #endif
        let stops = mode.stopsOnDismiss && !handingOff
        unbindForDismissal(path: "dismissPlayer", stops: stops)
        // A tile's full screen: Back returns to the grid with the tile still playing. A handed-off
        // controller was already given away, its dismiss belongs to the coordinator.
        guard stops else {
            detached = true
            if !handingOff { onDismiss() }
            // The coordinator may be zooming back to the grid, or waiting for the zoom in to land first.
            if presentingViewController != nil, !isBeingDismissed, !isBeingPresented { dismiss(animated: false) }
            return
        }
        // stopPlayback fire-and-forgets the reportStop call (DrHurt #12); called inline so synchronous teardown finishes before onDismiss and the back press hits the dismiss animation immediately.
        viewModel.stopPlayback()
        PlayerHostDiagnostics.noteAftermath("stop")
        onDismiss()
        PiPSessionCoordinator.shared.playerDidDismiss(self)
        // Fallback: if the host-driven dismiss above did not take (a stale captured launcher host after a
        // tvOS PiP restore, or a stale host reference on iOS), dismiss self via its real presenter.
        if presentingViewController != nil { dismiss(animated: false) }
    }

    // MARK: - Pan (Touchpad Scrubbing)

    private var lastDropdownStep: CGFloat = 0
    private var panAxis: PlayerPanAxis = .undetermined
    private var verticalStepFired = false
    private var horizontalStepFired = false
    private var scrubCommitted = false
    /// A turn of the ring took this touch, so the swipe in it means nothing.
    private var panBelongsToRing = false
    /// The swipe is waiting to hear whether the touch is a turn of the ring.
    private var panWaitsForRing = false

    /// Vertical travel (pt) to fire up/down, one fire per gesture (single-shot like arrow keys).
    private static let verticalFireThreshold: CGFloat = 150
    /// Horizontal travel (pt) to fire left/right for transport-button nav (not scrubbing).
    private static let horizontalFireThreshold: CGFloat = 150
    /// Min velocity (pt/s) for a step-firing pan to count as intentional; filters resting-finger drift that accumulates past the distance threshold and steals focus (real swipes are >1000 pt/s).
    private static let stepMinVelocity: CGFloat = 400
    /// Min velocity (pt/s) for a horizontal pan to commit to scrubbing; lower than stepMinVelocity so a slow deliberate drag still scrubs while resting-finger drift doesn't. Initial-commit gate only.
    private static let scrubCommitMinVelocity: CGFloat = 200
    /// Travel (pt) before a swipe pauses a stored title and moves the thumbnail.
    private static let browseSwipeThreshold: CGFloat = 120
    /// Touchpad travel (pt) per dropdown item (cumulative-translation nav). Kept well above verticalFireThreshold (150) because indirect touches over-report translation, so a flick at 120pt jumped 3-4 rows.
    private static let dropdownStepSize: CGFloat = 300

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        if viewModel.isNextUpVisible { return }
        // Error screen and subtitle delete prompt: one horizontal swipe = one step between their buttons, like
        // a click. Without this the error screen's swipe fell through to the scrub branch below and the
        // prompt swallowed it, so only clicks moved the highlight.
        if viewModel.errorMessage != nil || viewModel.isSubtitleDeletePromptVisible {
            switch gesture.state {
            case .began:
                panAxis = .undetermined
                horizontalStepFired = false
            case .changed:
                let t = gesture.translation(in: view)
                if panAxis == .undetermined {
                    panAxis = PlayerPanAxis.resolve(translation: t)
                }
                let v = gesture.velocity(in: view)
                guard panAxis == .horizontal, !horizontalStepFired,
                      abs(t.x) >= Self.horizontalFireThreshold,
                      abs(v.x) >= Self.stepMinVelocity
                else { break }
                horizontalStepFired = true
                if t.x < 0 { leftPressed() } else { rightPressed() }
            case .ended, .cancelled:
                panAxis = .undetermined
                horizontalStepFired = false
            default:
                break
            }
            return
        }
        // Subtitle search overlay: swipes route through the arrow-key @objc handlers via the cumulative dropdownStepSize model (one step per item, no overshoot).
        if viewModel.subtitleSearchVisible {
            switch gesture.state {
            case .began:
                panAxis = .undetermined
                lastDropdownStep = 0
            case .changed:
                let t = gesture.translation(in: view)
                if panAxis == .undetermined {
                    panAxis = PlayerPanAxis.resolve(translation: t)
                }
                guard panAxis != .undetermined else { break }
                let delta = panAxis == .horizontal ? t.x : t.y
                let currentStep = (delta / Self.dropdownStepSize).rounded(.towardZero)
                if currentStep != lastDropdownStep {
                    let steps = Int(currentStep - lastDropdownStep)
                    let forward = steps > 0
                    for _ in 0..<abs(steps) {
                        if panAxis == .horizontal {
                            forward ? rightPressed() : leftPressed()
                        } else {
                            forward ? downNavigate() : upNavigate()
                        }
                    }
                    lastDropdownStep = currentStep
                }
            case .ended, .cancelled:
                panAxis = .undetermined
                lastDropdownStep = 0
            default:
                break
            }
            return
        }
        // Stats overlay: vertical swipes step the section cursor, horizontal swipes are swallowed so they don't scrub behind the panel.
        if statsOverlayCapturesPresses {
            switch gesture.state {
            case .began:
                panAxis = .undetermined
                verticalStepFired = false
                scrubCommitted = false
            case .changed:
                let t = gesture.translation(in: view)
                if panAxis == .undetermined {
                    panAxis = PlayerPanAxis.resolve(translation: t)
                }
                if panAxis == .vertical, !verticalStepFired {
                    let v = gesture.velocity(in: view)
                    if abs(t.y) >= Self.verticalFireThreshold,
                       abs(v.y) >= Self.stepMinVelocity {
                        verticalStepFired = true
                        if t.y < 0 { upNavigate() } else { downNavigate() }
                    }
                }
                // Horizontal axis swallowed: overlay has no left/right nav.
            case .ended, .cancelled:
                panAxis = .undetermined
                verticalStepFired = false
                scrubCommitted = false
            default:
                break
            }
            return
        }

        if viewModel.isDropdownOpen {
            // Vertical swipe navigates dropdown; cumulative translation / dropdownStepSize = items, prevents over-scroll on fast swipes.
            switch gesture.state {
            case .began:
                lastDropdownStep = 0
                panAxis = .undetermined
                horizontalStepFired = false
            case .changed:
                let t = gesture.translation(in: view)
                let ty = t.y
                // The Apple TV menus also go sideways: tabs and values, one per swipe.
                if viewModel.menu != nil {
                    if panAxis == .undetermined { panAxis = PlayerPanAxis.resolve(translation: t) }
                    if panAxis == .horizontal {
                        guard !horizontalStepFired, !swipeFollowsPress, abs(t.x) >= navigationSwipeThreshold,
                              abs(gesture.velocity(in: view).x) >= navigationSwipeVelocity else { break }
                        horizontalStepFired = true
                        viewModel.stepInMenu(by: t.x < 0 ? -1 : 1)
                        break
                    }
                    // A thumb that slides while it clicks must not move twice.
                    if swipeFollowsPress {
                        gesture.setTranslation(.zero, in: view)
                        lastDropdownStep = 0
                        break
                    }
                    #if os(tvOS)
                    let reached = CGFloat(TransportPressDown.swipeSteps(ty))
                    if reached != lastDropdownStep {
                        viewModel.moveInMenu(by: Int(reached - lastDropdownStep))
                        lastDropdownStep = reached
                    }
                    #endif
                    break
                }
                let stepSize = Self.dropdownStepSize
                let currentStep = (ty / stepSize).rounded(.towardZero)
                if currentStep != lastDropdownStep {
                    let steps = Int(currentStep - lastDropdownStep)
                    moveDropdownHighlight(by: steps)
                    lastDropdownStep = currentStep
                }
            case .ended, .cancelled:
                lastDropdownStep = 0
                panAxis = .undetermined
                horizontalStepFired = false
            default:
                break
            }
            return
        }

        // Lock pan to a dominant axis. Vertical = arrow-key nav. Horizontal conditional: scrub when progress bar focused or controls hidden, else single-shot left/right between transport buttons.
        let horizontalScrubs =
            !viewModel.showControls
            || viewModel.controlsFocus == .progressBar
        // Sodalite#114: with touchpad scrubbing off the horizontal swipe is inert. Deliberately a
        // second gate rather than folding it into horizontalScrubs, which would drop the swipe into
        // the button-nav branch below and turn the gesture the user switched off into a skip.
        let panScrubs = horizontalScrubs && viewModel.preferences.touchpadScrubbing

        #if os(tvOS)
        if gesture.state == .began { panBelongsToRing = false; panWaitsForRing = false }
        if remoteSurface.ringIsTurning { panBelongsToRing = true }
        if panBelongsToRing { return }
        if gesture.state == .changed, !scrubCommitted, !verticalStepFired, remoteSurface.ringMayTurn {
            panWaitsForRing = true
            return
        }
        // A short flick along the ring can end before the wait does, and still means up or down.
        if gesture.state == .ended, panWaitsForRing {
            let t = gesture.translation(in: view)
            if PlayerPanAxis.resolve(translation: t) == .vertical, !swipeFollowsPress,
               abs(t.y) >= navigationSwipeThreshold,
               abs(gesture.velocity(in: view).y) >= navigationSwipeVelocity {
                if t.y < 0 { upNavigate() } else { downNavigate() }
            }
        }
        panWaitsForRing = false
        #endif

        switch gesture.state {
        case .began:
            panAxis = .undetermined
            verticalStepFired = false
            horizontalStepFired = false
            scrubCommitted = false
        case .changed:
            let t = gesture.translation(in: view)

            if panAxis == .undetermined {
                panAxis = PlayerPanAxis.resolve(translation: t)
            }

            switch panAxis {
            case .horizontal:
                if horizontalScrubs {
                    guard panScrubs else { return }
                    if !scrubCommitted {
                        let v = gesture.velocity(in: view)
                        guard abs(v.x) >= Self.scrubCommitMinVelocity else { return }
                        // On a stored title a swipe pauses, so a thumb sliding into a click must not count.
                        guard viewModel.isLiveSession || abs(t.x) >= Self.browseSwipeThreshold else { return }
                        scrubCommitted = true
                        viewModel.remoteSeekSwipeBegan()
                        // Zero out pre-commit drift so the first scrub frame starts at 0, not the sub-threshold offset.
                        gesture.setTranslation(.zero, in: view)
                        return
                    }
                    let width = max(view.bounds.width, 1)
                    viewModel.scrub(delta: t.x / width)
                } else {
                    let v = gesture.velocity(in: view)
                    guard !horizontalStepFired, !swipeFollowsPress,
                          abs(t.x) >= navigationSwipeThreshold,
                          abs(v.x) >= navigationSwipeVelocity
                    else { return }
                    horizontalStepFired = true
                    if t.x < 0 { leftPressed() } else { rightPressed() }
                }
            case .vertical:
                let v = gesture.velocity(in: view)
                guard !verticalStepFired, !swipeFollowsPress,
                      abs(t.y) >= navigationSwipeThreshold,
                      abs(v.y) >= navigationSwipeVelocity
                else { return }
                verticalStepFired = true
                if t.y < 0 { upNavigate() } else { downNavigate() }
            case .undetermined:
                break
            }
        case .ended, .cancelled:
            // Only finalise when actually scrubbing; horizontal-into-nav never touched the timeline,
            // and neither did a swipe with scrubbing switched off. Without the second half a swipe
            // landing inside a press-skip's commit idle would park that skip on a discard timer.
            if panAxis == .horizontal && panScrubs {
                viewModel.scrubPanEnded()
            }
            panAxis = .undetermined
            verticalStepFired = false
            horizontalStepFired = false
            scrubCommitted = false
        default:
            break
        }
    }

}
#endif
