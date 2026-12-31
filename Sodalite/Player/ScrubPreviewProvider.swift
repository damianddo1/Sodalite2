import Foundation
import CoreGraphics
import Synchronization
import AetherEngine

/// Session-scoped scrub-preview source. Configured per session with the
/// session's `FrameExtractor`, driven by `update(fraction:durationSeconds:)`,
/// publishes a ready-to-draw `CGImage`. Extractor (owned by PlayerViewModel)
/// does decode/caching/cancel-on-supersede; nil image -> show time only.
@Observable
@MainActor
final class ScrubPreviewProvider {

    /// Frame to draw above the playhead; nil = show time only.
    private(set) var previewImage: CGImage?
    /// The position `previewImage` was made for.
    @ObservationIgnored private(set) var previewSeconds: Double?
    /// How wide the decoded stills are. The Apple TV filmstrip asks for more than the small card does.
    @ObservationIgnored var stillWidth = 320
    @ObservationIgnored var refinedWidth = 320
    /// Sessions with server thumbnails: one large frame of the film itself, for the resting selection.
    @ObservationIgnored private(set) var sharpFrame: ((Double) async -> CGImage?)?
    /// True while `previewView` holds the picture for the position under the knob. Dolby Vision
    /// Profile 5 / 10.0 only: the system compositor colours those, so they come as a view, not an image.
    private(set) var showsPreviewView = false
    /// The compositor-drawn preview, created on the first session that needs one.
    @ObservationIgnored private(set) var previewView: AetherScrubPreviewView?

    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var extractor: FrameExtractor?
    /// Cache-backed VOD still source (engine SegmentCache, no second connection).
    /// Tried before `extractor`; nil when not resident so the extractor fallback runs.
    @ObservationIgnored private var cacheThumbnail: ((Double, Int) async -> CGImage?)?
    /// Frame-accurate resident still (seconds, maxWidth, isCancelled), asked once the knob has rested
    /// for `refineDelay` after a coarse keyframe was shown. nil result keeps the coarse picture.
    @ObservationIgnored private var refinedThumbnail: ((Double, Int, @escaping @Sendable () -> Bool) async -> CGImage?)?
    /// How long the knob has to rest before the coarse keyframe is replaced by the exact frame.
    @ObservationIgnored var refineDelay: Duration = .milliseconds(250)
    /// Live mode: thumbnails from the engine's DVR segment cache (seconds,
    /// maxWidth) instead of a session FrameExtractor.
    @ObservationIgnored private var liveThumbnail: ((Double, Int) async -> CGImage?)?
    /// VOD server-trickplay source: seconds -> cropped tile image. Mutually exclusive
    /// with the FrameExtractor source; reset() clears it. Mirrors `liveThumbnail`: a
    /// MainActor closure that does its placement/URL work, then hops off-actor to fetch.
    @ObservationIgnored private var serverThumbnail: ((Double) async -> CGImage?)?
    /// The session's sprites behind `serverThumbnail` when the player wired them; closed on reset().
    @ObservationIgnored private(set) var serverTiles: TrickplayTileStore?
    /// The same moments larger, when the server made them. The filmstrip puts them over `serverTiles`,
    /// which stay the quick answer: a large sprite takes several times as long to decode.
    @ObservationIgnored private(set) var largeTiles: TrickplayTileStore?
    /// Compositor preview: shows `seconds` in the view and answers whether it did. Asked before the
    /// still sources, so a session it does not apply to has to answer false at once.
    @ObservationIgnored private var viewPreview: ((Double, AetherScrubPreviewView) async -> Bool)?
    /// Closes the engine's still decoders when a scrub ends. A 4K one holds 100 to 160 MB (AE#1059).
    @ObservationIgnored private var releaseDecoders: (() async -> Void)?

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// The newest server picture on screen, so a late one never replaces a later position's.
    @ObservationIgnored private var shownGeneration = 0
    /// Where the knob went while a picture was being loaded; only the latest position counts.
    @ObservationIgnored private var pendingSeconds: Double?
    @ObservationIgnored private var lastLoad: ContinuousClock.Instant?
    /// Set while a picture is being loaded.
    @ObservationIgnored private var loadStarted: ContinuousClock.Instant?
    @ObservationIgnored private var overdueTask: Task<Void, Never>?
    /// The least time between two loads: five decodes a second, because the film may be playing on the
    /// same decoder and an A10X fails the player's own frames beside a busy one (3e063185).
    @ObservationIgnored var loadInterval: Duration = .milliseconds(200)
    /// How long a load may keep a newer position waiting, so a stalled read cannot hold the preview.
    @ObservationIgnored var loadPatience: Duration = .milliseconds(1500)

    init() {}

    /// Set up for a new session. `enabled` = Settings toggle (false = no-op);
    /// `extractor` nil if the source URL couldn't be built. `cacheThumbnail` (if set)
    /// is tried before the extractor: a resident segment decodes with no second connection.
    func configure(extractor: FrameExtractor?,
                   cacheThumbnail: ((Double, Int) async -> CGImage?)? = nil,
                   refinedThumbnail: ((Double, Int, @escaping @Sendable () -> Bool) async -> CGImage?)? = nil,
                   viewPreview: ((Double, AetherScrubPreviewView) async -> Bool)? = nil,
                   releaseDecoders: (() async -> Void)? = nil,
                   enabled: Bool) {
        reset()
        self.extractor = extractor
        self.cacheThumbnail = cacheThumbnail
        self.refinedThumbnail = refinedThumbnail
        self.viewPreview = viewPreview
        self.releaseDecoders = releaseDecoders
        self.enabled = enabled
    }

    /// Use a Jellyfin server-trickplay closure as the VOD scrub source instead of the
    /// FrameExtractor. Mutually exclusive with configure(extractor:); reset() clears both.
    func configure(serverThumbnail: @escaping (Double) async -> CGImage?, enabled: Bool) {
        reset()
        self.serverThumbnail = serverThumbnail
        self.enabled = enabled
    }

    /// Server trickplay backed by the session's sprite store, which reset() closes.
    func configure(serverTiles: TrickplayTileStore, largeTiles: TrickplayTileStore? = nil, enabled: Bool) {
        configure(serverThumbnail: { seconds in await serverTiles.thumbnail(seconds: seconds) }, enabled: enabled)
        self.serverTiles = serverTiles
        self.largeTiles = largeTiles
    }

    func setSharpFrame(_ frame: @escaping (Double) async -> CGImage?, release: @escaping () async -> Void) {
        sharpFrame = frame
        releaseDecoders = release
    }

    /// Set up for a live session, mutually exclusive with
    /// `configure(extractor:enabled:)` (reset() clears both). Closure retained
    /// until next reset(); capture the engine weakly (process-wide singleton).
    func configureLive(enabled: Bool, thumbnail: @escaping (Double, Int) async -> CGImage?) {
        reset()
        self.liveThumbnail = thumbnail
        self.enabled = enabled
    }

    /// Live drive: absolute session-timeline seconds (`liveSeekableRange`
    /// domain). The fraction-based `update` is VOD-only (live duration is 0).
    /// Shares the debounce + generation guard.
    func update(targetSeconds: Double) {
        guard enabled, let liveThumbnail else { return }
        generation += 1
        let gen = generation
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            if Task.isCancelled { return }
            let image = await liveThumbnail(targetSeconds, 320)
            guard let self else { return }
            if gen == self.generation { self.previewImage = image }
        }
    }

    /// Open the decode context ahead of the first scrub frame to hide
    /// cold-start latency. Idempotent.
    func prewarm() {
        guard enabled, let extractor else { return }
        Task { await extractor.prewarm() }
    }

    /// Resolve one preview frame at `seconds`. Order: server-trickplay (already
    /// instant) then cache-backed still (resident segment, no second connection)
    /// then FrameExtractor second demuxer (network seek). Non-private for unit tests.
    func resolveThumbnail(seconds: Double) async -> CGImage? {
        if let server = serverThumbnail { return await server(seconds) }
        if let cache = cacheThumbnail, let img = await cache(seconds, stillWidth) { return img }
        if let ext = extractor { return await ext.thumbnail(at: seconds, maxWidth: stillWidth) }
        return nil
    }

    /// The compositor view when the session draws its preview there, the still sources otherwise.
    /// Publishes only while `gen` is current. True when it showed a still, which can be refined.
    private func resolveAndPublish(seconds: Double, gen: Int) async -> Bool {
        if let viewPreview {
            let view = previewView ?? AetherScrubPreviewView(frame: .zero)
            previewView = view
            if await viewPreview(seconds, view) {
                if gen == generation { showsPreviewView = true; previewImage = nil }
                return false
            }
        }
        let image = await resolveThumbnail(seconds: seconds)
        guard gen == generation else { return false }
        previewSeconds = seconds
        previewImage = image
        showsPreviewView = false
        return image != nil
    }

    /// Replaces the coarse keyframe with the frame at `seconds` once the knob rests. The next
    /// `update` cancels the load task, which ends the wait or flags the decode in flight.
    private func refine(seconds: Double, gen: Int) async {
        guard let refinedThumbnail else { return }
        try? await Task.sleep(for: refineDelay)
        guard !Task.isCancelled, gen == generation else { return }
        let cancelled = CancelFlag()
        let image = await withTaskCancellationHandler {
            await refinedThumbnail(seconds, refinedWidth) { cancelled.isSet }
        } onCancel: {
            cancelled.set()
        }
        guard let image, gen == generation, !Task.isCancelled else { return }
        previewSeconds = seconds
        previewImage = image
    }

    /// Drive the preview to a scrub position (`fraction` 0...1), for as long as the knob moves.
    ///
    /// Server trickplay answers every move: a sprite in memory is a crop (Sodalite#212). A picture that
    /// has to be decoded is loaded one at a time instead. The one under way finishes and is shown, and
    /// the next one is for wherever the knob is by then. Every move used to cancel the load before it,
    /// so a held direction, which moves every 80 ms, kept the picture it started with.
    func update(fraction: Float, durationSeconds: Double) {
        guard enabled, durationSeconds > 0 else { return }
        let seconds = Double(max(0, min(1, fraction))) * durationSeconds
        guard serverThumbnail != nil || cacheThumbnail != nil || extractor != nil || viewPreview != nil else { return }

        if let serverThumbnail {
            generation += 1
            let gen = generation
            loadTask = Task { [weak self] in
                let image = await serverThumbnail(seconds)
                // A sprite that took a moment is still worth showing, unless a later position beat it.
                guard let self, gen > self.shownGeneration else { return }
                self.shownGeneration = gen
                self.previewImage = image
            }
            return
        }

        pendingSeconds = seconds
        // The load under way picks this position up when it is done, unless it is stuck.
        if let loadStarted, ContinuousClock.now - loadStarted < loadPatience { return }
        startLoading()
    }

    /// Takes over from whatever runs: a wait, a refinement, or a load that ran out of patience.
    private func startLoading() {
        loadTask?.cancel()
        overdueTask?.cancel()
        loadStarted = nil
        generation += 1
        let gen = generation
        loadTask = Task { [weak self] in await self?.loadPending(gen: gen) }
    }

    /// Loads the newest position until none is waiting, then lets the resting knob sharpen.
    private func loadPending(gen: Int) async {
        var shown: Double?
        while pendingSeconds != nil {
            if let lastLoad {
                try? await Task.sleep(until: lastLoad + loadInterval, clock: .continuous)
            }
            guard gen == generation, !Task.isCancelled, let seconds = pendingSeconds else { return }
            pendingSeconds = nil
            let start = ContinuousClock.now
            lastLoad = start
            loadStarted = start
            overdueTask = Task { [weak self, loadPatience] in
                try? await Task.sleep(for: loadPatience)
                guard let self, !Task.isCancelled, gen == self.generation, self.pendingSeconds != nil else { return }
                self.startLoading()
            }
            let isStill = await resolveAndPublish(seconds: seconds, gen: gen)
            guard gen == generation else { return }
            overdueTask?.cancel()
            loadStarted = nil
            shown = isStill ? seconds : nil
        }
        if let shown { await refine(seconds: shown, gen: gen) }
    }

    /// Cancel any pending scrub load (commit/cancel/idle-hide). Intentionally
    /// KEEPS `previewImage` so the next scrub opens on a picture;
    /// reset() drops it at session teardown.
    func clear() {
        stopLoading()
        if let releaseDecoders { Task { await releaseDecoders() } }
    }

    private func stopLoading() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        overdueTask?.cancel()
        overdueTask = nil
        pendingSeconds = nil
        loadStarted = nil
    }

    /// Full session teardown. Drops the extractor reference; PlayerViewModel
    /// owns the extractor's `shutdown()`.
    func reset() {
        // Bump generation so a task suspended in the thumbnail await can't
        // publish a previous-session frame after reset.
        stopLoading()
        shownGeneration = generation
        previewImage = nil
        previewSeconds = nil
        sharpFrame = nil
        showsPreviewView = false
        previewView?.clear()
        viewPreview = nil
        releaseDecoders = nil
        extractor = nil
        cacheThumbnail = nil
        refinedThumbnail = nil
        liveThumbnail = nil
        serverThumbnail = nil
        serverTiles?.close()
        serverTiles = nil
        largeTiles?.close()
        largeTiles = nil
        enabled = false
    }
}

/// Polled by the engine's decode queue, set from the task's cancellation handler.
nonisolated private final class CancelFlag: Sendable {
    private let value = Atomic<Bool>(false)
    var isSet: Bool { value.load(ordering: .relaxed) }
    func set() { value.store(true, ordering: .relaxed) }
}
