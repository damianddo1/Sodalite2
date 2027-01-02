import Foundation
import SwiftUI
import Testing
@testable import Sodalite

@MainActor
struct TitlePageDataTests {
    private func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private func credits(_ json: String) throws -> [DiscoveryCredit] {
        let list: DiscoveryList<DiscoveryCredit> = try decode(json)
        return list.elements
    }

    private func person(_ name: String, _ type: String, role: String? = nil, tag: String? = nil) -> PersonInfo {
        PersonInfo(id: "jf-\(name)", name: name, role: role, type: type, primaryImageTag: tag)
    }

    private func groups(
        crew: [DiscoveryCredit] = [], cast: [DiscoveryCredit] = [], people: [PersonInfo] = [], isSeries: Bool = false
    ) -> [CreditGroup] {
        TitleCredits.groups(crew: crew, cast: cast, people: people, isSeries: isSeries) { person in
            person.primaryImageTag.map { URL(string: "http://192.0.2.10/\(person.id)?\($0)")! }
        }
    }

    // MARK: Decoding

    @Test("a title with everything")
    func fullTitle() throws {
        let title: DiscoveryTitle = try decode("""
        {"key":"movie:1","type":"movie","title":"A","owned":false,"status":"available","critics":91,
         "imdb":{"score":7.4,"votes":null},"tagline":"T","partial":true,
         "crew":[{"id":5,"name":"Ann","role":"Writer","job":"Novel","photo":"/a.jpg"}],
         "cast":[{"id":6,"name":"Ben","role":"Sam","photo":null},{"id":7},null,"x"]}
        """)
        #expect(title.item.critics == 91)
        #expect(title.item.imdb?.score == 7.4 && title.item.imdb?.votes == nil)
        #expect(title.partial && title.tagline == "T")
        #expect(title.crew.first?.job == "Novel")
        #expect(title.cast.map(\.name) == ["Ben"])
    }

    @Test("only the five required fields")
    func bareTitle() throws {
        let title: DiscoveryTitle = try decode(
            #"{"key":"tv:1","type":"series","title":"A","owned":false,"status":"available","imdb":null,"critics":null}"#)
        #expect(title.crew.isEmpty && title.cast.isEmpty && !title.partial)
        #expect(title.item.critics == nil && title.item.imdb == nil)
    }

    @Test("a person with nothing known, and one with a broken entry")
    func people() throws {
        let bare: DiscoveryPerson = try decode("{}")
        #expect(bare.name == nil && bare.inLibrary.isEmpty && bare.elsewhere.isEmpty)
        let person: DiscoveryPerson = try decode("""
        {"id":9,"name":"Ann","inLibrary":[{"key":"movie:1","type":"movie","title":"A","role":"Sam"},{"title":"no key"}],
         "elsewhere":[{"key":"tv:2","type":"series","title":"B","role":null}]}
        """)
        #expect(person.inLibrary.map(\.role) == ["Sam"])
        #expect(person.elsewhere.map(\.item.key) == ["tv:2"])
    }

    // MARK: Key

    @Test("a key needs a film or show and a TMDB id")
    func keys() {
        #expect(DiscoveryKey.make(.movie, tmdbID: 27205) == "movie:27205")
        #expect(DiscoveryKey.make(.series, tmdbID: 1399) == "tv:1399")
        #expect(DiscoveryKey.make(.episode, tmdbID: 1) == nil)
        #expect(DiscoveryKey.make(.movie, tmdbID: nil) == nil)
        #expect(DiscoveryKey.make(.movie, tmdbID: 0) == nil)
    }

    // MARK: Cast & Crew

    @Test("director and writer in one is shown once, and again among the cast")
    func onePersonManyJobs() throws {
        let crew = try credits("""
        [{"id":1,"name":"Ann","role":"Director"},{"id":1,"name":"Ann","role":"Writer","job":"Screenplay"},
         {"id":2,"name":"Ben","role":"Writer","job":"Novel"}]
        """)
        let cast = try credits(#"[{"id":3,"name":"Cy","role":"Sam"},{"id":1,"name":"Ann","role":"Cook"}]"#)
        let result = groups(crew: crew, cast: cast)
        #expect(result.map(\.kind) == [.directors, .writers, .cast])
        #expect(result.map { $0.people.map(\.name) } == [["Ann"], ["Ben"], ["Cy", "Ann"]])
        #expect(result[1].people[0].caption(in: .writers) == "Novel")
        #expect(Set(result.flatMap(\.people).map(\.id)).count == 4)
    }

    @Test("a group with nobody in it is left out")
    func emptyGroups() throws {
        let crew = try credits(#"[{"id":1,"name":"Ann","role":"Director"},{"id":2,"name":"Ben","role":"Director"}]"#)
        let result = groups(crew: crew)
        #expect(result.map(\.kind) == [.directors])
        #expect(result[0].people.count == 2)
        #expect(groups().isEmpty)
    }

    @Test("without the service the row is made of Jellyfin's people")
    func jellyfinOnly() {
        let result = groups(people: [
            person("Cy", "Actor", role: "Sam", tag: "t"), person("Ann", "Director", role: "Director"),
            person("Ben", "Writer", role: "Story"), person("Di", "Producer"), person("Ed", "GuestStar"),
        ])
        #expect(result.map { $0.people.map(\.name) } == [["Ann"], ["Ben"], ["Cy", "Ed"]])
        #expect(result[0].people[0].role == nil)
        #expect(result[1].people[0].role == "Story")
        #expect(result[2].people[0].jellyfinID == "jf-Cy")
        #expect(result[2].people[0].photos.count == 1)
    }

    @Test("each half falls back on its own, and Jellyfin lends its photo and id")
    func mixed() throws {
        let cast = try credits(#"[{"id":3,"name":"Zoë","role":"Sam","photo":"/z.jpg"},{"id":4,"name":"Cy","role":"Al"}]"#)
        let result = groups(cast: cast, people: [
            person("zoe", "Actor", tag: "t"), person("Ann", "Director"), person("Cy", "Actor", tag: "u"),
        ])
        #expect(result.map(\.kind) == [.directors, .cast])
        let zoe = result[1].people[0]
        #expect(zoe.tmdbID == 3 && zoe.jellyfinID == "jf-zoe")
        #expect(zoe.photos.map { $0.host() } == ["image.tmdb.org", "192.0.2.10"])
        #expect(zoe.photos[0].absoluteString == "https://image.tmdb.org/t/p/h632/z.jpg")
        #expect(result[1].people[1].photos.map { $0.host() } == ["192.0.2.10"])
    }

    @Test("a show leads with its creators, or with directors where none is named")
    func shows() throws {
        let crew = try credits(#"[{"id":1,"name":"Ann","role":"Creator"},{"id":2,"name":"Ben","role":"Writer"}]"#)
        #expect(groups(crew: crew, isSeries: true).map(\.kind) == [.creators, .writers])
        #expect(groups(people: [person("Ann", "Director")], isSeries: true).map(\.kind) == [.directors])
    }

    // MARK: Scores

    @Test("scores come from the service first, then from what the app already had")
    func scores() throws {
        let known: DiscoveryItem = try decode(
            #"{"key":"movie:1","type":"movie","title":"A","imdb":{"score":8.1},"critics":70}"#)
        let external = ExternalRatings(tmdb: 6, imdb: 7.2, rottenTomatoes: 55)
        func resolve(_ item: DiscoveryItem?, _ external: ExternalRatings?, waiting: Bool = false, on: Bool = true) -> TitleScores {
            .resolve(discovery: item, item: nil, external: external, isWaiting: waiting, showsCommunity: on, showsCritics: on)
        }
        #expect(resolve(known, external) == TitleScores(imdb: 8.1, tomatoes: 70))
        #expect(resolve(nil, external) == TitleScores(imdb: 7.2, tomatoes: 55))
        #expect(resolve(nil, nil) == TitleScores())
        #expect(resolve(known, external, on: false) == TitleScores())
    }

    @Test("Letterboxd follows the community switch and Metacritic the critics', and a missing one is left out")
    func moreScores() throws {
        func title(_ extra: String) throws -> DiscoveryTitle {
            try decode(#"{"key":"movie:1","type":"movie","title":"A","imdb":{"score":8.1},"critics":70\#(extra)}"#)
        }
        func resolve(_ title: DiscoveryTitle, community: Bool = true, critics: Bool = true) -> TitleScores {
            .resolve(discovery: title.item, title: title, item: nil, external: nil, isWaiting: false,
                     showsCommunity: community, showsCritics: critics)
        }
        let all = try title(#","letterboxd":{"score":4.1,"votes":9},"metacritic":74"#)
        #expect(resolve(all) == TitleScores(imdb: 8.1, tomatoes: 70, letterboxd: 4.1, metacritic: 74))
        #expect(resolve(all, community: false) == TitleScores(tomatoes: 70, metacritic: 74))
        #expect(resolve(all, critics: false) == TitleScores(imdb: 8.1, letterboxd: 4.1))
        let none = TitleScores(imdb: 8.1, tomatoes: 70)
        for extra in ["", #","letterboxd":null,"metacritic":null"#, #","letterboxd":{"score":null},"metacritic":"soon""#,
                      #","letterboxd":{"score":0},"metacritic":140"#, #","letterboxd":{"score":41}"#] {
            #expect(resolve(try title(extra)) == none, "\(extra)")
        }
    }

    @Test("a line that is too long loses Metacritic first, then Letterboxd, and nothing else")
    func shortened() {
        let all = TitleScores(imdb: 8.1, tomatoes: 70, letterboxd: 4.1, metacritic: 74)
        #expect(all.shortened == [
            all, TitleScores(imdb: 8.1, tomatoes: 70, letterboxd: 4.1), TitleScores(imdb: 8.1, tomatoes: 70)])
        #expect(TitleScores(imdb: 8.1).shortened == [TitleScores(imdb: 8.1)])
    }

    #if os(tvOS)
    @Test("the line drops scores instead of running past the page")
    @MainActor func fits() {
        let scores = TitleScores(imdb: 8.1, tomatoes: 70, letterboxd: 4.1, metacritic: 74)
        func width(in room: CGFloat) -> CGFloat {
            UIHostingController(rootView: TitleDetailsLine(scores: scores, details: ["4K"]))
                .sizeThatFits(in: CGSize(width: room, height: 100)).width
        }
        let all = width(in: 1820), some = width(in: all - 1), few = width(in: some - 1)
        #expect(all <= 1820 && some < all - 60 && few < some - 60 && few > 150)
    }
    #endif

    // MARK: Facts and credit lines

    @Test("facts leave out what nobody knows, and take the service's where Jellyfin has none")
    func facts() throws {
        let known: DiscoveryItem = try decode("""
        {"key":"movie:1","type":"movie","title":"A","year":1999,"certification":"PG","runtimeMinutes":100}
        """)
        let bare: DiscoveryItem = try decode(#"{"key":"movie:1","type":"movie","title":"A"}"#)
        let item = JellyfinItem(discovery: bare, serverID: "s1")
        #expect(TitleFacts.line(for: item, discovery: nil).isEmpty)
        let line = TitleFacts.line(for: item, discovery: known)
        #expect(line.count == 3 && line.prefix(2) == ["1999", "PG"])
        #expect(TitleFacts.line(for: item, discovery: known, seasons: "2 Seasons").last == "2 Seasons")
    }

    @Test("up to three genres, the title's own first, and no line for a title without any")
    func genres() {
        let all = ["Action", " ", "Science Fiction", "Thriller", "Drama"]
        #expect(TitleFacts.genres(of: all, discovery: ["Comedy"], isSettled: true) == ["Action", "Science Fiction", "Thriller"])
        #expect(TitleFacts.genres(of: nil, discovery: ["Comedy"], isSettled: false) == ["Comedy"])
        #expect(TitleFacts.genres(of: [""], discovery: ["Comedy"], isSettled: true) == ["Comedy"])
        #expect(TitleFacts.genres(of: nil, discovery: nil, isSettled: false) == nil)
        #expect(TitleFacts.genres(of: [], discovery: [], isSettled: true) == [])
    }

    #if os(tvOS)
    @Test("one label for one director, another for two, and none for nobody")
    func creditLines() throws {
        let one = groups(people: [person("Ann", "Director"), person("Cy", "Actor")])
        let two = groups(people: [person("Ann", "Director"), person("Ben", "Director")])
        #expect(TitleCreditLine.lines(for: one).map(\.names) == ["Ann", "Cy"])
        #expect(TitleCreditLine.lines(for: two).map(\.names) == ["Ann, Ben"])
        #expect(TitleCreditLine.lines(for: one)[0].label != TitleCreditLine.lines(for: two)[0].label)
        #expect(TitleCreditLine.lines(for: []).isEmpty)
    }
    #endif
}

@Suite("Person facts")
struct PersonFactsTests {
    private let english = Locale(identifier: "en_US")

    private func day(_ text: String) -> Date { DiscoveryMark.day(from: text)! }

    @Test("age counts to today, or to the day somebody died")
    func ages() {
        let alive = PersonFacts.life(
            born: "1971-05-14", died: nil, birthplace: "Bergen", now: day("2026-05-13"), locale: english)
        #expect(alive.count == 1 && alive[0].contains("May 14, 1971") && alive[0].contains("Bergen") && alive[0].contains("54"))
        let dead = PersonFacts.life(
            born: "1971-05-14", died: "2021-05-14", birthplace: nil, now: day("2026-01-01"), locale: english)
        #expect(dead.count == 2 && !dead[0].contains("50") && dead[1].contains("50"))
    }

    @Test("what nobody knows leaves no line, and a broken date no age")
    func missing() throws {
        #expect(PersonFacts.life(born: nil, died: nil, birthplace: "", now: Date(), locale: english).isEmpty)
        #expect(PersonFacts.life(born: "soon", died: nil, birthplace: nil, now: Date(), locale: english).isEmpty)
        #expect(PersonFacts.life(born: "3000-01-01", died: nil, birthplace: nil, now: Date(), locale: english).count == 1)
        let bare = try JSONDecoder().decode(DiscoveryPerson.self, from: Data("{}".utf8))
        let facts = PersonFacts(name: "Ann", person: bare)
        #expect(facts.name == "Ann" && facts.life.isEmpty && facts.photos.isEmpty && facts.biography == nil)
    }

    @Test("the portrait comes from TMDB's public pictures")
    func photo() throws {
        let person = try JSONDecoder().decode(DiscoveryPerson.self, from: Data(#"{"photo":"/a.jpg"}"#.utf8))
        #expect(PersonFacts(name: "", person: person).photos.map(\.absoluteString) == ["https://image.tmdb.org/t/p/h632/a.jpg"])
    }
}

@Suite("Title logos from TMDB")
struct TitleLogoTests {
    @Test("a picture gets its public address; a vector file or nothing gets none")
    func address() {
        #expect(SeerrImageURL.titleLogo(path: "/a.png")?.absoluteString == "https://image.tmdb.org/t/p/w500/a.png")
        #expect(SeerrImageURL.titleLogo(path: "/a.SVG") == nil)
        #expect(SeerrImageURL.titleLogo(path: "") == nil)
        #expect(SeerrImageURL.titleLogo(path: nil) == nil)
    }
}
