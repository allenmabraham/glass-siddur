import SwiftUI

/// One paragraph laid out per the current language mode: Hebrew on the right,
/// English on the left, aligned at the top so the two columns track each other.
///
/// Sync: every paragraph is one row, so its translation always sits beside it.
/// Tapping a paragraph highlights the pair; in a single-language mode a tap
/// reveals the other language beneath it for just that paragraph.
struct ParagraphRow: View {
    let paragraph: PrayerParagraph
    let nusach: Nusach
    var rowID: String = ""
    @Binding var selection: String?
    let startsHebrewOnlyPassage: Bool
    @Environment(ReadingSettings.self) private var settings
    @Environment(DeviceContext.self) private var device
    @Environment(\.readerWidth) private var availableWidth
    @Environment(\.readerSpread) private var spread

    init(paragraph: PrayerParagraph, nusach: Nusach, rowID: String = "",
         selection: Binding<String?> = .constant(nil), startsHebrewOnlyPassage: Bool = false) {
        self.paragraph = paragraph
        self.nusach = nusach
        self.rowID = rowID
        self._selection = selection
        self.startsHebrewOnlyPassage = startsHebrewOnlyPassage
    }

    private var mode: LanguageMode {
        // A nusach without an English version always reads as Hebrew.
        nusach.hasEnglish ? settings.languageMode(open: device.isOpen) : .hebrew
    }

    private var isSelected: Bool { !rowID.isEmpty && selection == rowID }
    private var canReveal: Bool { paragraph.hasHebrew && paragraph.hasEnglish && nusach.hasEnglish }

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    if let spread {
                        HStack(spacing: spread.gutter - 20) {
                            highlight(edge: .leading).frame(width: spread.left + 20)
                            highlight(edge: .trailing).frame(width: spread.right + 20)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    } else {
                        highlight(edge: .leading)
                    }
                }
            }
            .padding(.horizontal, -10)
            .contentShape(.rect)
            .onTapGesture {
                guard !rowID.isEmpty else { return }
                withAnimation(.snappy(duration: 0.25)) {
                    selection = isSelected ? nil : rowID
                }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func highlight(edge: Alignment) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.brand.opacity(0.12))
            .overlay(alignment: edge) {
                Capsule().fill(Color.brand).frame(width: 3).padding(.vertical, 6)
            }
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case .hebrew:
            VStack(alignment: .trailing, spacing: 10) {
                hebrewColumn.frame(maxWidth: .infinity, alignment: .trailing)
                if isSelected && canReveal {
                    revealed(englishColumn())
                }
            }
        case .english:
            VStack(alignment: .leading, spacing: 10) {
                if paragraph.hasEnglish {
                    englishColumn().frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    hebrewColumn.frame(maxWidth: .infinity, alignment: .trailing)
                }
                if isSelected && canReveal {
                    revealed(hebrewColumn)
                }
            }
        case .bilingual:
            if let spread {
                // An open Duo: English on the left page, Hebrew on the right, the crease between.
                HStack(alignment: .top, spacing: spread.gutter) {
                    englishColumn(notesGap: true).padding(.trailing, 8).frame(width: spread.left, alignment: .topLeading)
                    hebrewColumn.padding(.leading, 8).frame(width: spread.right, alignment: .topTrailing)
                }
                .environment(\.layoutDirection, .leftToRight)
            } else {
                bilingualColumns
            }
        }
    }

    @ViewBuilder private var bilingualColumns: some View {
        switch settings.resolvedLayout(forWidth: availableWidth) {
        case .sideBySide, .automatic:
            HStack(alignment: .top, spacing: 18) {
                englishColumn(notesGap: true).frame(maxWidth: .infinity, alignment: .topLeading)
                hebrewColumn.frame(maxWidth: .infinity, alignment: .topTrailing)
            }
            .environment(\.layoutDirection, .leftToRight)
        case .stacked:
            VStack(alignment: .trailing, spacing: 8) {
                hebrewColumn.frame(maxWidth: .infinity, alignment: .trailing)
                englishColumn().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The other language, shown inline under a tapped paragraph.
    private func revealed<V: View>(_ column: V) -> some View {
        column
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.thinMaterial, in: .rect(cornerRadius: 12, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var isInstruction: Bool {
        StyledText.isInstruction(paragraph.hasHebrew ? paragraph.hebrewHTML : paragraph.englishHTML)
    }

    @ViewBuilder private var hebrewColumn: some View {
        if paragraph.hasHebrew {
            StyledText.hebrew(paragraph.hebrewHTML, settings: settings)
                .lineSpacing(settings.hebrewLineSpacing)
                .multilineTextAlignment(isInstruction ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: isInstruction ? .center : .leading)
                .environment(\.layoutDirection, .rightToLeft)
        } else {
            Color.clear.frame(height: 1)
        }
    }

    /// `notesGap`: the English sits in a column of its own, which would otherwise stand
    /// empty beside a Hebrew-only passage.
    @ViewBuilder private func englishColumn(notesGap: Bool = false) -> some View {
        if paragraph.hasEnglish {
            StyledText.english(paragraph.englishHTML, settings: settings)
                .lineSpacing(settings.englishLineSpacing)
                .multilineTextAlignment(isInstruction ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: isInstruction ? .center : .leading)
                .environment(\.layoutDirection, .leftToRight)
        } else if notesGap && startsHebrewOnlyPassage {
            Label("No English translation for this passage.", systemImage: "info.circle")
                .font(.body)
                .foregroundStyle(.primary)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.thinMaterial, in: .rect(cornerRadius: 16))
        } else {
            Color.clear.frame(height: 1)
        }
    }
}

/// Width of the reading column, set by `ReaderView`, used to decide side-by-side vs stacked.
private struct ReaderWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 400 }
extension EnvironmentValues {
    var readerWidth: CGFloat {
        get { self[ReaderWidthKey.self] }
        set { self[ReaderWidthKey.self] = newValue }
    }
}
