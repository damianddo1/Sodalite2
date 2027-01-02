import Foundation
import Testing
@testable import Sodalite

/// The ring around an episode card. It used to carry three meanings (focused, selected, the series'
/// current episode), two of which always landed on the same card: the page resolves its play target
/// from the selected episode first, so "selected" and "what Play does" were the same answer drawn
/// twice, in two colours, at two widths. With the accent themes in the catalog the selected tint and
/// the focus role are also near neighbours, so the third ring was mostly invisible anyway.
///
/// Two meanings are left. Focus wins over the play target: a ring has to answer "you are here"
/// before it answers "this is where Play goes".
///
/// On Apple TV only focus draws a ring: a second one looked like a second cursor. There the play target is
/// named by a label on its card.
struct EpisodeCardStrokeTests {

    @Test("A card that is neither focused nor the play target draws no ring")
    func plainCard() {
        #expect(EpisodeCardStroke.role(isFocused: false, isPlayTarget: false) == .none)
        #expect(EpisodeCardStroke.none.lineWidth == 0)
    }

    @Test("The play target draws the thinner ring")
    func playTargetRing() {
        #expect(EpisodeCardStroke.role(isFocused: false, isPlayTarget: true, ringsPlayTarget: true) == .playTarget)
        #expect(EpisodeCardStroke.playTarget.lineWidth == 3)
    }

    @Test("Focus draws the thickest ring")
    func focusRing() {
        #expect(EpisodeCardStroke.role(isFocused: true, isPlayTarget: false) == .focused)
        #expect(EpisodeCardStroke.focused.lineWidth == 4)
    }

    @Test("Focus outranks the play target on the card that is both")
    func focusBeatsPlayTarget() {
        #expect(EpisodeCardStroke.role(isFocused: true, isPlayTarget: true) == .focused)
    }

    /// The guard against a third ring creeping back in: the card that Play acts on and the card the
    /// panel is showing are one card, and a separate "selected" ring would say so a second time.
    @Test("The card knows exactly three ring states")
    func vocabularyIsClosed() {
        #expect(EpisodeCardStroke.allCases.count == 3)
    }

    #if os(tvOS)
    @Test("On Apple TV the play target has no ring of its own")
    func televisionRingsFocusOnly() {
        #expect(EpisodeCardStroke.role(isFocused: false, isPlayTarget: true) == .none)
        #expect(EpisodeCardStroke.role(isFocused: true, isPlayTarget: true) == .focused)
    }
    #endif

    @Test("The card Play would start says Continue when partly watched, otherwise Up Next")
    func label() {
        #expect(EpisodeCardLabel.of(isPlayTarget: true, positionTicks: 1) == .continue)
        #expect(EpisodeCardLabel.of(isPlayTarget: true, positionTicks: 0) == .upNext)
        #expect(EpisodeCardLabel.of(isPlayTarget: false, positionTicks: 1) == nil)
        #expect(EpisodeCardLabel.of(isPlayTarget: false, positionTicks: 0) == nil)
    }
}
