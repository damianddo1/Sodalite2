import CoreText
import Testing
@testable import Sodalite

struct AppTypeTests {

    @Test("Inter is in the bundle and answers to its name")
    func interLoads() {
        #expect(AppType.interFont(size: 27, weight: 540) != nil)
    }

    /// A variable font ignores a weight it was asked for the wrong way, and the text still draws.
    @Test("an exact weight reaches the font's axis")
    func weightIsApplied() throws {
        func width(_ weight: CGFloat) throws -> CGFloat {
            let font = try #require(AppType.interFont(size: 80, weight: weight))
            var glyphs = [CGGlyph](repeating: 0, count: 4)
            var characters = Array("Home".utf16)
            CTFontGetGlyphsForCharacters(font, &characters, &glyphs, 4)
            return CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, nil, 4)
        }
        #expect(try width(540) < width(590))
        #expect(try width(590) < width(720))
    }
}
