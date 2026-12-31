#if os(tvOS)
import Foundation
import Testing
import UIKit
@testable import Sodalite

@MainActor
struct PlayerBarTests {
    private func item(_ json: String) throws -> JellyfinItem {
        try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))
    }

    @Test("A film shows its year and length over its name")
    func film() throws {
        let lines = PlayerBarLines(item: try item(
            #"{"Id":"m","Name":"A Film","Type":"Movie","ProductionYear":2026,"RunTimeTicks":80400000000}"#))
        #expect(lines.title == "A Film")
        #expect(lines.small?.hasPrefix("2026  ·  ") == true)
        #expect(lines.small?.contains("2") == true)
    }

    @Test("An episode shows where it belongs over the show's name")
    func episode() throws {
        let lines = PlayerBarLines(item: try item(
            #"{"Id":"e","Name":"No Signal","Type":"Episode","SeriesName":"A Show","ParentIndexNumber":2,"IndexNumber":4}"#))
        #expect(lines.title == "A Show")
        #expect(lines.small == "Season 2, Episode 4  ·  No Signal")
    }

    @Test("What is missing is left out")
    func bare() throws {
        #expect(PlayerBarLines(item: try item(#"{"Id":"m","Name":"A Film","Type":"Movie"}"#)).small == nil)
    }

    @Test("Times drop the leading zero", arguments: [
        ("00:08", "0:08"), ("-09:51", "-9:51"), ("12:44", "12:44"), ("1:02:03", "1:02:03"), ("-1:02:03", "-1:02:03"),
    ])
    func clocks(from: String, to: String) {
        #expect(PlayerBarTimes.unpadded(from) == to)
    }

    @Test("Chapter marks start off, and are kept")
    func chapterMarks() {
        let store = UserDefaults(suiteName: "test.chaptermarks.\(UUID())")!
        #expect(!PlaybackPreferences(store: store).showChapterMarks)
        PlaybackPreferences(store: store).showChapterMarks = true
        #expect(PlaybackPreferences(store: store).showChapterMarks)
    }

    @Test("A faded-out shade leaves the screen")
    func scrimLeaves() async throws {
        let scrim = ControlScrimView(isBottomOnly: true)
        scrim.setVisible(false)
        #expect(scrim.isHidden)
        scrim.setVisible(true)
        #expect(!scrim.isHidden)
    }
}
#endif
