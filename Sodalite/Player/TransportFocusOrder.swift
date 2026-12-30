import AetherEngine
import Foundation

extension PlayerViewModel {
    /// Where one left or right press moves focus along a transport row. A focus that is no longer in the
    /// row (the skip segment ended, a chip vanished after a retune) re-seats on the row start; the
    /// press that finds it so is spent on that (Sodalite#103, audit PUI-206). nil at either end.
    static func steppedTransportFocus(order: [ControlsFocus], current: ControlsFocus, direction: Int) -> ControlsFocus? {
        guard let index = order.firstIndex(of: current) else { return order.first }
        let next = index + direction
        return order.indices.contains(next) ? order[next] : nil
    }

    /// Left-to-right order of the VOD transport buttons. Built from the same gates TransportBar
    /// renders with: the bar draws exactly this list, else left/right focus lands on an unrendered
    /// button. Live has its own row (LiveTransportBar) and does not use this.
    ///
    /// `controls` is the viewer's arrangement (Sodalite#194). The two prompts lead, ahead of it: they
    /// are not in the list, and Up from the scrub bar is meant to find them first.
    static func transportFocusOrder(
        controls: [PlayerControl],
        hasSkippableSegment: Bool,
        hasNextEpisodePrompt: Bool,
        episodeCount: Int,
        chapterCount: Int,
        hasAudioTracks: Bool,
        hasSubtitles: Bool,
        hasQualityChoice: Bool,
        offersUpscaleToggle: Bool = false,
        isPiPAvailable: Bool
    ) -> [ControlsFocus] {
        var order: [ControlsFocus] = []
        if hasSkippableSegment { order.append(.skipSegmentButton) }
        // Next to the skip button on purpose: both are "press once to move forward", and the two
        // trade places across an episode seam (Sodalite#103).
        if hasNextEpisodePrompt { order.append(.nextEpisodeButton) }
        for control in controls {
            switch control {
            case .restart: order.append(.restartButton)
            case .episodes where episodeCount > 1: order.append(.episodeButton)
            case .chapters where chapterCount > 1: order.append(.chapterButton)
            case .audio where hasAudioTracks: order.append(.audioButton)
            case .subtitles where hasSubtitles: order.append(.subtitleButton)
            case .quality where hasQualityChoice: order.append(.qualityButton)
            case .speed: order.append(.speedButton)
            case .picture: order.append(.pictureButton)
            case .upscaling where offersUpscaleToggle: order.append(.upscaleButton)
            case .pip where isPiPAvailable: order.append(.pipButton)
            case .stats: order.append(.infoButton)
            default: break
            }
        }
        return order
    }

    /// Left-to-right order of the LIVE transport controls (LiveTransportBar). Same contract as the
    /// VOD order above: the bar renders this list, so the two cannot drift. Return to Live is the
    /// live prompt and leads, outside the viewer's arrangement.
    static func liveTransportFocusOrder(
        controls: [PlayerControl],
        isAtLiveEdge: Bool,
        hasAudioTracks: Bool,
        hasSubtitles: Bool,
        offersUpscaleToggle: Bool = false,
        isPiPAvailable: Bool,
        offersMultiview: Bool
    ) -> [ControlsFocus] {
        var order: [ControlsFocus] = []
        // Return to Live exists only while behind the edge; at the edge there is nothing to return to.
        if !isAtLiveEdge { order.append(.returnToLiveButton) }
        for control in controls {
            switch control {
            case .audio where hasAudioTracks: order.append(.audioButton)
            case .subtitles where hasSubtitles: order.append(.subtitleButton)
            case .upscaling where offersUpscaleToggle: order.append(.upscaleButton)
            case .pip where isPiPAvailable: order.append(.pipButton)
            case .multiview where offersMultiview: order.append(.multiviewButton)
            case .stats: order.append(.infoButton)
            default: break
            }
        }
        return order
    }

    /// Where Up from the scrub bar lands: the leftmost control, unless that is "From Start", which
    /// discards the resume position and is an unwanted first stop for a single press. nil when the
    /// viewer has hidden every control and no prompt is up.
    static func upLanding(in order: [ControlsFocus]) -> ControlsFocus? {
        order.first(where: { $0 != .restartButton }) ?? order.first
    }

    /// The VOD order for the current session, gated exactly as TransportBar renders. Reading the
    /// order instead of restating its gates is what keeps focus off a button that is not there.
    var transportFocusOrder: [ControlsFocus] {
        Self.transportFocusOrder(
            controls: preferences.playerControls.visibleControls(in: .transport),
            hasSkippableSegment: activeSkipSegment != nil,
            hasNextEpisodePrompt: showNextEpisodeOverlay && nextEpisode != nil,
            episodeCount: seasonEpisodes.count,
            chapterCount: chapters.count,
            hasAudioTracks: !player.audioTracks.isEmpty,
            hasSubtitles: !subtitleStreams.isEmpty || supportsSubtitleSearch,
            hasQualityChoice: supportsQualityChoice,
            offersUpscaleToggle: upscaleToggleState != nil,
            isPiPAvailable: isPiPAvailable)
    }

    // MARK: - The Apple TV bar for films and episodes

    /// Its buttons left to right. Everything that comes and goes sits left of the three menus, so
    /// nothing that arrives ever moves them.
    static func barFocusOrder(hasSkippableSegment: Bool, hasNextEpisode: Bool, hasSubtitles: Bool,
                              hasAudio: Bool, hasMore: Bool) -> [ControlsFocus] {
        var order: [ControlsFocus] = []
        if hasSkippableSegment { order.append(.skipSegmentButton) }
        if hasNextEpisode { order.append(.nextEpisodeButton) }
        if hasSubtitles { order.append(.subtitleButton) }
        if hasAudio { order.append(.audioButton) }
        if hasMore { order.append(.moreButton) }
        return order
    }

    /// Where Up lands: the menu opened last, or else the first one. Never Next Episode while there is
    /// a menu, so nobody skips an episode by accident.
    static func barLanding(in order: [ControlsFocus], last: ControlsFocus) -> ControlsFocus? {
        if order.contains(last) { return last }
        return order.first { $0 != .nextEpisodeButton && $0 != .skipSegmentButton } ?? order.first
    }

    var barFocusOrder: [ControlsFocus] {
        let visible = preferences.playerControls.visibleControls(in: .transport)
        return Self.barFocusOrder(
            hasSkippableSegment: activeSkipSegment != nil,
            // A queue of films offers its next one only while the prompt for it is up.
            hasNextEpisode: nextEpisode != nil && (item.type == .episode || showNextEpisodeOverlay),
            hasSubtitles: visible.contains(.subtitles) && (!subtitleStreams.isEmpty || supportsSubtitleSearch),
            hasAudio: visible.contains(.audio) && audioMenuRows.count > 1,
            hasMore: !moreMenuRows.isEmpty)
    }

    /// What More lists: the viewer's own arrangement without the two that have a button. What they
    /// hid stays hidden (Sodalite#194).
    var moreMenuRows: [ControlsFocus] {
        Self.transportFocusOrder(
            controls: preferences.playerControls.visibleControls(in: .transport)
                .filter { $0 != .audio && $0 != .subtitles },
            hasSkippableSegment: false,
            hasNextEpisodePrompt: false,
            episodeCount: seasonEpisodes.count,
            chapterCount: chapters.count,
            hasAudioTracks: false,
            hasSubtitles: false,
            hasQualityChoice: supportsQualityChoice,
            offersUpscaleToggle: upscaleToggleState != nil,
            isPiPAvailable: isPiPAvailable && isPiPPossible)
    }

    func openMoreMenu(at row: ControlsFocus? = nil) {
        let rows = moreMenuRows
        guard !rows.isEmpty else { return }
        cancelControlsHide()
        trackDropdown = .more(highlighted: row.flatMap { rows.firstIndex(of: $0) } ?? 0)
    }

    /// Select on a row of More: a list opens in its place, anything else happens and More closes.
    func confirmMoreRow(at index: Int) {
        let rows = moreMenuRows
        guard rows.indices.contains(index) else { return }
        trackDropdown = .none
        activateControl(rows[index])
        if !isDropdownOpen { scheduleControlsHide() }
    }

    /// Back in a menu: a list opened from More returns to it, anything else closes.
    func stepBackInMenu() {
        let row: ControlsFocus? = switch trackDropdown {
        case .episode: .episodeButton
        case .chapter: .chapterButton
        case .quality: .qualityButton
        case .speed: .speedButton
        case .picture: .pictureButton
        default: nil
        }
        if isQuietTransport, let row {
            openMoreMenu(at: row)
        } else {
            trackDropdown = .none
        }
        if !isDropdownOpen { scheduleControlsHide() }
    }

    /// The live order for the current session, gated exactly as LiveTransportBar renders.
    var liveTransportFocusOrder: [ControlsFocus] {
        Self.liveTransportFocusOrder(
            controls: preferences.playerControls.visibleControls(in: .live),
            isAtLiveEdge: isAtLiveEdge,
            hasAudioTracks: !displayAudioTracks.isEmpty,
            hasSubtitles: !displaySubtitleStreams.isEmpty,
            offersUpscaleToggle: upscaleToggleState != nil,
            isPiPAvailable: isPiPAvailable,
            offersMultiview: offersMultiview)
    }
}
