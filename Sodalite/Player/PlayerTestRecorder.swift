#if os(tvOS)
import AetherEngine
import AVFoundation
import AVKit
import Combine
import Foundation
import Synchronization
import UIKit

/// Writes what a scripted player test needs to `Library/Caches/player-test.txt`. Exists only while
/// `PlayerTestMode` is on, and holds no titles, names or addresses.
///
/// Dropped frames and memory come from the engine's own once-a-second sample. Interruptions and the
/// moment the picture moves again are read off the player's clock, which stands still when sound or
/// picture does. That watch runs off the main thread, so it neither adds to a stall nor misses one.
@MainActor
final class PlayerTestRecorder {
    private let viewModel: PlayerViewModel
    private let log: PlayerTestLog
    private let watch: PlayerClockWatch
    private var subscriptions: Set<AnyCancellable> = []
    private let refresh = DisplayRefreshMonitor()
    private var refreshTask: Task<Void, Never>?
    private var itemID: String
    private var lastScreen = ""

    init?(viewModel: PlayerViewModel) {
        guard PlayerTestMode.isOn else { return nil }
        self.viewModel = viewModel
        itemID = viewModel.item.id
        log = PlayerTestLog.shared
        watch = PlayerClockWatch(log: log)
        log.note("item \(itemID)")
        observe()
        noteScreen()
        noteServerPosition("before")
        showNextUpIfAsked()
        watch.start()
    }

    /// The remote went down on a button.
    func press() { log.note("press") }

    func stop() {
        watch.stop()
        refreshTask?.cancel()
        refresh.stop()
        subscriptions.removeAll()
        noteServerPosition("after")
    }

    private func observe() {
        let engine = viewModel.player
        engine.$currentAVPlayer
            .sink { [watch] in watch.setPlayer($0) }
            .store(in: &subscriptions)
        engine.$playbackBackend
            .removeDuplicates()
            .sink { [log] in log.note("backend \($0)") }
            .store(in: &subscriptions)
        engine.$state
            .removeDuplicates()
            .sink { [weak self, log] state in
                // An error carries the server's own words.
                if case .error = state { log.note("state error") } else { log.note("state \(state)") }
                if state == .playing { self?.readRefreshRate() }
            }
            .store(in: &subscriptions)
        engine.seekEvents
            .sink { [log, watch] event in
                switch event.outcome {
                case .began:
                    watch.seekBegan()
                    log.note("seek began id=\(event.id) target=\(event.target)")
                case .landed(let rendered):
                    log.note("seek landed id=\(event.id) at=\(rendered)")
                    watch.seekLanded()
                case .stalled: log.note("seek stalled id=\(event.id)")
                case .superseded: log.note("seek superseded id=\(event.id)")
                case .rejected: log.note("seek rejected id=\(event.id)")
                }
            }
            .store(in: &subscriptions)
        engine.diagnostics.$liveTelemetry
            .compactMap { $0 }
            .sink { [log] sample in
                let dropped = sample.droppedFrameCount.map(String.init) ?? "none"
                let ahead = sample.forwardBufferSeconds.map { String(format: "%.1f", $0) } ?? "none"
                log.note("sample dropped=\(dropped) mb=\(sample.rssMb) ahead=\(ahead)")
            }
            .store(in: &subscriptions)
    }

    /// What is on screen, so a scripted walk can prove that it was where it thinks it was.
    private func noteScreen() {
        let line = withObservationTracking {
            "bar=\(viewModel.showControls) focus=\(viewModel.controlsFocus) menu=\(viewModel.trackDropdown) "
                + "browsing=\(viewModel.isSeekBrowsing) next=\(viewModel.showNextEpisodeOverlay)"
        } onChange: { [weak self] in
            Task { @MainActor in self?.noteScreen() }
        }
        guard line != lastScreen else { return }
        lastScreen = line
        log.note("screen \(line)")
    }

    /// `-playerTestNextUp 30`: the next episode screen that many seconds into any title, films too,
    /// with the title itself as the successor. Shows how each kind of picture takes the shrinking.
    private func showNextUpIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-playerTestNextUp"), arguments.indices.contains(at + 1),
              let seconds = Double(arguments[at + 1]) else { return }
        Task { [weak self] in
            while self?.viewModel.hasStartedPlaying == false { try? await Task.sleep(for: .milliseconds(200)) }
            self?.viewModel.hasFetchedNextEpisode = true
            self?.viewModel.nextEpisode = self?.viewModel.item
            self?.viewModel.hasWarmedSuccessor = true
            self?.noteDisplay("start")
            try? await Task.sleep(for: .seconds(seconds))
            self?.noteDisplay("before")
            self?.viewModel.showNextEpisodeOverlay = true
            self?.viewModel.startNextEpisodeCountdown(from: 60)
            try? await Task.sleep(for: .seconds(4))
            self?.noteDisplay("small")
            while self?.viewModel.isNextUpVisible == true { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .seconds(3))
            self?.noteDisplay("after")
        }
    }

    /// Whether the TV is still in the picture's own mode.
    private func noteDisplay(_ moment: String) {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.windows.first
        else { return }
        let screen = window.screen
        log.note("display \(moment) format=\(viewModel.videoFormat) headroom=\(String(format: "%.2f", screen.currentEDRHeadroom)) "
            + "potential=\(String(format: "%.2f", screen.potentialEDRHeadroom)) switching=\(window.avDisplayManager.isDisplayModeSwitchInProgress) "
            + "hz=\(screen.maximumFramesPerSecond)")
    }

    /// The rate the screen runs at during this title. Read once, then the display link goes away.
    private func readRefreshRate() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            self?.refresh.start()
            try? await Task.sleep(for: .seconds(3.5))
            guard let self, !Task.isCancelled else { return }
            log.note("screen hz=\(refresh.refreshRate.map { String(format: "%.3f", $0) } ?? "none")")
            refresh.stop()
        }
    }

    /// What the server holds for the title, so a run can prove that it changed nothing.
    private func noteServerPosition(_ moment: String) {
        guard let service = viewModel.itemService as? UserItemDataServing else {
            log.note("server \(moment) unknown")
            return
        }
        let itemID = itemID, userID = viewModel.userID, log = log
        Task {
            // Late enough for a report that should not have gone out to have arrived.
            if moment == "after" { try? await Task.sleep(for: .seconds(3)) }
            guard let data = try? await service.userData(itemID: itemID, userID: userID) else {
                log.note("server \(moment) unknown")
                return
            }
            log.note("server \(moment) ticks=\(data.playbackPositionTicks ?? 0) played=\(data.played ?? false) "
                + "count=\(data.playCount ?? 0) last=\(data.lastPlayedDate ?? "never")")
        }
    }
}

/// Appends lines, each with the time in seconds since 1970, from any thread.
nonisolated final class PlayerTestLog: Sendable {
    static let shared = PlayerTestLog()
    private let queue = DispatchQueue(label: "player-test-log", qos: .utility)
    private let url = URL.cachesDirectory.appending(path: "player-test.txt")

    private init() {
        // Each launch starts a new file, so a run can never be read as the one before it.
        queue.async { [url] in try? Data().write(to: url) }
        note("reporting off")
    }

    func note(_ line: String) {
        let text = String(format: "%.3f ", Date().timeIntervalSince1970) + line + "\n"
        queue.async { [url] in
            guard let handle = try? FileHandle(forWritingTo: url) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
        }
    }
}

/// Reads AVPlayer's clock 50 times a second and notes when it stood still although it should have run.
nonisolated private final class PlayerClockWatch: Sendable {
    private struct State {
        var player: AVPlayer?
        var seeking = false
        var landed = false
    }

    private let state = Mutex(State())
    private let task = Mutex<Task<Void, Never>?>(nil)
    private let log: PlayerTestLog

    init(log: PlayerTestLog) { self.log = log }

    func setPlayer(_ player: AVPlayer?) { state.withLock { $0.player = player } }
    func seekBegan() { state.withLock { $0.seeking = true; $0.landed = false } }
    func seekLanded() { state.withLock { $0.landed = true } }

    func stop() { task.withLock { $0?.cancel(); $0 = nil } }

    func start() {
        let running = Task.detached(priority: .userInitiated) { [weak self] in
            var tracker = ClockGapTracker()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20), tolerance: .milliseconds(2))
                guard let self else { return }
                let now = state.withLock { $0 }
                guard let player = now.player else { tracker.reset(); continue }
                let time = player.currentTime().seconds
                let result = tracker.add(host: ProcessInfo.processInfo.systemUptime, clock: time,
                                         rate: Double(player.rate), seeking: now.seeking)
                if now.seeking, now.landed, result.advanced {
                    state.withLock { $0.seeking = false; $0.landed = false }
                    log.note("moving at=\(time)")
                }
                if let gap = result.finishedGap { log.note(String(format: "gap ms=%.0f", gap * 1000)) }
            }
        }
        task.withLock { $0?.cancel(); $0 = running }
    }
}

/// Decides from two readings of the clock whether it ran. Apart from the timer, so it can be tested.
nonisolated struct ClockGapTracker {
    /// Shorter than this is the reading's own jitter.
    static let shortest = 0.06

    private var last: (host: Double, clock: Double)?
    private var gap = 0.0

    mutating func reset() { last = nil; gap = 0 }

    mutating func add(host: Double, clock: Double, rate: Double, seeking: Bool)
        -> (advanced: Bool, finishedGap: Double?) {
        guard clock.isFinite else { reset(); return (false, nil) }
        defer { last = (host, clock) }
        guard let last, host > last.host else { return (false, nil) }
        let passed = host - last.host
        let moved = clock - last.clock
        let advanced = rate > 0 && moved > 0 && moved < 1
        // Paused on purpose, or on the way to another place: nothing is missing.
        guard rate > 0, !seeking else { gap = 0; return (advanced, nil) }
        if moved >= 0, moved < passed * rate * 0.2 {
            gap += passed
            return (advanced, nil)
        }
        defer { gap = 0 }
        return (advanced, gap >= Self.shortest ? gap : nil)
    }
}
#endif
