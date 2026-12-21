import SwiftUI

/// Renders `StyledRun`s as one concatenated `Text` so a paragraph wraps as a unit
/// while opening words stay bold and instructions stay small and gray —
/// the conventions of a traditional printed siddur.
@MainActor
enum StyledText {
    /// `scale` sets secondary texts (Targum, commentary) smaller than the body, as a printed Chumash does;
    /// `face` overrides the chosen Hebrew font, e.g. Rashi script for Rashi.
    static func hebrew(_ html: String, settings: ReadingSettings, scale: CGFloat = 1, face: FontChoice? = nil) -> Text {
        let runs = HTMLText.runs(from: html).map { run -> StyledRun in
            var r = run
            r.text = HebrewText.strip(run.text, vowels: !settings.showVowels, cantillation: !settings.showCantillation)
            return r
        }
        let size = settings.hebrewPointSize * scale
        let face = face ?? settings.hebrewFont
        // A commentary in Rashi script sets its opening words in bold square letters, as printed.
        let square = settings.hebrewFont
        let boldInSquare = face.id == FontCatalog.rashiScript.id
        return build(runs,
                     body: face.font(size: size),
                     small: face.font(size: size * 0.78),
                     bold: boldInSquare ? square.boldFont(size: size) ?? square.font(size: size).bold() : face.boldFont(size: size),
                     boldSmall: boldInSquare ? square.boldFont(size: size * 0.78) ?? square.font(size: size * 0.78).bold() : face.boldFont(size: size * 0.78))
    }

    static func english(_ html: String, settings: ReadingSettings, scale: CGFloat = 1) -> Text {
        let size = settings.englishPointSize * scale
        return build(HTMLText.runs(from: html),
                     body: settings.englishFont.font(size: size),
                     small: settings.englishFont.font(size: size * 0.8),
                     bold: settings.englishFont.boldFont(size: size),
                     boldSmall: settings.englishFont.boldFont(size: size * 0.8))
    }

    /// True when a paragraph is entirely an instruction (all runs small) —
    /// rendered as a rubric rather than prayer text.
    static func isInstruction(_ html: String) -> Bool {
        let runs = HTMLText.runs(from: html)
        return !runs.isEmpty && runs.allSatisfy { $0.small || $0.text.allSatisfy(\.isWhitespace) }
    }

    private static func build(_ runs: [StyledRun], body: Font, small: Font, bold: Font?, boldSmall: Font?) -> Text {
        runs.reduce(Text(verbatim: "")) { acc, run in
            var t = Text(verbatim: run.text)
            if run.bold, let face = run.small ? boldSmall : bold {
                t = t.font(face)
            } else {
                t = t.font(run.small || run.superscript ? small : body)
                if run.bold { t = t.bold() }
            }
            if run.italic { t = t.italic() }
            if run.small { t = t.foregroundStyle(.secondary) }
            if run.superscript { t = t.baselineOffset(6) }
            return Text("\(acc)\(t)")
        }
    }
}
