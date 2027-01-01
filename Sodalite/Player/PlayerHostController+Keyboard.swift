#if os(iOS)
import UIKit

// MARK: - Hardware keyboard (iPad)

/// Space and the arrow keys drive the same transport the touch controls and the Siri Remote drive,
/// so the user's skip interval, the live policy and the scrub preview all apply (AetherEngine #367).
///
/// Claiming them is not optional. AVPlayerViewController carries its own keyboard transport on
/// iPadOS (Space toggles, arrows jump a fixed 15 s), and measurement showed it survives both halves
/// of our AVKit suppression: disabling every AVKit gesture recognizer and hiding the chrome leaves
/// the keys working. That handling drives `self.player` directly, so it ignores the configured skip
/// interval, moves the playhead with no visible chrome to show it, bypasses the view model that owns
/// scrub preview and progress reporting, and does nothing at all on the software (dav1d) path, where
/// there is no AVPlayer bound. Forwarding only the presses we do not handle is what displaces it:
/// AVKit acts on the press reaching `super`, so a swallowed press is a press it never sees.
extension PlayerHostController {

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = presses.filter { !handleKeyboardKeyDown($0) }
        guard !unhandled.isEmpty else { return }
        super.pressesBegan(unhandled, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = presses.filter { !handleKeyboardKeyUp($0) }
        guard !unhandled.isEmpty else { return }
        super.pressesEnded(unhandled, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = presses.filter { !handleKeyboardKeyCancelled($0) }
        guard !unhandled.isEmpty else { return }
        super.pressesCancelled(unhandled, with: event)
    }

    /// Drop a spool that has no key holding it any more (dismissal, backgrounding).
    func endKeyboardTransport() {
        keyboardHoldTask?.cancel()
        keyboardHoldTask = nil
        performKeyboard(keyboardTransport.cancel())
    }

    // MARK: - Edges

    private func handleKeyboardKeyDown(_ press: UIPress) -> Bool {
        if swallowsVerticalArrow(press) { return true }
        guard let key = keyboardTransportKey(for: press) else { return false }
        guard keyboardOwnsTransport else {
            LogTap.shared.note("[Keyboard] \(key) ignored, an overlay owns the input")
            return keyboardSwallowsPress
        }
        performKeyboard(keyboardTransport.keyDown(key), holdKey: key)
        return true
    }

    private func handleKeyboardKeyUp(_ press: UIPress) -> Bool {
        if swallowsVerticalArrow(press) { return true }
        guard let key = keyboardTransportKey(for: press) else { return false }
        keyboardHoldTask?.cancel()
        keyboardHoldTask = nil
        guard keyboardOwnsTransport else { return keyboardSwallowsPress }
        performKeyboard(keyboardTransport.keyUp(key))
        return true
    }

    private func handleKeyboardKeyCancelled(_ press: UIPress) -> Bool {
        guard keyboardTransportKey(for: press) != nil else { return false }
        endKeyboardTransport()
        return true
    }

    /// Up and down do nothing in the touch player, and would reach Apple's own controls otherwise.
    private func swallowsVerticalArrow(_ press: UIPress) -> Bool {
        guard viewModel.usesPhonePlayer, keyboardSwallowsPress, let code = press.key?.keyCode else { return false }
        return code == .keyboardUpArrow || code == .keyboardDownArrow
    }

    /// Modifier combinations belong to the system and to menu shortcuts, so only the bare key counts.
    private func keyboardTransportKey(for press: UIPress) -> KeyboardTransportKey? {
        guard let key = press.key, key.modifierFlags.isEmpty else { return nil }
        switch key.keyCode {
        case .keyboardSpacebar: return .space
        case .keyboardLeftArrow: return .leftArrow
        case .keyboardRightArrow: return .rightArrow
        default: return nil
        }
    }

    /// While a menu, prompt or error screen is up the transport is not what these keys should move.
    /// The subtitle search is the exception: it owns a text field, so its presses stay with it.
    private var keyboardOwnsTransport: Bool {
        !viewModel.subtitleSearchVisible
            && !viewModel.isSubtitleDeletePromptVisible
            && !viewModel.isDropdownOpen
            && !viewModel.showStatsOverlay
            && viewModel.errorMessage == nil
    }

    /// Behind an overlay the press is still ours to eat, otherwise AVKit's own handling would seek
    /// the player blind while the user is reading a menu. The subtitle search keeps its keys.
    private var keyboardSwallowsPress: Bool {
        !viewModel.subtitleSearchVisible
    }

    // MARK: - Named keys

    /// The keys that do one thing each. They have names, so the list iPadOS shows while Command is held has them too.
    override var keyCommands: [UIKeyCommand]? {
        guard viewModel.usesPhonePlayer, PhoneLayout.isPad, keyboardSwallowsPress else { return super.keyCommands }
        let commands = [
            UIKeyCommand(title: String(localized: "player.key.fill"), action: #selector(keyFill), input: "f"),
            UIKeyCommand(title: String(localized: "player.key.mute"), action: #selector(keyMute), input: "m"),
            UIKeyCommand(title: String(localized: "common.back"), action: #selector(keyEscape), input: UIKeyCommand.inputEscape),
        ]
        for command in commands {
            command.wantsPriorityOverSystemBehavior = true
            command.repeatBehavior = .nonRepeatable
        }
        // Before Apple's own, whose Escape would close the film from inside a menu.
        let inputs = commands.map(\.input)
        return commands + (super.keyCommands ?? []).filter { !inputs.contains($0.input) || !$0.modifierFlags.isEmpty }
    }

    @objc private func keyFill() {
        guard keyboardOwnsTransport, viewModel.phoneLayout?.allowsFill == true else { return }
        viewModel.selectPictureMode(viewModel.pictureMode == .fill ? .original : .fill)
    }

    @objc private func keyMute() {
        guard viewModel.errorMessage == nil else { return }
        viewModel.toggleMute()
    }

    /// One step back: out of a menu or a prompt first, then out of the film.
    @objc private func keyEscape() {
        if viewModel.isSubtitleDeletePromptVisible { return }
        if viewModel.isDropdownOpen { return viewModel.leaveMenu() }
        if viewModel.showStatsOverlay { viewModel.showStatsOverlay = false; return }
        dismissPlayer()
    }

    // MARK: - Actions

    private func performKeyboard(_ action: KeyboardTransportAction, holdKey: KeyboardTransportKey? = nil) {
        if action != .none {
            LogTap.shared.note("[Keyboard] \(action)")
        }
        switch action {
        case .togglePlayPause:
            viewModel.togglePlayPause()
        case .armHold(let direction):
            armKeyboardHold(direction: direction, key: holdKey)
        case .beginContinuousSeek(let direction):
            viewModel.beginContinuousSeek(direction: direction)
        case .jump(let direction):
            // Committing variant: the remote's jump parks a preview for Select to confirm, and a
            // keyboard has no Select, so the same call would look like a skip that never seeks.
            viewModel.skipByConfiguredInterval(direction: direction)
        case .endContinuousSeek:
            // Release IS the commit for the same reason. With instant skip on, endContinuousSeek has
            // already committed and the second call is a no-op.
            viewModel.endContinuousSeek()
            viewModel.commitScrub()
        case .none:
            break
        }
    }

    /// The keyboard gives edges, not gestures, so the hold threshold the remote gets from
    /// `UILongPressGestureRecognizer` is a timer here. It is cancelled by both later edges, so a
    /// press that ends first stays a tap.
    private func armKeyboardHold(direction: Int, key: KeyboardTransportKey?) {
        guard let key else { return }
        keyboardHoldTask?.cancel()
        keyboardHoldTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(KeyboardTransportState.holdThreshold))
            guard !Task.isCancelled, let self else { return }
            self.keyboardHoldTask = nil
            self.performKeyboard(self.keyboardTransport.holdThresholdElapsed(for: key))
        }
    }
}
#endif
