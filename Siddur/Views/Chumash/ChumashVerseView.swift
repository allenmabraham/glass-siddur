import SwiftUI

/// How a verse's companions (English, Rashi) sit beside its Hebrew. Widths are physical:
/// `left` holds the companions and `right` the Hebrew, as on the facing pages of a Chumash.
enum VerseColumns: Equatable {
    case stacked
    case columns(left: CGFloat, gutter: CGFloat, right: CGFloat)
}

/// One verse in reading order: its Mikra and Targum lines (each with a marker in the
/// margin), and, where this occurrence carries them, its English and Rashi.
struct ChumashVerseView: View {
    let ref: VerseRef
    let verse: ChumashVerse?
    let texts: [VerseText]
    let companions: Bool
    let columns: VerseColumns
    let isStudy: Bool
    @Binding var selection: String?
    @Binding var expandedRashi: Set<String>

    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(DeviceContext.self) private var device

    private var mode: LanguageMode { settings.languageMode(open: device.isOpen) }
    private var rowID: String { ref.key + texts.map(Self.tag).joined() }
    private var isSelected: Bool { selection == rowID }

    private var showsHebrew: Bool { !(mode == .english && isStudy) }
    private var showsEnglish: Bool { companions && mode != .hebrew }
    private var rashiOpen: Bool {
        chumash.rashi == .inline || (chumash.rashi == .collapsed && expandedRashi.contains(ref.key))
    }
    private var showsRashiChip: Bool { companions && chumash.rashi == .collapsed && (verse?.hasRashi ?? false) }
    private var hebrewRashi: [String] {
        companions && rashiOpen && mode != .english ? verse?.rashiHebrew ?? [] : []
    }
    private var englishRashi: [String] {
        companions && rashiOpen && mode != .hebrew ? verse?.rashiEnglish ?? [] : []
    }

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background { if isSelected { highlight } }
            .padding(.horizontal, -10)
            .contentShape(.rect)
            .onTapGesture {
                withAnimation(.snappy(duration: 0.25)) { selection = isSelected ? nil : rowID }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var content: some View {
        switch columns {
        case .stacked:
            VStack(alignment: .leading, spacing: 8) {
                if showsHebrew { hebrewLines }
                if showsEnglish { english }
                if isSelected && companions && !showsEnglish { revealed { english } }
                if isSelected && !showsHebrew { revealed { hebrewLines } }
                rashiChip
                rashi(hebrewRashi, hebrew: true)
                rashi(englishRashi, hebrew: false)
            }
        case .columns(let left, let gutter, let right):
            HStack(alignment: .top, spacing: gutter) {
                VStack(alignment: .leading, spacing: 8) {
                    if showsEnglish {
                        english
                    } else if isSelected && companions {
                        english.foregroundStyle(.secondary)
                    }
                    if mode == .hebrew { rashi(hebrewRashi, hebrew: true) }
                    rashi(englishRashi, hebrew: false)
                }
                .frame(width: left, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 8) {
                    if showsHebrew { hebrewLines } else if isSelected { hebrewLines.opacity(0.7) }
                    rashiChip
                    if mode != .hebrew { rashi(hebrewRashi, hebrew: true) }
                }
                .frame(width: right, alignment: .topTrailing)
                .environment(\.layoutDirection, .rightToLeft)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    // MARK: - Hebrew

    private var hebrewLines: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                if let html = html(for: text), !html.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        marker(for: text, at: index)
                            .frame(width: settings.hebrewPointSize * 1.5, alignment: .center)
                        StyledText.hebrew(html, settings: settings, scale: text == .onkelos ? 0.88 : 1)
                            .lineSpacing(settings.hebrewLineSpacing)
                            .foregroundStyle(text == .onkelos ? Color.primary.opacity(0.78) : Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(accessibilityLabel(for: text))
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func html(for text: VerseText) -> String? {
        switch text {
        case .mikra: verse?.mikra
        case .onkelos: verse?.onkelos
        }
    }

    /// The verse number on its first line; ב׳ marks the second reading and ת׳ the Targum
    /// where they follow in the same unit.
    @ViewBuilder private func marker(for text: VerseText, at index: Int) -> some View {
        let number = HebrewNumeral.string(ref.verse)
        let size = settings.hebrewPointSize * 0.68
        if index == 0 {
            Text(number)
                .font(settings.hebrewFont.boldFont(size: size) ?? settings.hebrewFont.font(size: size).bold())
                .foregroundStyle(Color.brand)
        } else {
            Text(text == .onkelos ? "ת׳" : "ב׳")
                .font(settings.hebrewFont.font(size: size))
                .foregroundStyle(.tertiary)
        }
    }

    private func accessibilityLabel(for text: VerseText) -> String {
        switch text {
        case .mikra(let reading): reading == 1 ? "Verse \(ref.verse)" : "Verse \(ref.verse), second reading"
        case .onkelos: "Verse \(ref.verse), Targum Onkelos"
        }
    }

    // MARK: - Companions

    private var english: some View {
        StyledText.english(verse?.english ?? "", settings: settings)
            .lineSpacing(settings.englishLineSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.layoutDirection, .leftToRight)
            .overlay(alignment: .topLeading) {
                if case .columns = columns {
                    Text("\(ref.verse)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.brand.opacity(0.8))
                        .offset(x: -18, y: 3)
                        .accessibilityHidden(true)
                }
            }
    }

    @ViewBuilder private var rashiChip: some View {
        if showsRashiChip {
            let open = expandedRashi.contains(ref.key)
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    if open { expandedRashi.remove(ref.key) } else { expandedRashi.insert(ref.key) }
                }
            } label: {
                HStack(spacing: 6) {
                    // System Hebrew, whose gershayim are clean in every typeface setting.
                    Text("רש״י").font(.system(size: 14, weight: .semibold))
                    Text(open ? "Hide" : "\(max(verse?.rashiHebrew.count ?? 0, verse?.rashiEnglish.count ?? 0))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2.weight(.bold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(Color.brand)
                .background(Color.brand.opacity(open ? 0.16 : 0.08), in: .capsule)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(open ? "Hide Rashi" : "Show Rashi")
        }
    }

    @ViewBuilder private func rashi(_ comments: [String], hebrew: Bool) -> some View {
        if !comments.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(comments.enumerated()), id: \.offset) { _, comment in
                    Group {
                        if hebrew {
                            StyledText.hebrew(comment, settings: settings, scale: 0.8, face: chumash.rashiScript ? FontCatalog.rashiScript : nil)
                                .lineSpacing(settings.hebrewLineSpacing * 0.8)
                        } else {
                            StyledText.english(comment, settings: settings, scale: 0.86)
                                .lineSpacing(settings.englishLineSpacing * 0.8)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 12)
            .overlay(alignment: .leading) {
                Capsule().fill(Color.brand.opacity(0.4)).frame(width: 2)
            }
            .environment(\.layoutDirection, hebrew ? .rightToLeft : .leftToRight)
            .transition(.opacity.combined(with: .move(edge: .top)))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(hebrew ? "Rashi" : "Rashi, in English")
        }
    }

    private func revealed<V: View>(@ViewBuilder _ column: () -> V) -> some View {
        column()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.thinMaterial, in: .rect(cornerRadius: 12, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var highlight: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.brand.opacity(0.1))
            .overlay(alignment: .trailing) {
                Capsule().fill(Color.brand).frame(width: 3).padding(.vertical, 6)
            }
    }

    private static func tag(_ text: VerseText) -> String {
        switch text {
        case .mikra(let reading): "m\(reading)"
        case .onkelos: "t"
        }
    }
}

/// A heading that sits in both columns when the reader has two: Hebrew over the Hebrew,
/// English over the English. Centered when there's one column.
struct ColumnHeading<Hebrew: View, English: View>: View {
    let columns: VerseColumns
    @ViewBuilder var hebrew: Hebrew
    @ViewBuilder var english: English

    var body: some View {
        switch columns {
        case .stacked:
            VStack(spacing: 4) {
                hebrew.environment(\.layoutDirection, .rightToLeft)
                english
            }
            .frame(maxWidth: .infinity)
        case .columns(let left, let gutter, let right):
            HStack(alignment: .lastTextBaseline, spacing: gutter) {
                english.frame(width: left)
                hebrew.frame(width: right).environment(\.layoutDirection, .rightToLeft)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

extension View {
    /// Centers a row over the Hebrew column when the reader has two, so nothing straddles the
    /// gutter (on an open Duo, the crease); across the page otherwise.
    func inHebrewColumn(_ columns: VerseColumns) -> some View {
        modifier(HebrewColumnPlacement(columns: columns))
    }
}

private struct HebrewColumnPlacement: ViewModifier {
    let columns: VerseColumns
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        switch columns {
        case .stacked:
            content.frame(maxWidth: .infinity)
        case .columns(let left, let gutter, let right):
            content
                .frame(width: right)
                .environment(\.layoutDirection, direction)
                .padding(.leading, left + gutter)
                .environment(\.layoutDirection, .leftToRight)
        }
    }
}

/// "שני · Second aliyah" between hairlines; quieter when an aliyah is announced again in a later pass.
struct AliyahHeadingView: View {
    let segment: ReadingSegment
    let primary: Bool
    let columns: VerseColumns
    /// Name the parsha too, when reading by perek across a parsha boundary.
    var showsParsha = false
    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(ShnayimMikraProgress.self) private var progress
    let cycle: Int

    var body: some View {
        let done = progress.isComplete(parsha: segment.parsha, aliyah: segment.aliyah, cycle: cycle)
        let parsha = ChumashLibrary.parsha(segment.parsha)
        let size = settings.hebrewPointSize * (primary ? 0.95 : 0.8)
        ColumnHeading(columns: columns) {
            HStack(spacing: 10) {
                Rule()
                HStack(spacing: 6) {
                    Text(Aliyah.hebrewName(segment.aliyah) + (showsParsha ? " · \(parsha?.heTitle ?? "")" : ""))
                        .font(settings.hebrewFont.boldFont(size: size) ?? settings.hebrewFont.font(size: size).bold())
                    if done {
                        Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Color.brand)
                    }
                }
                .fixedSize()
                Rule()
            }
        } english: {
            Text("\(Aliyah.englishName(segment.aliyah)) aliyah\(showsParsha && chumash.englishNames ? " · \(parsha?.title ?? "")" : "") · \(segment.range.description)".uppercased())
                .font(.system(size: max(10, settings.englishPointSize * 0.62), weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .opacity(primary ? 1 : 0.75)
        .padding(.top, primary ? 18 : 8)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "פרק מה" over the first verse of a chapter.
struct ChapterHeadingView: View {
    let book: Int
    let chapter: Int
    let columns: VerseColumns
    @Environment(ReadingSettings.self) private var settings

    var body: some View {
        ColumnHeading(columns: columns) {
            Text("פרק \(HebrewNumeral.string(chapter))")
                .font(settings.hebrewFont.font(size: settings.hebrewPointSize * 0.78))
                .foregroundStyle(.secondary)
        } english: {
            Text("Chapter \(chapter)")
                .font(.system(size: max(10, settings.englishPointSize * 0.7), weight: .medium, design: .serif))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Announces a pass through the text: first reading, second reading, Targum.
struct PassBanner: View {
    let pass: ReadingPass
    @Environment(ReadingSettings.self) private var settings

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(Color.brand)
            Text(pass.heTitle)
                .font(settings.hebrewFont.font(size: 18).weight(.semibold))
            Text(pass.title.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.thinMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(Color.brand.opacity(0.25), lineWidth: 0.7) }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var symbol: String {
        switch pass {
        case .mikra(1): "1.circle"
        case .mikra: "2.circle"
        case .onkelos: "character.book.closed"
        }
    }
}
