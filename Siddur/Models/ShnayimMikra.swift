import Foundation

/// How the Chumash reader orders Mikra and Targum.
enum ShnayimMikraMode: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Each pasuk twice, then its Onkelos.
    case verse
    /// A whole aliyah twice, then the aliyah's Onkelos.
    case aliyah
    /// The whole parsha (or perek) twice, then all of its Onkelos.
    case passage
    /// The Chumash read once, with Onkelos, Rashi and English as chosen.
    case study

    var id: String { rawValue }

    var title: String {
        switch self {
        case .verse: "Verse by verse"
        case .aliyah: "Aliyah by aliyah"
        case .passage: "Whole parsha"
        case .study: "Chumash study"
        }
    }

    func title(for passage: ChumashPassage) -> String {
        if self == .passage, case .chapter = passage { return "Whole perek" }
        return title
    }

    var heTitle: String {
        switch self {
        case .verse: "פסוק פסוק"
        case .aliyah: "עלייה עלייה"
        case .passage: "כל הפרשה"
        case .study: "לימוד חומש"
        }
    }

    var summary: String {
        switch self {
        case .verse: "Each pasuk twice, then Onkelos"
        case .aliyah: "Each aliyah twice, then its Onkelos"
        case .passage: "Everything twice, then all of Onkelos"
        case .study: "Mikra once, with the commentaries you choose"
        }
    }

    var symbol: String {
        switch self {
        case .verse: "text.line.first.and.arrowtriangle.forward"
        case .aliyah: "text.justify.leading"
        case .passage: "book.pages"
        case .study: "text.book.closed"
        }
    }

    /// Whether this structure fulfils Shnayim Mikra v'Echad Targum, and so records progress.
    var countsAsShnayimMikra: Bool { self != .study }
}

/// A piece of one verse's text as it appears in the reading order.
enum VerseText: Hashable, Sendable {
    /// The Hebrew of the pasuk; `reading` is 1 or 2.
    case mikra(reading: Int)
    case onkelos
}

/// Which pass through the text a stretch of the reader belongs to.
enum ReadingPass: Hashable, Sendable {
    case mikra(reading: Int)
    case onkelos

    var heTitle: String {
        switch self {
        case .mikra(1): "מקרא"
        case .mikra: "מקרא · שנית"
        case .onkelos: "תרגום אונקלוס"
        }
    }

    var title: String {
        switch self {
        case .mikra(1): "First reading"
        case .mikra: "Second reading"
        case .onkelos: "Targum Onkelos"
        }
    }
}

/// A run of verses read as a unit: an aliyah, or the part of one that falls in a perek.
struct ReadingSegment: Hashable, Sendable {
    let parsha: Int
    let aliyah: Int
    let range: VerseRange

    var anchor: String { Self.anchor(parsha: parsha, aliyah: aliyah) }

    static func anchor(parsha: Int, aliyah: Int) -> String { "a\(parsha).\(aliyah)" }

    /// False for the part of an aliyah that a perek cuts off: reading it doesn't finish the aliyah.
    var isWholeAliyah: Bool { ChumashLibrary.parsha(parsha)?.aliyot[safe: aliyah] == range }

    /// Whether reading this segment in `mode` can be marked as Shnayim Mikra done.
    func recordsProgress(in mode: ShnayimMikraMode) -> Bool { mode.countsAsShnayimMikra && isWholeAliyah }
}

/// One row of the reader, in reading order.
struct ChumashLine: Hashable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable {
        /// `primary` is false where an aliyah is announced again in a later pass.
        case aliyahHeading(ReadingSegment, primary: Bool)
        case chapterHeading(book: Int, chapter: Int)
        case pass(ReadingPass)
        /// One verse; `companions` is true where its English and Rashi belong (once per verse).
        case verse(VerseRef, texts: [VerseText], companions: Bool)
        /// The end of a stretch that can be marked read.
        case completion([ReadingSegment])
    }

    let id: String
    let kind: Kind
}

/// Builds the order of reading for a passage in a given structure.
enum ShnayimMikraPlan {
    /// The aliyot (or parts of aliyot) a passage covers, in order.
    static func segments(for passage: ChumashPassage) -> [ReadingSegment] {
        guard let range = passage.range else { return [] }
        switch passage {
        case .parsha(let number):
            guard let parsha = ChumashLibrary.parsha(number) else { return [] }
            return parsha.aliyot.enumerated().map { ReadingSegment(parsha: number, aliyah: $0.offset, range: $0.element) }
        case .chapter:
            return ChumashLibrary.parshiyot.flatMap { parsha in
                parsha.aliyot.enumerated().compactMap { index, aliyah in
                    aliyah.intersection(range).map { ReadingSegment(parsha: parsha.number, aliyah: index, range: $0) }
                }
            }
        }
    }

    static func lines(for passage: ChumashPassage, mode: ShnayimMikraMode, onkelosInStudy: Bool = true) -> [ChumashLine] {
        let segments = segments(for: passage)
        var lines: [ChumashLine] = []
        var announcedChapters: Set<String> = []

        /// Appends a segment's verses, with a chapter heading where a perek begins (or where the passage opens mid-perek).
        func verses(_ segment: ReadingSegment, texts: [VerseText], companions: Bool, tag: String, chapters: Bool) {
            for ref in ChumashLibrary.refs(in: segment.range) {
                let id = "c\(ref.book).\(ref.chapter)\(tag)"
                if chapters, ref.verse == 1 || ref == segments.first?.range.start, announcedChapters.insert(id).inserted {
                    lines.append(ChumashLine(id: id, kind: .chapterHeading(book: ref.book, chapter: ref.chapter)))
                }
                lines.append(ChumashLine(id: "v\(ref.key)\(tag)", kind: .verse(ref, texts: texts, companions: companions)))
            }
        }

        func heading(_ segment: ReadingSegment, tag: String = "") {
            lines.append(ChumashLine(id: segment.anchor + tag, kind: .aliyahHeading(segment, primary: tag.isEmpty)))
        }

        switch mode {
        case .verse:
            for segment in segments {
                heading(segment)
                verses(segment, texts: [.mikra(reading: 1), .mikra(reading: 2), .onkelos], companions: true, tag: "", chapters: true)
                lines.append(ChumashLine(id: "e\(segment.anchor)", kind: .completion([segment])))
            }
        case .aliyah:
            for segment in segments {
                heading(segment)
                for (pass, tag) in [(ReadingPass.mikra(reading: 1), ""), (.mikra(reading: 2), "~2"), (.onkelos, "~t")] {
                    lines.append(ChumashLine(id: "p\(segment.anchor)\(tag)", kind: .pass(pass)))
                    let text: VerseText = if case .mikra(let n) = pass { .mikra(reading: n) } else { .onkelos }
                    verses(segment, texts: [text], companions: tag.isEmpty, tag: tag, chapters: tag.isEmpty)
                }
                lines.append(ChumashLine(id: "e\(segment.anchor)", kind: .completion([segment])))
            }
        case .passage:
            for (pass, tag) in [(ReadingPass.mikra(reading: 1), ""), (.mikra(reading: 2), "~2"), (.onkelos, "~t")] {
                lines.append(ChumashLine(id: "pass\(tag)", kind: .pass(pass)))
                let text: VerseText = if case .mikra(let n) = pass { .mikra(reading: n) } else { .onkelos }
                for segment in segments {
                    // The first pass carries the aliyah anchors that Jump To scrolls to.
                    heading(segment, tag: tag)
                    verses(segment, texts: [text], companions: tag.isEmpty, tag: tag, chapters: tag.isEmpty)
                }
            }
            lines.append(ChumashLine(id: "e-all", kind: .completion(segments)))
        case .study:
            let texts: [VerseText] = onkelosInStudy ? [.mikra(reading: 1), .onkelos] : [.mikra(reading: 1)]
            for segment in segments {
                heading(segment)
                verses(segment, texts: texts, companions: true, tag: "", chapters: true)
            }
        }
        return lines
    }

    /// The line in `newLines` that reads the same place as `id` did in `oldLines`, so a change
    /// of structure keeps the reader at the same pasuk. A verse maps to its first occurrence,
    /// a pass banner to the verse it introduces, and the end of an aliyah to its last verse.
    static func line(equivalentTo id: String, in oldLines: [ChumashLine], to newLines: [ChumashLine]) -> String? {
        if newLines.contains(where: { $0.id == id }), oldLines.first(where: { $0.id == id })?.kind == newLines.first(where: { $0.id == id })?.kind {
            return id
        }
        guard let index = oldLines.firstIndex(where: { $0.id == id }) else { return nil }
        let forward = oldLines[index...]
        let backward = oldLines[...index].reversed()
        let candidates: [ChumashLine] = switch oldLines[index].kind {
        case .completion: Array(backward)
        case .pass: Array(forward) + Array(backward)
        default: Array(forward)
        }
        for line in candidates {
            switch line.kind {
            case .verse(let ref, _, _):
                if let match = newLines.first(where: { if case .verse(ref, _, _) = $0.kind { true } else { false } }) {
                    return match.id
                }
            case .aliyahHeading(let segment, _):
                if let match = newLines.first(where: { $0.id == segment.anchor }) { return match.id }
            case .chapterHeading(let book, let chapter):
                if let match = newLines.first(where: { if case .chapterHeading(book, chapter) = $0.kind { true } else { false } }) {
                    return match.id
                }
            case .pass, .completion:
                continue
            }
        }
        return nil
    }

    /// How many times each verse's Mikra and Onkelos appear: (2, 1) for every Shnayim Mikra structure.
    static func counts(in lines: [ChumashLine]) -> [VerseRef: (mikra: Int, onkelos: Int)] {
        var out: [VerseRef: (mikra: Int, onkelos: Int)] = [:]
        for line in lines {
            guard case .verse(let ref, let texts, _) = line.kind else { continue }
            var entry = out[ref] ?? (0, 0)
            for text in texts {
                switch text {
                case .mikra: entry.mikra += 1
                case .onkelos: entry.onkelos += 1
                }
            }
            out[ref] = entry
        }
        return out
    }
}

/// The line a resize keeps in place. Lines move as the text reflows, so the one at the top
/// mid-gesture is a symptom of the resize, not a choice: hold the line from before the first
/// step until the resizing stops.
struct ReadingAnchor: Equatable {
    private(set) var line: String?

    mutating func hold(_ current: String?) -> String? {
        line = line ?? current
        return line
    }

    mutating func release() { line = nil }
}
