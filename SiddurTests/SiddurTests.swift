import CoreLocation
import Foundation
import Testing
import UIKit
@testable import Siddur

@Suite("Siddur core and iOS runtime checks")
struct SiddurTests {

    @Test("Every SF Symbol referenced by models exists on this iOS runtime")
    func allModelSymbolsExist() {
        for slot in ServiceSlot.allCases {
            #expect(UIImage(systemName: slot.symbol) != nil, "Missing SF Symbol '\(slot.symbol)' for ServiceSlot.\(slot)")
        }
        for nusach in Nusach.allCases {
            #expect(UIImage(systemName: nusach.symbol) != nil, "Missing SF Symbol '\(nusach.symbol)' for Nusach.\(nusach)")
        }
        for mode in LanguageMode.allCases {
            #expect(UIImage(systemName: mode.symbol) != nil, "Missing SF Symbol '\(mode.symbol)' for LanguageMode.\(mode)")
        }
    }

    @Test("All bundled tables of contents, service slots, and offline prayer texts load")
    func bundledContentLoads() {
        var totalTexts = 0
        for nusach in Nusach.allCases {
            let root = SiddurLibrary.root(for: nusach)
            #expect(!root.leaves.isEmpty, "Empty TOC for \(nusach)")
            let count = BundledTexts.count(for: nusach)
            #expect(count > 0, "No bundled texts for \(nusach)")
            totalTexts += count

            for slot in ServiceSlot.allCases {
                let node = SiddurLibrary.node(for: slot, in: nusach)
                #expect(node != nil, "Missing node for \(slot) in \(nusach)")
            }
        }
        #expect(totalTexts >= 800)
    }

    @Test("The reader marks the start of a gap without hiding subsequent translations")
    func translationGaps() throws {
        let prefix = "Siddur Ashkenaz, Weekday, Shacharit, Preparatory Prayers"
        let tefillin = try #require(BundledTexts.leaf(for: "\(prefix), Tefillin"))
        #expect(tefillin.paragraphs.indices.filter { tefillin.startsHebrewOnlyPassage(at: $0) } == [0])
        #expect(tefillin.paragraphs.dropFirst().allSatisfy { $0.hasEnglish })

        let tallit = try #require(BundledTexts.leaf(for: "Siddur Ashkenaz, Shabbat, Shacharit, Preparatory Prayers, Tallit"))
        #expect(tallit.paragraphs.indices.filter { tallit.startsHebrewOnlyPassage(at: $0) } == [0])
    }

    @Test("HTMLText parses formatting, entities, line breaks, and drops footnotes")
    func htmlParsing() {
        let html = "<b>מוֹדֶה אֲנִי</b><br><i>italic</i> &mdash; <small>rubric</small><sup class=\"footnote-marker\">1</sup><i class=\"footnote\">hidden note</i>"
        let runs = HTMLText.runs(from: html)
        let plain = HTMLText.plainText(from: html)

        #expect(runs.contains(where: { $0.bold && $0.text == "מוֹדֶה אֲנִי" }))
        #expect(runs.contains(where: { $0.italic && $0.text == "italic" }))
        #expect(runs.contains(where: { $0.small && $0.text == "rubric" }))
        #expect(plain.contains("—"))
        #expect(!plain.contains("hidden note"))
        #expect(!plain.contains("1"))
    }

    @Test("HebrewText strips nikud and cantillation marks")
    func hebrewStripping() {
        let sample = "בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים"
        #expect(HebrewText.containsHebrew(sample))
        let noVowels = HebrewText.strip(sample, vowels: true, cantillation: false)
        let bare = HebrewText.strip(sample, vowels: true, cantillation: true)
        #expect(noVowels.unicodeScalars.count < sample.unicodeScalars.count)
        #expect(noVowels != sample)
        #expect(noVowels != bare)
        #expect(bare == "בראשית ברא אלהים")
    }

    @Test("ReadingArrangement resolves page, two-page spread, and tabletop layouts")
    func foldArrangements() {
        let inset: CGFloat = 20
        let flat = ReadingArrangement.resolve(size: CGSize(width: 402, height: 874), folds: [], inset: inset)
        #expect(flat == .page)

        let openSize = CGSize(width: 669, height: 951)
        let verticalFold = FoldRegion(axis: .vertical, frame: CGRect(x: 326, y: 0, width: 17, height: 951))
        let spread = ReadingArrangement.resolve(
            size: openSize,
            folds: [verticalFold],
            inset: inset
        )
        if case .spread(let pages) = spread {
            #expect(pages.left == 326 - 2 * inset)
            #expect(pages.gutter == 17 + 2 * inset)
            #expect(pages.right == (669 - 343) - 2 * inset)
            #expect(inset + pages.left + pages.gutter + pages.right + inset == openSize.width)
        } else {
            Issue.record("Expected .spread arrangement, got \(spread)")
        }

        let horizontalFold = FoldRegion(axis: .horizontal, frame: CGRect(x: 0, y: 320, width: 951, height: 17))
        let tabletop = ReadingArrangement.resolve(
            size: CGSize(width: 951, height: 669),
            folds: [horizontalFold],
            inset: inset
        )
        #expect(tabletop == .tabletop(top: 320, gap: 17))
    }

    @Test("Duo stays a book at 180 degrees and collapses on the cover or in a narrow window")
    func duoSurfaces() {
        let spine = FoldRegion(axis: .vertical, frame: CGRect(x: 475.5, y: 0, width: 0, height: 669), isActive: false)
        let flat = FoldRegion(axis: .horizontal, frame: CGRect(x: 0, y: 475.5, width: 669, height: 0), isActive: false)
        let inner = CGSize(width: 951, height: 669)
        let cover = CGSize(width: 466, height: 678)
        let book = ReadingArrangement.spread(SpreadPages(left: 435.5, gutter: 40, right: 435.5))
        #expect(ReadingArrangement.resolve(size: inner, folds: [spine], inset: 20) == book)
        // Measured on Duo 24B91016s with the trailing system bar.
        let safeArea = CGSize(width: 867, height: 635)
        let inactive = FoldRegion(axis: .vertical, frame: CGRect(x: 455.5, y: 0, width: 40, height: 669), isActive: false)
        #expect(ReadingArrangement.resolve(size: safeArea, folds: [inactive], inset: 20)
                == .spread(SpreadPages(left: 415.5, gutter: 80, right: 331.5)))
        #expect(ReadingArrangement.resolve(size: inner, folds: [], inset: 20) == .page)
        #expect(ReadingArrangement.resolve(size: cover, folds: [], inset: 20) == .page)
        #expect(ReadingArrangement.resolve(size: cover, folds: [flat], inset: 20) == .page)
        let portrait = CGSize(width: 669, height: 951)
        #expect(ReadingArrangement.resolve(size: portrait, folds: [flat], inset: 20)
                == .spread(SpreadPages(left: 294.5, gutter: 40, right: 294.5)))
    }

    @Test("Duo text and controls clear an off-center hinge in either language")
    func duoPanes() {
        let size = CGSize(width: 868, height: 570)
        let spine = FoldRegion(axis: .vertical, frame: CGRect(x: 391, y: 0, width: 18, height: 570))
        let arrangement = ReadingArrangement.resolve(size: size, folds: [spine], inset: 20)
        let hebrew = arrangement.panes(in: size, mode: .hebrew, inset: 20)
        let english = arrangement.panes(in: size, mode: .english, inset: 20)
        let paired = arrangement.panes(in: size, mode: .bilingual, inset: 20)
        #expect(english.text.maxX == spine.frame.minX)
        #expect(hebrew.text.minX == spine.frame.maxX)
        #expect(hebrew.controls == english.text)
        #expect(english.controls == hebrew.text)
        #expect(paired.controls == nil)
        #expect(paired.spread == SpreadPages(left: 351, gutter: 58, right: 419))

        let crease = FoldRegion(axis: .horizontal, frame: CGRect(x: 0, y: 252, width: 868, height: 22))
        let table = ReadingArrangement.resolve(size: size, folds: [crease], inset: 20)
        let panes = table.panes(in: size, mode: .bilingual, inset: 20)
        #expect(panes.text.maxY == crease.frame.minY)
        #expect(panes.controls?.minY == crease.frame.maxY)
        #expect(panes.controls?.maxY == size.height)
    }

    @Test("ReadingSettings respects per-surface language choices and layout thresholds")
    @MainActor
    func readingSettingsBehavior() {
        let suiteName = "com.rowshr.siddur.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = ReadingSettings(defaults: defaults)
        #expect(settings.languageMode(open: false) == .hebrew)
        #expect(settings.languageMode(open: true) == .bilingual)

        settings.setLanguageMode(.english, open: true)
        #expect(settings.languageMode(open: false) == .hebrew)
        #expect(ReadingSettings(defaults: defaults).languageMode(open: true) == .english)
        settings.separateOpenLanguage = false
        #expect(settings.languageMode(open: true) == .hebrew)
        settings.setLanguageMode(.bilingual, open: true)
        #expect(settings.languageMode(open: false) == .bilingual)
        settings.separateOpenLanguage = true
        #expect(settings.languageMode(open: true) == .english)

        settings.setFontScale(10.0)
        #expect(settings.fontScale == ReadingSettings.fontScaleRange.upperBound)
        #expect(settings.resolvedLayout(forWidth: 360) == .stacked)

        settings.resetTypography()
        #expect(settings.fontScale == 1.0)
        #expect(settings.resolvedLayout(forWidth: 380) == .sideBySide)
    }

    @Test("JewishClock computes Hebrew date rollover at sunset and solar times")
    func jewishClockAndSolar() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        let jerusalem = CLLocationCoordinate2D(latitude: 31.7767, longitude: 35.2345)

        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 12, minute: 0))!
        let shabbatMoment = JewishClock(now: noon, location: jerusalem, calendar: cal).moment()
        #expect(shabbatMoment.dayType == .shabbat)
        #expect(shabbatMoment.sunrise != nil)
        #expect(shabbatMoment.sunset != nil)

        let evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 19, minute: 0))!
        let motzaeiMoment = JewishClock(now: evening, location: jerusalem, calendar: cal).moment()
        #expect(motzaeiMoment.dayType == .motzaeiShabbat)
        #expect(motzaeiMoment.hebrewDateEnglish != shabbatMoment.hebrewDateEnglish)
    }
}
