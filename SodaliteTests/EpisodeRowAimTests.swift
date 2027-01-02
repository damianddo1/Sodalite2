import Foundation
import Testing
@testable import Sodalite

/// The episode row on a series page has one memory of which card it should aim at, and three
/// entries read it: a move down from the season bar, the one-shot redirect that catches a focus
/// arriving from anywhere else, and the return from the player.
///
/// The case that made this a type: starting episode 10 from the row and letting the player advance
/// to episode 20 used to drop the viewer back on 10. The memory was written once, when focus left
/// the row on the way into the player, and nothing moved it while the session walked forward behind
/// the modal, so the entry resolver named the episode that was STARTED rather than the one that was
/// watched.
struct EpisodeRowAimTests {

    private let seasonOne = ["s1e1", "s1e2", "s1e3"]

    @Test("A fresh row with no next-up episode starts at the first card")
    func emptyMemoryStartsAtFirst() {
        let aim = EpisodeRowAim()
        #expect(aim.target(in: seasonOne, currentEpisodeID: nil) == "s1e1")
    }

    @Test("A fresh row prefers the series' current episode over the first card")
    func emptyMemoryPrefersCurrent() {
        let aim = EpisodeRowAim()
        #expect(aim.target(in: seasonOne, currentEpisodeID: "s1e3") == "s1e3")
    }

    @Test("An empty season aims at nothing")
    func emptySeasonAimsAtNothing() {
        var aim = EpisodeRowAim()
        aim.focusLeft("s1e2")
        #expect(aim.target(in: [], currentEpisodeID: "s1e2") == nil)
    }

    @Test("The row returns to the card the viewer left it on, not to the current episode")
    func memoryOutranksCurrentEpisode() {
        var aim = EpisodeRowAim()
        aim.focusLeft("s1e2")
        #expect(aim.target(in: seasonOne, currentEpisodeID: "s1e3") == "s1e2")
    }

    /// The season filter: a remembered id the loaded season does not hold is not an aim.
    @Test("A card from another season falls through to the current episode")
    func staleSeasonMemoryFallsThrough() {
        var aim = EpisodeRowAim()
        aim.focusLeft("s2e7")
        #expect(aim.target(in: seasonOne, currentEpisodeID: "s1e3") == "s1e3")
    }

    /// The reported defect: ten auto-advances between the card that was pressed and the card the
    /// session ended on.
    @Test("A session that ran from episode 1 to episode 3 returns to 3, not to 1")
    func sessionSwitchOutranksTheCardThePlayerWasStartedFrom() {
        var aim = EpisodeRowAim()
        aim.focusLeft("s1e1")          // focus leaves the row as the player takes over
        aim.sessionMoved(to: "s1e2")   // auto-advance, behind the modal
        aim.sessionMoved(to: "s1e3")
        #expect(aim.target(in: seasonOne, currentEpisodeID: "s1e1") == "s1e3")
    }

    /// Rolling into the next season is the same write; it aims once that season's row is the loaded
    /// one, and stays out of the way of the season the viewer is still looking at.
    @Test("A session that rolled into the next season aims there, not into the season on screen")
    func sessionSwitchAcrossSeasons() {
        var aim = EpisodeRowAim()
        aim.focusLeft("s1e3")
        aim.sessionMoved(to: "s2e1")
        #expect(aim.target(in: seasonOne, currentEpisodeID: "s1e3") == "s1e3")
        #expect(aim.target(in: ["s2e1", "s2e2"], currentEpisodeID: "s2e2") == "s2e1")
    }

    /// Leaving the row after the player closed is an ordinary write; the session's last word does
    /// not outlive the viewer's own move.
    @Test("A move made after the player closed replaces what the session left behind")
    func laterFocusMoveReplacesSessionMemory() {
        var aim = EpisodeRowAim()
        aim.sessionMoved(to: "s1e3")
        aim.focusLeft("s1e1")
        #expect(aim.target(in: seasonOne, currentEpisodeID: nil) == "s1e1")
    }
}

/// The season bar on Apple TV: the mark moves at once, the episodes follow after a rest.
@MainActor
struct SeasonPickerTests {
    /// Stands in for the page: what was loaded, and what is open.
    final class Page {
        var open = "s1", loads: [String] = [], arrivals = 0, fails = false
        var gate: CheckedContinuation<Void, Never>?
        var waits = false
        func load(_ season: String) async -> Bool {
            loads.append(season)
            if waits { await withCheckedContinuation { gate = $0 } }
            guard !fails, !Task.isCancelled else { return false }
            open = season
            return true
        }
    }

    private func until(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("The mark moves at once, the episodes after the rest")
    func rests() async {
        let page = Page(), picker = SeasonPicker(rest: .milliseconds(80))
        picker.pick("s2", open: page.open, load: page.load)
        #expect(picker.picked == "s2")
        #expect(page.loads.isEmpty)
        await until { page.open == "s2" && picker.picked == nil }
        #expect(page.loads == ["s2"])
        #expect(picker.picked == nil)
        #expect(page.arrivals == 0)
    }

    @Test("Quick presses skip the seasons in between")
    func skips() async {
        let page = Page(), picker = SeasonPicker(rest: .milliseconds(150))
        for season in ["s2", "s3", "s4", "s5"] { picker.pick(season, open: page.open, load: page.load) }
        #expect(picker.picked == "s5")
        await until { page.open == "s5" }
        #expect(page.loads == ["s5"])
    }

    @Test("Back on the open season before the rest loads nothing")
    func comesBack() async {
        let page = Page(), picker = SeasonPicker(rest: .milliseconds(40))
        picker.pick("s2", open: page.open, load: page.load)
        picker.pick("s1", open: page.open, load: page.load)
        #expect(picker.picked == nil)
        try? await Task.sleep(for: .milliseconds(150))
        #expect(page.loads.isEmpty)
    }

    @Test("Down before the rest loads at once and goes to the episodes when they are there")
    func enters() async {
        let page = Page(), picker = SeasonPicker(rest: .seconds(60))
        page.waits = true
        picker.pick("s2", open: page.open, load: page.load)
        picker.enter(open: page.open, load: page.load) { page.arrivals += 1 }
        #expect(picker.isEntering)
        await until { page.gate != nil }
        #expect(page.arrivals == 0)
        page.gate?.resume()
        await until { page.arrivals == 1 }
        #expect(page.loads == ["s2"])
        #expect(page.arrivals == 1)
        #expect(!picker.isEntering)
    }

    @Test("Down on the open season goes to the episodes without loading")
    func entersOpenSeason() {
        let page = Page(), picker = SeasonPicker()
        picker.enter(open: page.open, load: page.load) { page.arrivals += 1 }
        #expect(page.arrivals == 1)
        #expect(page.loads.isEmpty)
    }

    @Test("Moving on, or up to Play, takes a waiting Down back")
    func changesItsMind() async {
        let page = Page(), picker = SeasonPicker(rest: .milliseconds(20))
        page.waits = true
        picker.enter("s2", open: page.open, load: page.load) { page.arrivals += 1 }
        await until { page.gate != nil }
        picker.stay()
        page.gate?.resume()
        await until { picker.picked == nil }
        #expect(page.open == "s2")
        #expect(page.arrivals == 0)

        page.gate = nil
        picker.enter("s3", open: page.open, load: page.load) { page.arrivals += 1 }
        await until { page.gate != nil }
        let late = page.gate
        page.waits = false
        picker.pick("s4", open: page.open, load: page.load)
        late?.resume()
        await until { page.open == "s4" }
        #expect(page.open == "s4")
        #expect(page.arrivals == 0)
    }

    @Test("Where the episodes do not come, the mark goes back and Down asks for them again")
    func failure() async {
        let page = Page(), picker = SeasonPicker(rest: .milliseconds(10))
        page.fails = true
        picker.tab = "s2"
        picker.pick("s2", open: page.open, load: page.load)
        await until { page.loads.count == 1 && picker.picked == nil }
        #expect(page.open == "s1")
        page.fails = false
        picker.enter(open: page.open, load: page.load) { page.arrivals += 1 }
        await until { page.arrivals == 1 }
        #expect(page.open == "s2")
    }

    @Test("Coming in, the focus finds only the marked season; a single season takes none")
    func reach() {
        func can(_ season: String, inside: Bool, reachable: Bool = true, count: Int = 3) -> Bool {
            SeasonPicker.canFocus(season, marked: "s2", isInside: inside, isReachable: reachable, count: count)
        }
        #expect(can("s2", inside: false))
        #expect(!can("s1", inside: false) && !can("s3", inside: false))
        #expect(can("s1", inside: true) && can("s3", inside: true))
        // From the buttons, Down leads past the bar.
        #expect(!can("s2", inside: false, reachable: false))
        #expect(!can("s2", inside: false, count: 1) && !can("s2", inside: true, count: 1))
    }

    @Test("Up from the episodes leads to the open season, or to Play where there is only one")
    func upMove() {
        #expect(EpisodeUpMove.target(seasons: 1) == .play)
        #expect(EpisodeUpMove.target(seasons: 2) == .seasonBar)
        #expect(EpisodeUpMove.target(seasons: 24) == .seasonBar)
    }
}
