import Foundation

/// The head of a person's page, from whichever source answered.
struct PersonFacts: Equatable {
    var name: String
    var job: String?
    /// Date and place of birth, then age, or the date of death with the age reached.
    var life: [String] = []
    var biography: String?
    var photos: [URL] = []

    init(name: String, person: DiscoveryPerson, now: Date = Date(), locale: Locale = .current) {
        self.name = person.name ?? name
        job = person.job
        life = Self.life(born: person.born, died: person.died, birthplace: person.birthplace, now: now, locale: locale)
        biography = person.biography
        photos = [SeerrImageURL.profile(path: person.photo, size: .h632)].compactMap { $0 }
    }

    init(name: String, profile: PersonProfile?, photo: URL?) {
        self.name = profile?.name ?? name
        job = profile?.knownForDepartment
        biography = profile?.biography
        photos = [photo].compactMap { $0 }
    }

    static func life(born: String?, died: String?, birthplace: String?, now: Date, locale: Locale) -> [String] {
        let birth = born.flatMap(DiscoveryMark.day(from:))
        let death = died.flatMap(DiscoveryMark.day(from:))
        let age = birth.flatMap { years(from: $0, to: death ?? now) }
            .map { String(localized: "person.age \($0)", locale: locale) }
        var first: [String] = []
        if let birth { first.append(String(localized: "person.born \(date(birth, locale))", locale: locale)) }
        if let birthplace, !birthplace.isEmpty { first.append(birthplace) }
        var second: [String] = []
        if let death { second.append(String(localized: "person.died \(date(death, locale))", locale: locale)) }
        if let age { if death == nil { first.append(age) } else { second.append(age) } }
        return [first, second].filter { !$0.isEmpty }.map { $0.joined(separator: "  ·  ") }
    }

    /// Days come without a time, so they are read, written and counted in one fixed zone.
    private static let utc = TimeZone(identifier: "UTC")!

    private static func date(_ day: Date, _ locale: Locale) -> String {
        day.formatted(Date.FormatStyle(locale: locale, timeZone: utc).day().month(.wide).year())
    }

    private static func years(from: Date, to: Date) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        guard let years = calendar.dateComponents([.year], from: from, to: to).year, (0...130).contains(years) else { return nil }
        return years
    }
}
