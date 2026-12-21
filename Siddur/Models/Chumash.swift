import Foundation

/// A verse of the Torah. `book` is 0–4 (Genesis–Deuteronomy); chapter and verse are 1-based.
struct VerseRef: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let book: Int
    let chapter: Int
    let verse: Int

    static func < (a: VerseRef, b: VerseRef) -> Bool {
        (a.book, a.chapter, a.verse) < (b.book, b.chapter, b.verse)
    }

    var description: String { "\(ChumashLibrary.books[safe: book]?.title ?? "?") \(chapter):\(verse)" }
    /// Stable string used as a scroll and selection identifier.
    var key: String { "\(book).\(chapter).\(verse)" }
}

/// An inclusive span of verses within one book.
struct VerseRange: Hashable, Codable, Sendable, CustomStringConvertible {
    let start: VerseRef
    let end: VerseRef

    func contains(_ ref: VerseRef) -> Bool { start <= ref && ref <= end }

    func intersection(_ other: VerseRange) -> VerseRange? {
        let lo = max(start, other.start), hi = min(end, other.end)
        return lo <= hi ? VerseRange(start: lo, end: hi) : nil
    }

    /// "Genesis 44:18–47:27", or "Genesis 45:1–7" inside one chapter.
    var description: String {
        let book = ChumashLibrary.books[safe: start.book]?.title ?? ""
        if start.chapter == end.chapter {
            return start.verse == end.verse ? "\(book) \(start.chapter):\(start.verse)" : "\(book) \(start.chapter):\(start.verse)–\(end.verse)"
        }
        return "\(book) \(start.chapter):\(start.verse)–\(end.chapter):\(end.verse)"
    }

    /// The same span with Hebrew numerals, as a printed Chumash heads its pages: "מד, יח – מז, כז".
    var hebrewDescription: String {
        let a = "\(HebrewNumeral.string(start.chapter)), \(HebrewNumeral.string(start.verse))"
        let b = start.chapter == end.chapter
            ? HebrewNumeral.string(end.verse)
            : "\(HebrewNumeral.string(end.chapter)), \(HebrewNumeral.string(end.verse))"
        return start == end ? a : "\(a) – \(b)"
    }
}

/// One of the five books.
struct ChumashBookInfo: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let heTitle: String
    /// Number of verses in each chapter.
    let verses: [Int]

    var chapterCount: Int { verses.count }
}

/// A weekly portion with its seven aliyot and maftir.
struct Parsha: Hashable, Identifiable, Sendable {
    /// 0 (Bereshit) … 53 (V'Zot HaBerachah), the order of the reading cycle.
    let number: Int
    let slug: String
    let title: String
    let heTitle: String
    let book: Int
    let aliyot: [VerseRange]
    let maftir: VerseRange?

    var id: Int { number }
    var range: VerseRange { VerseRange(start: aliyot[0].start, end: aliyot[aliyot.count - 1].end) }

    /// The heading a printed Chumash uses: "פרשת ויגש".
    var heading: String { "פרשת \(heTitle)" }
}

/// The aliyah names a printed Chumash sets in its margins.
enum Aliyah {
    static let hebrew = ["ראשון", "שני", "שלישי", "רביעי", "חמישי", "שישי", "שביעי"]
    static let english = ["First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh"]
    static let maftirHebrew = "מפטיר"

    static func hebrewName(_ index: Int) -> String { hebrew[safe: index] ?? "" }
    static func englishName(_ index: Int) -> String { english[safe: index] ?? "" }
}

/// One verse with everything bundled for it. Text is Sefaria's light HTML (see `HTMLText`).
struct ChumashVerse: Hashable, Identifiable, Sendable {
    let ref: VerseRef
    let mikra: String
    let onkelos: String
    let english: String
    let rashiHebrew: [String]
    let rashiEnglish: [String]

    var id: String { ref.key }
    var hasRashi: Bool { !rashiHebrew.isEmpty || !rashiEnglish.isEmpty }
}

/// What the Chumash reader opens: a whole parsha (with its aliyot) or one chapter.
enum ChumashPassage: Hashable, Codable, Sendable {
    case parsha(Int)
    case chapter(book: Int, chapter: Int)

    var range: VerseRange? {
        switch self {
        case .parsha(let number):
            return ChumashLibrary.parsha(number)?.range
        case .chapter(let book, let chapter):
            guard let count = ChumashLibrary.books[safe: book]?.verses[safe: chapter - 1] else { return nil }
            return VerseRange(start: VerseRef(book: book, chapter: chapter, verse: 1),
                              end: VerseRef(book: book, chapter: chapter, verse: count))
        }
    }

    var title: String {
        switch self {
        case .parsha(let number): ChumashLibrary.parsha(number)?.title ?? ""
        case .chapter(let book, let chapter): "\(ChumashLibrary.books[safe: book]?.title ?? "") \(chapter)"
        }
    }

    var heTitle: String {
        switch self {
        case .parsha(let number): ChumashLibrary.parsha(number)?.heading ?? ""
        case .chapter(let book, let chapter): "\(ChumashLibrary.books[safe: book]?.heTitle ?? "") פרק \(HebrewNumeral.string(chapter))"
        }
    }

    /// The parsha whose aliyot and progress this passage reads in.
    var parshaNumber: Int? {
        switch self {
        case .parsha(let number): number
        case .chapter: range.flatMap { ChumashLibrary.parsha(containing: $0.start)?.number }
        }
    }
}

/// Hebrew numerals as printed for chapters and verses: א … י, יא … טו → ט״ו, טז → ט״ז, קכ …
enum HebrewNumeral {
    private static let ones = ["", "א", "ב", "ג", "ד", "ה", "ו", "ז", "ח", "ט"]
    private static let tens = ["", "י", "כ", "ל", "מ", "נ", "ס", "ע", "פ", "צ"]
    private static let hundreds = ["", "ק", "ר", "ש", "ת"]

    /// Without geresh or gershayim, as verse numbers are set in a Chumash.
    static func string(_ n: Int) -> String {
        guard n > 0 else { return "" }
        var value = n
        var out = ""
        while value >= 400 { out += "ת"; value -= 400 }
        out += hundreds[value / 100]
        value %= 100
        if value == 15 { return out + "טו" }
        if value == 16 { return out + "טז" }
        out += tens[value / 10] + ones[value % 10]
        return out
    }

    /// With gershayim before the last letter (״) or a geresh after a single letter (׳).
    static func formatted(_ n: Int) -> String {
        let plain = string(n)
        guard plain.count > 1 else { return plain + "׳" }
        var chars = Array(plain)
        chars.insert("״", at: chars.count - 1)
        return String(chars)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
