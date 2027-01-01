import Foundation
import AetherEngine

/// Sodalite#104: the two seek gestures, as the transport reports them.
///
/// A press of the d-pad is a discrete step of a known length, and its destination is known before it
/// lands; a hold is a scan of 8x and up that you stop when the picture looks right. Nothing
/// about the second is countable, so a fixed-interval glyph over it would be a lie, and the bar used
/// to draw both as the same knob sliding along the same track.
enum SeekReadout: Equatable {
    /// A burst of presses: the interval each one moves, how many have landed, and which way.
    case press(seconds: Int, count: Int, direction: Int)
    /// A scan at this multiple of real time, held or latched.
    case hold(rate: Int, direction: Int)

    var direction: Int {
        switch self {
        case .press(_, _, let direction), .hold(_, let direction): return direction
        }
    }

    /// Sodalite#186 round 3: the rates a scan steps through, one stage per press or per 1.5 s held.
    ///
    /// The doubling ladder from 2x spent its first 9 s below 128x and crossed a 24-minute episode in
    /// 19 s with the button down the whole way; the reporter measured Hulu at 13 s for a shorter one.
    /// Three stages reach the top in two presses, and the fourth only joins on a film long enough to
    /// want it.
    static let scanRates = [8, 32, 128, 256]
    static let fullScanLadderMinimumSeconds: Double = 90 * 60
    static let scanStageHoldSeconds: Double = 1.5

    /// The ladder for a title this long. Live passes 0: its rail block is hours at most.
    static func scanRates(durationSeconds: Double) -> [Int] {
        durationSeconds >= fullScanLadderMinimumSeconds ? scanRates : Array(scanRates.dropLast())
    }

    /// How far up the full ladder `rate` stands, 0 to 1. By stage rather than by rate: on a ladder
    /// that multiplies, a linear share leaves every stage below the top near zero.
    static func holdStageFraction(_ rate: Int) -> Double {
        guard let index = scanRates.lastIndex(where: { $0 <= rate }) else { return 0 }
        return Double(index) / Double(max(1, scanRates.count - 1))
    }

    /// Sodalite#186: what a burst of presses has covered, signed, in place of how many presses it took.
    static func burstTotal(seconds: Int, count: Int, direction: Int) -> String {
        let total = Duration.seconds(seconds * count)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
        return (direction < 0 ? "\u{2212}" : "+") + total
    }

    /// Every symbol `SeekReadoutView` can put on screen, so the rail row can ask how tall the
    /// tallest of them is instead of carrying a remembered number (Sodalite#104 round 2).
    ///
    /// The skip glyphs run 8 pt taller than the hold chevrons, which is why only a press ever
    /// overflowed the row.
    static var drawableGlyphNames: [String] {
        var names = ["chevron.left.2", "chevron.right.2"]
        for direction in [-1, 1] {
            names.append(SkipGlyph.name(seconds: 0, direction: direction))
            for seconds in SkipGlyph.numbered.sorted() {
                names.append(SkipGlyph.name(seconds: seconds, direction: direction))
            }
        }
        return names
    }
}

/// Sodalite#186 round 3: a scan the way the system player and Hulu run one.
///
/// Holding a direction starts it and climbs a stage every 1.5 s. Letting go no longer commits: the
/// scan keeps running at the stage it reached, so a long seek does not have to be held all the way.
/// A press the same way steps up, a press the other way steps down and, from the bottom stage, turns
/// the scan around. Select or Play lands it, Menu throws it away.
struct SeekScan: Equatable {
    let rates: [Int]
    private(set) var stage = 0
    private(set) var direction: Int
    private var holdBegan: ContinuousClock.Instant?
    private var holdStartStage = 0

    init(rates: [Int], direction: Int, heldAt: ContinuousClock.Instant) {
        self.rates = rates
        self.direction = direction < 0 ? -1 : 1
        holdBegan = heldAt
    }

    var rate: Int { rates[stage] }
    var isHeld: Bool { holdBegan != nil }

    /// A hold while the scan runs: the same way climbs on from where it stands, the other way turns
    /// it around from the bottom stage.
    mutating func hold(direction: Int, at now: ContinuousClock.Instant) {
        let direction = direction < 0 ? -1 : 1
        if direction != self.direction {
            self.direction = direction
            stage = 0
        }
        holdBegan = now
        holdStartStage = stage
    }

    mutating func release(at now: ContinuousClock.Instant) {
        tick(at: now)
        holdBegan = nil
    }

    mutating func press(direction: Int, at now: ContinuousClock.Instant) {
        tick(at: now)
        if (direction < 0 ? -1 : 1) == self.direction {
            stage = min(stage + 1, rates.count - 1)
        } else if stage > 0 {
            stage -= 1
        } else {
            self.direction = -self.direction
        }
        if holdBegan != nil {
            holdBegan = now
            holdStartStage = stage
        }
    }

    mutating func tick(at now: ContinuousClock.Instant) {
        guard let holdBegan else { return }
        let climbed = Int(holdBegan.duration(to: now) / .seconds(SeekReadout.scanStageHoldSeconds))
        stage = min(rates.count - 1, holdStartStage + climbed)
    }
}

/// Seeking by thumbnail with the Apple TV remote: the title is paused, clicks, holds and swipes move
/// the thumbnail, and nothing seeks until Select or Play confirms it. Back returns to `originSeconds`.
struct SeekBrowse: Equatable {
    let originSeconds: Double
    var wasPlaying: Bool
    /// Steps one move takes, more once a hold speeds up. The filmstrip's pictures stand this far apart.
    var holdSteps = 1
    /// The first click already moved the picture, so Back has to seek to return to the origin.
    var hasLeftOrigin = false

    /// Two clicks closer together than this are rapid and open the thumbnails. The first has already
    /// skipped by then: no click waits to find out whether another one follows.
    static let rapidClickWindow: Double = 0.45

    /// Seconds between two moves while a direction is held. At 10-second steps, 0.1 crosses 100
    /// seconds of the title per second.
    static let holdStepInterval: Double = 0.1
    /// A long hold means the target is far away, so every move then takes several steps at once, and
    /// more again if it goes on: a two-hour film end to end in about 11 seconds. Whole steps, so the
    /// grid stays. Both delays count from the start of the hold.
    static let fastHoldDelay: Double = 3
    static let fastHoldSteps = 5
    static let fastestHoldDelay: Double = 6
    static let fastestHoldSteps = 10

    static func holdSteps(heldSeconds: Double) -> Int {
        if heldSeconds >= fastestHoldDelay { return fastestHoldSteps }
        return heldSeconds >= fastHoldDelay ? fastHoldSteps : 1
    }
}

/// The last single skip, kept for as long as a second click or a hold may still turn it into browsing.
struct RecentSkip {
    let originSeconds: Double
    let target: Float
    let seconds: Int
    let direction: Int
    let wasPlaying: Bool
    let at: ContinuousClock.Instant

    var mayGrow: Bool { at.duration(to: .now) < .seconds(SeekBrowse.rapidClickWindow) }
}

/// "10" in a turning arrow: all a single skip shows on the Apple TV.
struct SkipMark: Equatable {
    static let stays: Duration = .milliseconds(650)
    /// Presses this close together add up.
    static let addsUpWithin: Duration = .milliseconds(1300)

    var seconds = 10
    var direction = 1
    /// Every press turns the arrow, also when the number stays the same.
    var presses = 0
    var isShown = false

    /// The mark as the left (-1) or right (1) side draws it.
    func on(side: Int) -> SkipMark {
        var mark = self
        mark.direction = side
        mark.isShown = isShown && direction == side
        return mark
    }
}

extension PlayerViewModel {

    var effectiveDuration: Double {
        if player.duration > 0 { return player.duration }
        if let ticks = item.runTimeTicks, ticks > 0 {
            return Double(ticks) / 10_000_000
        }
        return 0
    }

    /// Span `scrubProgress` (0...1) maps across: VOD content duration, or the
    /// buffered DVR window (`liveSeekableRange`) for live. 0 = nothing to scrub
    /// (gates the entry points).
    var scrubReferenceDuration: Double {
        // A pre-roll plays under the movie's item, so every span here would be the movie's (Sodalite#244).
        if isPlayingPreroll { return 0 }
        if isLiveSession {
            // Sodalite#104: the RAIL's block, not the resident range. A press has to move the knob by
            // the seconds it names, and the knob is drawn across the block.
            guard let range = liveSeekableRange,
                  range.upperBound > range.lowerBound else { return 0 }
            return liveRailBlock.seconds
        }
        return effectiveDuration
    }

    /// Min scrubbed seconds that mark a deliberate seek vs the sub-second Siri
    /// Remote touchpad jitter emitted just before a click.
    static let deliberateScrubThresholdSeconds: Double = 5

    /// True when a scrub moved a deliberate distance (not pre-click jitter), so
    /// scrubbing out of an intro commits instead of being hijacked into Skip
    /// Intro. VOD-only; live has no intro segments.
    var scrubMovedMeaningfully: Bool {
        guard isScrubbing else { return false }
        let dur = effectiveDuration
        guard dur > 0 else { return false }
        return abs(Double(scrubProgress - progress)) * dur >= Self.deliberateScrubThresholdSeconds
    }

    func scrub(delta: CGFloat) {
        let dur = scrubReferenceDuration
        guard dur > 0 else { return }

        // A swipe takes over a running scan from where it stands.
        if continuousSeekTask != nil {
            stopContinuousSeek()
            seekReadout = nil
            scrubStartProgress = scrubProgress
        }
        if !isScrubbing {
            isScrubbing = true
            scrubStartProgress = progress
            showControls = true
            // Seed the preview so the card has a frame before first movement:
            // VOD prewarms FrameExtractor, live fetches via updateLiveScrubPreview.
            if !isLiveSession {
                scrubPreview.prewarm()
            } else {
                updateLiveScrubPreview()
            }
        }
        // Cancel the timer on EVERY call, not just the first: slow swipes can
        // momentarily flip UIPanGestureRecognizer to .ended (firing
        // scrubPanEnded's 5s auto-hide) while still touching; the old
        // isScrubbing guard let that timer tear the UI down mid-scrub.
        controlsTimer?.cancel()

        scrubProgress = clampedScrubProgress(scrubStartProgress + Float(delta) * 0.3)
        // scrubTime VOD-only (live bar draws from behindLiveSeconds); preview
        // is still fed for live via updateLiveScrubPreview.
        if !isLiveSession {
            scrubTime = formatSeconds(Double(scrubProgress) * dur)
            updateBrowsePreview(duration: dur)
        } else { updateLiveScrubPreview() }
    }

    // MARK: - Apple TV remote: browsing by thumbnail

    var isSeekBrowsing: Bool { seekBrowse != nil }

    /// Live TV keeps its own seeking, and a pre-roll has nothing to seek.
    private var canSeekBrowse: Bool { !isLiveSession && scrubReferenceDuration > 0 }

    /// Pause and show the thumbnail. A click just made is folded in: its distance stays on the
    /// thumbnail, and the origin is where that click started.
    func beginSeekBrowse() {
        guard canSeekBrowse, !isSeekBrowsing else { return }
        let dur = scrubReferenceDuration
        let skip = recentSkip.flatMap { $0.mayGrow && !isScrubbing ? $0 : nil }
        recentSkip = nil
        if let skip { progress = skip.target }
        skipCommitTask?.cancel()
        skipCommitTask = nil
        controlsTimer?.cancel()
        if !isScrubbing {
            isScrubbing = true
            scrubStartProgress = progress
            scrubProgress = progress
        }
        // While a skip is landing the title may not count as playing, though it is about to.
        let wasPlaying = skip?.wasPlaying ?? isPlaying
        seekBrowse = SeekBrowse(originSeconds: skip?.originSeconds ?? Double(progress) * dur,
                                wasPlaying: wasPlaying, hasLeftOrigin: skip != nil)
        if let skip { seekReadout = .press(seconds: skip.seconds, count: 1, direction: skip.direction) }
        showControls = true
        scrubTime = formatSeconds(Double(scrubProgress) * dur)
        hideSkipMark()
        scrubPreview.prewarm()
        updateBrowsePreview(duration: dur)
        if wasPlaying {
            resumePressPending = false
            player.pause()
            reportProgressIfNeeded()
        }
    }

    /// A left or right click. The first one jumps at once and keeps playing; one that follows closely
    /// opens the thumbnails, and from there each click is one step.
    func remoteSeekClick(direction: Int) {
        guard canSeekBrowse else {
            seekJumpByConfiguredInterval(direction: direction)
            return
        }
        if recentSkip?.mayGrow == true { beginSeekBrowse() }
        if isSeekBrowsing {
            seekBrowse?.holdSteps = 1
            seekJumpByConfiguredInterval(direction: direction)
            return
        }
        // Until the last skip has landed the clock may still say where it came from.
        if let skipLanding, !isScrubbing { progress = skipLanding }
        let origin = progress
        let wasPlaying = isPlaying || (skipLanding != nil && skipWasPlaying)
        seekJumpByConfiguredInterval(direction: direction)
        // Nowhere to go at the very beginning or end.
        guard skipCommitTask != nil, isScrubbing else { return }
        let target = scrubProgress
        skipLanding = target
        skipWasPlaying = wasPlaying
        commitScrub()
        recentSkip = RecentSkip(originSeconds: Double(origin) * scrubReferenceDuration, target: target,
                                seconds: preferences.skipSeconds(direction: direction),
                                direction: direction, wasPlaying: wasPlaying, at: .now)
    }

    func remoteSeekHoldBegan(direction: Int) {
        guard canSeekBrowse else {
            beginContinuousSeek(direction: direction)
            return
        }
        beginSeekBrowse()
        stopContinuousSeek()
        // The same step a click makes, repeated: no scan, no rates.
        continuousSeekTask = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            let interval = Duration.seconds(SeekBrowse.holdStepInterval)
            let began = clock.now
            var next = began
            while !Task.isCancelled {
                guard let self, self.isSeekBrowsing else { return }
                let before = self.scrubProgress
                let steps = SeekBrowse.holdSteps(heldSeconds: began.duration(to: clock.now) / .seconds(1))
                if self.seekBrowse?.holdSteps != steps { self.seekBrowse?.holdSteps = steps }
                self.seekJumpByConfiguredInterval(direction: direction, steps: steps)
                // The beginning or the end: nothing left to step through.
                guard self.scrubProgress != before else { return }
                // A step that ran late is not made up for, so a hitch never turns into a leap.
                next = max(next + interval, clock.now)
                try? await Task.sleep(until: next, clock: clock)
            }
        }
    }

    /// Live lets a scan run on after the release; browsing stops on the thumbnail it reached.
    func remoteSeekHoldEnded() {
        guard isSeekBrowsing else {
            latchContinuousSeek()
            return
        }
        stopContinuousSeek()
        // The next press is one step again, and the pictures beside the selection say so.
        if seekBrowse?.holdSteps != 1 { seekBrowse?.holdSteps = 1 }
        scrubStartProgress = scrubProgress
    }

    /// The selection's picture. Server thumbnails are the filmstrip's own business on the Apple TV.
    func updateBrowsePreview(duration: Double) {
        if isQuietTransport, !isSeekBrowsing || scrubPreview.serverTiles != nil { return }
        scrubPreview.update(fraction: scrubProgress, durationSeconds: duration)
    }

    // MARK: - Apple TV remote: a single skip

    /// Shows or adds to the mark of a single skip.
    func showSkipMark(seconds: Int, direction: Int) {
        let adds = skipMark.direction == direction
            && skipMarkedAt.map { $0.duration(to: .now) < SkipMark.addsUpWithin } == true
        skipMark = SkipMark(seconds: adds ? skipMark.seconds + seconds : seconds, direction: direction,
                            presses: skipMark.presses + 1, isShown: true)
        skipMarkedAt = .now
        skipMarkTask?.cancel()
        skipMarkTask = Task { [weak self] in
            try? await Task.sleep(for: SkipMark.stays)
            guard !Task.isCancelled else { return }
            self?.skipMark.isShown = false
        }
    }

    func hideSkipMark() {
        skipMarkTask?.cancel()
        skipMarkedAt = nil
        if skipMark.isShown { skipMark.isShown = false }
    }

    /// A swipe that has proved deliberate. It moves on from the thumbnail already showing.
    func remoteSeekSwipeBegan() {
        guard canSeekBrowse else { return }
        beginSeekBrowse()
        stopContinuousSeek()
        seekReadout = nil
        scrubStartProgress = scrubProgress
    }

    /// The iPhone's bar: the thumbnail for this moment, while browsing.
    func browse(toSeconds seconds: Double) {
        let dur = scrubReferenceDuration
        guard isSeekBrowsing, dur > 0 else { return }
        let target = clampedScrubProgress(Float(seconds / dur))
        guard target != scrubProgress else { return }
        scrubProgress = target
        scrubTime = formatSeconds(Double(target) * dur)
        updateBrowsePreview(duration: dur)
    }

    /// The remote's ring, clockwise positive. From where the thumbnail stands, so turning back at
    /// either end answers at once.
    func browse(byTurns turns: Double) {
        browse(toSeconds: Double(scrubProgress) * scrubReferenceDuration
            + turns * preferences.ringSensitivity.secondsPerTurn)
    }

    #if !os(tvOS)
    /// Absolute pointer scrub: drag the progress bar to a 0...1 fraction (vs the delta-based
    /// touchpad path the Siri Remote drives).
    func scrub(toFraction fraction: Float) {
        let dur = scrubReferenceDuration
        guard dur > 0 else { return }
        if !isScrubbing {
            isScrubbing = true
            scrubStartProgress = progress
            showControls = true
            if !isLiveSession { scrubPreview.prewarm() } else { updateLiveScrubPreview() }
        }
        controlsTimer?.cancel()
        scrubProgress = clampedScrubProgress(fraction)
        if !isLiveSession {
            scrubTime = formatSeconds(Double(scrubProgress) * dur)
            scrubPreview.update(fraction: scrubProgress, durationSeconds: dur)
        } else {
            updateLiveScrubPreview()
        }
    }
    #endif

    /// Sodalite#104: a live scrub stops at the live edge, which on a programme block is not the right
    /// end of the rail. The part of the block that has not aired is drawn, because a viewer wants to
    /// see how much of the programme is still to come, and it cannot be aimed at.
    var scrubCeiling: Float { isLiveSession ? liveRail.liveEdge : 1 }

    func clampedScrubProgress(_ value: Float) -> Float {
        max(0, min(scrubCeiling, value))
    }

    func scrubPanEnded() {
        guard isScrubbing else { return }
        scrubStartProgress = scrubProgress
        // Paused on a thumbnail there is nothing to time out: it waits for Select, Play or Back.
        guard !isSeekBrowsing else { return }
        // Idle auto-cancel: 5s without Select/Menu discards the scrub and fades
        // controls. scrub(delta:) cancels this the instant panning resumes, so
        // it only fires on real idle.
        controlsTimer?.cancel()
        controlsTimer = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            noteScrubDiscarded("no confirming press within 5 s")
            isScrubbing = false
            scrubPreview.clear()
            hideControls()
        }
    }

    /// `thenPlay` resumes once the seek has landed, which is what the Play button means over a
    /// pending scrub: go there and play. The resume is AFTER the seek deliberately, so the engine
    /// anchors the parked clock on the target and resumes from it rather than from the position the
    /// picture still stands on (Sodalite#104 round 2).
    ///
    /// `keepsPause`: a title that was paused before its thumbnails were browsed stays paused (iPhone).
    func commitScrub(thenPlay: Bool = false, keepsPause: Bool = false) {
        // Sodalite#104: whichever path ends the scrub, the pending idle and the readout are spent.
        stopContinuousSeek()
        skipCommitTask?.cancel()
        skipCommitTask = nil
        seekReadout = nil
        // Live duration is 0, so the VOD body below would early-return without
        // seeking; commitLiveScrub maps across the moving seekable window.
        if isLiveSession { commitLiveScrub(thenPlay: thenPlay); return }
        let browse = seekBrowse
        let dur = effectiveDuration
        guard isScrubbing, dur > 0 else {
            if browse?.wasPlaying == true { player.play() }
            if isScrubbing { noteScrubDiscarded("the item has no duration to map it across") }
            isScrubbing = false
            pendingSkipBackOrigin = nil
            skipBackBurstOrigin = nil
            return
        }
        let targetTime = Double(scrubProgress) * dur
        // Choosing a thumbnail means watch from there, whatever the title was doing before.
        let resumes = thenPlay || browse.map { $0.wasPlaying || !keepsPause } == true
        if let browse {
            // Steps go both ways while browsing, so only where it ended says whether it was a skip back.
            pendingSkipBackOrigin = targetTime < browse.originSeconds ? browse.originSeconds : nil
        }
        // Set progress BEFORE clearing isScrubbing, else displayedProgress
        // snaps back to the old value until the seek's Combine update lands.
        progress = scrubProgress
        isScrubbing = false
        scrubPreview.clear()
        recentSkip = nil
        let landing = progress
        openSkipBackSubtitlesIfNeeded(targetTime: targetTime)
        // Immediate, or the seek waits until the controls have been drawn again for the state above.
        Task.immediate {
            await player.seek(to: targetTime)
            if skipLanding == landing { skipLanding = nil }
            if resumes {
                // Seeking again before this landed: stay paused, and let Back do the resuming.
                if isSeekBrowsing { seekBrowse?.wasPlaying = true } else { player.play() }
            }
            reportProgressIfNeeded()
            // The thumbnails opened while this was landing: they wait for the remote, not for a timer.
            if !isSeekBrowsing { scheduleControlsHide() }
        }
    }

    /// Sodalite#104 round 3: a pending scrub that ends without a seek says why.
    ///
    /// Each of these throws away a gesture the viewer made, and a silent one reads in a device capture
    /// exactly like a confirming press that never arrived. With a line, a capture that shows neither a
    /// seek nor a pause names what took the scrub instead of leaving it to be inferred.
    func noteScrubDiscarded(_ reason: String) {
        LogTap.shared.note("[Scrub] pending scrub discarded without a seek: \(reason)")
    }

    func cancelScrub() {
        // Browsing never moved the playhead, so going back is just playing on from it, unless the
        // click that opened it had already skipped.
        let resumes = seekBrowse?.wasPlaying == true
        let origin = seekBrowse.flatMap { $0.hasLeftOrigin ? $0.originSeconds : nil }
        stopContinuousSeek()
        skipCommitTask?.cancel()
        skipCommitTask = nil
        seekReadout = nil
        isScrubbing = false
        pendingSkipBackOrigin = nil
        skipBackBurstOrigin = nil
        scrubPreview.clear()
        skipLanding = nil
        if let origin, effectiveDuration > 0 {
            let back = Float(origin / effectiveDuration)
            progress = back
            skipLanding = back
            Task.immediate {
                await player.seek(to: origin)
                if skipLanding == back { skipLanding = nil }
                if resumes, !isSeekBrowsing { player.play() }
                reportProgressIfNeeded()
                if !isSeekBrowsing { scheduleControlsHide() }
            }
            return
        }
        if resumes { player.play() }
        scheduleControlsHide()
    }

    /// A held direction (-1 left, +1 right) starts a scan, or takes over a running one (`SeekScan`).
    /// Position is a preview until Select, Play or, from a keyboard, the release lands it.
    func beginContinuousSeek(direction: Int) {
        let dur = scrubReferenceDuration
        guard dur > 0 else { return }
        pendingSkipBackOrigin = nil
        skipBackBurstOrigin = nil

        if !isScrubbing {
            isScrubbing = true
            scrubStartProgress = progress
            scrubProgress = progress
            showControls = true
            if !isLiveSession {
                scrubPreview.prewarm()
            } else {
                updateLiveScrubPreview()
            }
        }
        controlsTimer?.cancel()

        if seekScan != nil, continuousSeekTask != nil {
            seekScan?.hold(direction: direction, at: .now)
            return
        }
        seekScan = SeekScan(rates: SeekReadout.scanRates(durationSeconds: isLiveSession ? 0 : dur),
                            direction: direction, heldAt: .now)
        continuousSeekTask?.cancel()
        continuousSeekTask = Task { @MainActor [weak self] in
            // Sodalite#186: both the stage and the distance come off the clock, not off a tick count.
            // A tick that ran late used to move the knob one nominal tick and age the hold by one, so
            // under load the scan crawled below the rate the readout claimed.
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                guard let self, var scan = self.seekScan else { return }
                // Live re-reads the growing DVR window each tick; VOD is fixed.
                let dur = self.scrubReferenceDuration
                guard dur > 0 else { return }
                let now = clock.now
                scan.tick(at: now)
                self.seekScan = scan
                let elapsed = last.duration(to: now) / .seconds(1)
                last = now
                let readout = SeekReadout.hold(rate: scan.rate, direction: scan.direction)
                if self.seekReadout != readout { self.seekReadout = readout }
                let deltaProgress = Float(scan.direction) * Float(Double(scan.rate) * elapsed / dur)
                self.scrubProgress = max(0, min(1, self.scrubProgress + deltaProgress))
                if !self.isLiveSession {
                    self.scrubTime = self.formatSeconds(Double(self.scrubProgress) * dur)
                    self.scrubPreview.update(fraction: self.scrubProgress, durationSeconds: dur)
                } else { self.updateLiveScrubPreview() }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    /// True while a scan runs with no direction held, so the remote's presses steer it instead of
    /// skipping.
    var isScanLatched: Bool {
        continuousSeekTask != nil && seekScan?.isHeld == false
    }

    /// Sodalite#186 round 3: the remote lets go of a scan without landing it.
    func latchContinuousSeek() {
        guard continuousSeekTask != nil else { return }
        seekScan?.release(at: .now)
    }

    func stepLatchedScan(direction: Int) {
        guard isScanLatched, var scan = seekScan else { return }
        scan.press(direction: direction, at: .now)
        seekScan = scan
        seekReadout = .hold(rate: scan.rate, direction: scan.direction)
    }

    func stopContinuousSeek() {
        continuousSeekTask?.cancel()
        continuousSeekTask = nil
        seekScan = nil
    }

    /// The keyboard's release, which has no Select to wait for: the release IS the commit (Sodalite#60,
    /// unconditional since #114). The touchpad pan keeps its own preview-then-confirm ending in
    /// `scrubPanEnded`.
    func endContinuousSeek() {
        guard continuousSeekTask != nil else { return }
        stopContinuousSeek()
        commitScrub()
    }
}
