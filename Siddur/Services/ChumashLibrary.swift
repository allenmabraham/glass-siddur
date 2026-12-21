import Foundation

/// The Five Books of Moses ship inside the app (Resources/Chumash, produced by
/// Tools/fetch-chumash.js): a small index of books, parshiyot and aliyot that loads
/// at first use, and one raw-DEFLATE JSON file per book that is inflated and parsed
/// only when a passage from that book is opened. Nothing here touches the network.
enum ChumashLibrary {
    struct Source: Codable, Hashable, Sendable {
        let versionTitle: String
        let license: String
    }

    struct Index: Codable, Sendable {
        struct ParshaEntry: Codable, Sendable {
            let id: String
            let title: String
            let heTitle: String
            let book: Int
            /// [startChapter, startVerse, endChapter, endVerse] for each of the seven aliyot.
            let aliyot: [[Int]]
            let maftir: [Int]?
        }
        let sources: [String: Source]
        let books: [ChumashBookInfo]
        let parshiyot: [ParshaEntry]
    }

    enum LoadError: LocalizedError {
        case missingResource(String)
        case corrupt(String)

        var errorDescription: String? {
            switch self {
            case .missingResource(let name): "The bundled text “\(name)” is missing from the app."
            case .corrupt(let name): "The bundled text “\(name)” could not be read."
            }
        }
    }

    // MARK: - Index

    static let index: Index = {
        guard let url = Bundle.main.url(forResource: "chumash-index", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode(Index.self, from: data)
        else { return Index(sources: [:], books: [], parshiyot: []) }
        return index
    }()

    static var books: [ChumashBookInfo] { index.books }
    static var sources: [String: Source] { index.sources }

    static let parshiyot: [Parsha] = index.parshiyot.enumerated().map { number, entry in
        func range(_ r: [Int]) -> VerseRange {
            VerseRange(start: VerseRef(book: entry.book, chapter: r[0], verse: r[1]),
                       end: VerseRef(book: entry.book, chapter: r[2], verse: r[3]))
        }
        return Parsha(number: number, slug: entry.id, title: entry.title, heTitle: entry.heTitle, book: entry.book,
                      aliyot: entry.aliyot.map(range), maftir: entry.maftir.map(range))
    }

    static func parsha(_ number: Int) -> Parsha? { parshiyot[safe: number] }

    static func parshiyot(inBook book: Int) -> [Parsha] { parshiyot.filter { $0.book == book } }

    static func parsha(containing ref: VerseRef) -> Parsha? { parshiyot.first { $0.range.contains(ref) } }

    /// The aliyah (0–6) of `parsha` that `ref` falls in.
    static func aliyah(of ref: VerseRef, in parsha: Parsha) -> Int? {
        parsha.aliyot.firstIndex { $0.contains(ref) }
    }

    /// Every verse in `range`, in order.
    static func refs(in range: VerseRange) -> [VerseRef] {
        guard let book = books[safe: range.start.book] else { return [] }
        var out: [VerseRef] = []
        for chapter in range.start.chapter...range.end.chapter {
            let first = chapter == range.start.chapter ? range.start.verse : 1
            let last = chapter == range.end.chapter ? range.end.verse : (book.verses[safe: chapter - 1] ?? 0)
            guard first <= last else { continue }
            for verse in first...last { out.append(VerseRef(book: range.start.book, chapter: chapter, verse: verse)) }
        }
        return out
    }

    // MARK: - Books

    nonisolated(unsafe) private static var cache: [Int: [[ChumashVerse]]] = [:]
    nonisolated(unsafe) private static var recent: [Int] = []
    private static let lock = NSLock()
    /// A book is a few MB once decoded; the reader rarely needs more than the current one and its neighbor.
    private static let maxCachedBooks = 2

    /// The verses of `range`, decoding its book if it isn't already in memory.
    static func verses(in range: VerseRange) throws -> [ChumashVerse] {
        let chapters = try book(range.start.book)
        return refs(in: range).compactMap { chapters[safe: $0.chapter - 1]?[safe: $0.verse - 1] }
    }

    static func verse(_ ref: VerseRef) throws -> ChumashVerse? {
        try book(ref.book)[safe: ref.chapter - 1]?[safe: ref.verse - 1]
    }

    /// All chapters of a book, each an array of verses.
    static func book(_ number: Int) throws -> [[ChumashVerse]] {
        lock.lock()
        if let hit = cache[number] {
            recent.removeAll { $0 == number }; recent.append(number)
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let info = books[safe: number] else { throw LoadError.missingResource("book \(number)") }
        guard let url = Bundle.main.url(forResource: info.id, withExtension: "chumash") else {
            throw LoadError.missingResource(info.title)
        }
        let decoded = try decodeBook(Data(contentsOf: url), book: number, name: info.title)
        lock.lock()
        cache[number] = decoded
        recent.removeAll { $0 == number }; recent.append(number)
        while recent.count > maxCachedBooks { cache[recent.removeFirst()] = nil }
        lock.unlock()
        return decoded
    }

    /// Inflates and parses one `<book>.chumash` file. Each verse is
    /// `[mikra, onkelos, english, [rashiHebrew…], [rashiEnglish…]]`.
    static func decodeBook(_ compressed: Data, book: Int, name: String = "book") throws -> [[ChumashVerse]] {
        guard let inflated = try? (compressed as NSData).decompressed(using: .zlib) as Data,
              let root = try? JSONSerialization.jsonObject(with: inflated) as? [String: Any],
              let chapters = root["chapters"] as? [[[Any]]]
        else { throw LoadError.corrupt(name) }
        return chapters.enumerated().map { c, verses in
            verses.enumerated().map { v, fields in
                ChumashVerse(ref: VerseRef(book: book, chapter: c + 1, verse: v + 1),
                             mikra: fields[safe: 0] as? String ?? "",
                             onkelos: fields[safe: 1] as? String ?? "",
                             english: fields[safe: 2] as? String ?? "",
                             rashiHebrew: fields[safe: 3] as? [String] ?? [],
                             rashiEnglish: fields[safe: 4] as? [String] ?? [])
            }
        }
    }

    /// Whether a book is decoded and in memory (for tests and diagnostics).
    static func isCached(_ book: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return cache[book] != nil
    }

    /// Total bytes of the bundled Chumash, shown in Settings.
    static var bundleSize: Int {
        let urls = books.compactMap { Bundle.main.url(forResource: $0.id, withExtension: "chumash") }
            + [Bundle.main.url(forResource: "chumash-index", withExtension: "json")].compactMap { $0 }
        return urls.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}
