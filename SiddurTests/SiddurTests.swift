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
        let flat = ReadingArrangement.resolve(size: CGSize(width: 402, height: 874), folds: [], hinge: nil, inset: inset)
        #expect(flat == .page)

        let openSize = CGSize(width: 669, height: 951)
        let verticalFold = FoldRegion(axis: .vertical, frame: CGRect(x: 326, y: 0, width: 17, height: 951))
        let spread = ReadingArrangement.resolve(
            size: openSize,
            folds: [verticalFold],
            hinge: HingeState(status: .fullyOpen, angleDegrees: 180),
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
            hinge: HingeState(status: .partiallyOpen, angleDegrees: 110),
            inset: inset
        )
        #expect(tabletop == .tabletop(top: 320, gap: 17))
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

        settings.separateOpenLanguage = false
        #expect(settings.languageMode(open: true) == .hebrew)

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
