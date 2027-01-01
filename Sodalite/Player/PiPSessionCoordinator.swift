#if os(tvOS) || os(iOS)
import UIKit

/// Pure PiP session lifecycle (unit-tested): what to do with the retained player session on each event.
enum PiPSessionMachine {
    /// `inline` and `returning` are the iPhone's window that started by leaving the app: the player page
    /// stays up behind it, so coming back needs no new presentation. Apple TV never enters them.
    enum State: Equatable { case idle, active, restoring, inline, returning }
    enum Event: Equatable {
        case begin, restoreRequested, didStop, preempt, playerDismissed
        case beginInline, returnedToApp, startFailed
    }
    enum Effect: Equatable {
        case none
        case represent            // re-present the retained VC (restore-to-fullscreen)
        case continueFullscreen   // restore finished: clear PiP flags, release ownership, playback continues
        case closeSession         // PiP window closed: stopPlayback + release
        case stopPiPAndClose      // preemption: close the PiP window, stopPlayback + release
        case releaseRefs          // VC dismissed itself after a restore: release only
        case stopWindow           // back in the app with the page still up: the window goes back into it
        case answerRestore        // the page is already on screen, nothing to present
        case closePage            // window closed over a page that is still up: close that page too
        case stopPiPAndClosePage  // preemption with the page still up
        case reopenPlayer         // the window never opened after the page had left: bring the page back
    }

    static func transition(_ state: State, _ event: Event) -> (State, Effect) {
        switch (state, event) {
        case (.idle, .begin): return (.active, .none)
        case (.active, .begin), (.restoring, .begin): return (.active, .none)
        case (.active, .restoreRequested): return (.restoring, .represent)
        case (.restoring, .restoreRequested): return (.restoring, .none)
        case (.restoring, .didStop): return (.idle, .continueFullscreen)
        case (.active, .didStop): return (.idle, .closeSession)
        case (.active, .preempt), (.restoring, .preempt): return (.idle, .stopPiPAndClose)
        case (.idle, .preempt): return (.idle, .none)
        case (_, .playerDismissed): return (.idle, .releaseRefs)
        case (.idle, .restoreRequested), (.idle, .didStop): return (.idle, .none)

        case (_, .beginInline): return (.inline, .none)
        case (.inline, .begin), (.returning, .begin): return (.active, .none)
        case (.inline, .returnedToApp): return (.returning, .stopWindow)
        // A window the button started stays a window.
        case (_, .returnedToApp): return (state, .none)
        // Stopping the window from code asks for a restore as well, so both ways in end up here.
        case (.inline, .restoreRequested), (.returning, .restoreRequested): return (.returning, .answerRestore)
        case (.returning, .didStop): return (.idle, .continueFullscreen)
        case (.inline, .didStop): return (.idle, .closePage)
        case (.inline, .preempt), (.returning, .preempt): return (.idle, .stopPiPAndClosePage)
        case (.active, .startFailed): return (.idle, .reopenPlayer)
        case (.inline, .startFailed): return (.idle, .continueFullscreen)
        case (_, .startFailed): return (state, .none)
        }
    }
}

/// What pressing Play means while a window is up (iPhone).
enum PiPPlayRequest: Equatable {
    /// Another title, another version of this one, or a queue: the window closes and the new one plays.
    case replace
    /// The title in the window: it goes back to full screen, from the start if that was asked for.
    case bringBack(fromStart: Bool)

    static func decide(
        requestedItemID: String, requestedSourceID: String?, startFromBeginning: Bool, isQueue: Bool,
        windowItemID: String?, windowSourceID: String?
    ) -> PiPPlayRequest {
        guard requestedItemID == windowItemID, !isQueue else { return .replace }
        if let requestedSourceID, let windowSourceID, !windowSourceID.isEmpty,
           requestedSourceID != windowSourceID { return .replace }
        return .bringBack(fromStart: startFromBeginning)
    }
}

/// Owns the player while its video lives in the system PiP window. The launchers hold the VC only weakly
/// and reset their bindings at PiP start, so without this owner the dismissed VC (and the session
/// reporting in its view model) would deallocate and the PiP window would die.
@MainActor
final class PiPSessionCoordinator {
    static let shared = PiPSessionCoordinator()

    private(set) var activePlayer: PlayerHostController?
    private(set) var activeViewModel: PlayerViewModel?
    private var state: PiPSessionMachine.State = .idle
    /// Held between restoreRequested and the settled re-present so AVKit gets its answer exactly once.
    private var pendingRestoreCompletion: ((Bool) -> Void)?

    var hasActiveSession: Bool { activePlayer != nil }

    func beginSession(player: PlayerHostController, viewModel: PlayerViewModel) {
        activePlayer = player
        activeViewModel = viewModel
        apply(event: .begin)
        PlayerModalPresence.notifyDidChange()
    }

    func restore(completion: @escaping (Bool) -> Void) {
        pendingRestoreCompletion = completion
        apply(event: .restoreRequested)
    }

    func handleDidStop() { apply(event: .didStop) }

    #if os(iOS)
    private var returnObserver: NSObjectProtocol?

    func owns(_ player: PlayerHostController) -> Bool { player === activePlayer }

    /// The window started by leaving the app: the page stays presented and takes the picture back.
    func beginInlineSession(player: PlayerHostController, viewModel: PlayerViewModel) {
        activePlayer = player
        activeViewModel = viewModel
        apply(event: .beginInline)
        // Not willEnterForeground: a stop that early is ignored without an error, and the window stays.
        returnObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.appIsBack() }
        }
        PlayerModalPresence.notifyDidChange()
    }

    func handleStartFailed() { apply(event: .startFailed) }

    /// The start animation finished. Back in the app before it did, the stop would have been ignored.
    func handleDidStart() {
        if UIApplication.shared.applicationState == .active { appIsBack() }
    }

    private func appIsBack() {
        // Asked too early, the window ignores it; `handleDidStart` asks again.
        guard activePlayer?.pipController.isActive == true else { return }
        apply(event: .returnedToApp)
    }

    /// Play on the title in the window: back to full screen instead of a second session.
    func bringBackIfPlaying(
        itemID: String, sourceID: String?, startFromBeginning: Bool, isQueue: Bool
    ) -> Bool {
        guard let activeViewModel, let activePlayer else { return false }
        guard case .bringBack(let fromStart) = PiPPlayRequest.decide(
            requestedItemID: itemID, requestedSourceID: sourceID,
            startFromBeginning: startFromBeginning, isQueue: isQueue,
            windowItemID: activeViewModel.item.id, windowSourceID: activeViewModel.mediaSourceID)
        else { return false }
        // Stopping asks for the restore, the same way the window's own button does.
        guard state == .active else { return true }
        if fromStart { activeViewModel.restartFromBeginning() }
        activePlayer.pipController.stop()
        return true
    }

    /// Closing the window over the Home Screen ends what kept the app running, so the position needs
    /// time of its own to reach the server.
    private func holdAppForStopReport() {
        guard UIApplication.shared.applicationState != .active else { return }
        final class Hold { var task = UIBackgroundTaskIdentifier.invalid; var token: NSObjectProtocol? }
        let hold = Hold()
        let end: @MainActor () -> Void = {
            if let token = hold.token { NotificationCenter.default.removeObserver(token) }
            hold.token = nil
            guard hold.task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(hold.task)
            hold.task = .invalid
        }
        hold.task = UIApplication.shared.beginBackgroundTask(withName: "pip-stop-report") {
            MainActor.assumeIsolated { end() }
        }
        hold.token = NotificationCenter.default.addObserver(
            forName: .playbackProgressDidChange, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { end() } }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(20))
            end()
        }
    }
    #endif

    /// Second-video preemption, deep-link teardown: close the PiP window and end the session. Safe no-op when idle.
    func endActiveSession() { apply(event: .preempt) }

    /// The restored VC dismissed itself normally (Menu): drop our refs, playback teardown already ran.
    func playerDidDismiss(_ player: PlayerHostController) {
        guard player === activePlayer else { return }
        apply(event: .playerDismissed)
    }

    private func apply(event: PiPSessionMachine.Event) {
        let (next, effect) = PiPSessionMachine.transition(state, event)
        state = next
        switch effect {
        case .none:
            break
        case .represent:
            representRetainedPlayer()
        case .continueFullscreen:
            activePlayer?.pipDidEnd()
            release()
        case .closeSession:
            #if os(iOS)
            holdAppForStopReport()
            activePlayer?.letGoAfterPiP()
            #else
            activePlayer?.pipDidEnd()
            #endif
            activeViewModel?.stopPlayback()
            release()
        case .stopPiPAndClose:
            pendingRestoreCompletion?(false)
            pendingRestoreCompletion = nil
            activePlayer?.pipController.stop()
            #if os(iOS)
            holdAppForStopReport()
            activePlayer?.letGoAfterPiP()
            #else
            activePlayer?.pipDidEnd()
            #endif
            activeViewModel?.stopPlayback()
            release()
        case .releaseRefs:
            release()
        case .stopWindow, .answerRestore, .closePage, .stopPiPAndClosePage, .reopenPlayer:
            #if os(iOS)
            applyInline(effect)
            #endif
        }
    }

    #if os(iOS)
    private func applyInline(_ effect: PiPSessionMachine.Effect) {
        guard let player = activePlayer else { return }
        switch effect {
        case .stopWindow:
            player.pipController.stop()
        case .answerRestore:
            pendingRestoreCompletion?(true)
            pendingRestoreCompletion = nil
        case .closePage, .stopPiPAndClosePage:
            holdAppForStopReport()
            pendingRestoreCompletion?(false)
            pendingRestoreCompletion = nil
            if effect == .stopPiPAndClosePage { player.pipController.stop() }
            player.pipDidEnd()
            release()
            player.dismissPlayer()
        case .reopenPlayer:
            // No restore to answer, only the page to put back.
            pendingRestoreCompletion = { [weak self] _ in
                player.pipDidEnd()
                self?.release()
            }
            representRetainedPlayer()
        default:
            break
        }
    }
    #endif

    private func release() {
        #if os(iOS)
        if let returnObserver { NotificationCenter.default.removeObserver(returnObserver) }
        returnObserver = nil
        #endif
        activePlayer = nil
        activeViewModel = nil
        PlayerModalPresence.notifyDidChange()
    }

    /// Present the retained VC from the scene's settled top-most VC (same rationale as PlayerLauncherHostVC:
    /// presenting into a mid-transition chain fails), bounded to ~3s of polling.
    private func representRetainedPlayer(attempts: Int = 0) {
        guard let player = activePlayer, let completion = pendingRestoreCompletion else { return }
        guard let presenter = settledTopPresenter() else {
            guard attempts < 60 else {
                pendingRestoreCompletion = nil
                completion(false)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.representRetainedPlayer(attempts: attempts + 1)
            }
            return
        }
        pendingRestoreCompletion = nil
        #if os(iOS)
        player.prepareToReturnFromPiP()
        #endif
        presenter.present(player, animated: false) { completion(true) }
    }

    private func settledTopPresenter() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first
        // A multiview grid on top is a surface to restore over, not a second player.
        return PlayerLauncherHostVC.settledTopPresenter(in: window) { $0 is PlayerHostController }
    }
}
#endif
