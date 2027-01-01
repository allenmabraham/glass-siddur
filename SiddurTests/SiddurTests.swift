import CoreLocation
import Foundation
import SwiftUI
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

    @Test("Reader serves the bundle and reports missing text without a remote fallback")
    func offlineTextLookup() async throws {
        let ref = "Siddur Ashkenaz, Weekday, Shacharit, Preparatory Prayers, Tefillin"
        let prayer = try await TextRepository.shared.text(for: ref)
        #expect(!prayer.paragraphs.isEmpty)
        await #expect(throws: TextRepository.MissingText.self) {
            _ = try await TextRepository.shared.text(for: "Siddur Ashkenaz, Missing fixture")
        }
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

@Suite("Baseline QA regressions")
struct QARegressionTests {

    @Test("Titles spell Mincha one way and drop editorial (**) marks")
    func displayTitles() {
        #expect(DisplayTitle.english("Minchah") == "Mincha")
        #expect(DisplayTitle.english("Shabbat Minchah") == "Shabbat Mincha")
        #expect(DisplayTitle.english("Mincha") == "Mincha")
        #expect(DisplayTitle.english("Minchahs") == "Minchahs")
        #expect(DisplayTitle.hebrew("קדיש יתום (**)") == "קדיש יתום")
        #expect(DisplayTitle.hebrew("קדיש יתום ( * )") == "קדיש יתום")
        #expect(DisplayTitle.hebrew("קדיש יתום*") == "קדיש יתום")
        #expect(DisplayTitle.hebrew("מנחה") == "מנחה")
    }

    @Test("No bundled title shows Minchah or an asterisk, and refs keep Sefaria's spelling")
    func bundledTitlesAreClean() throws {
        var mournersKaddish: [String] = []
        var refsWithMinchah = 0
        func walk(_ node: SiddurNode) {
            #expect(!node.title.contains("Minchah"), "\(node.id): \(node.title)")
            #expect(!node.heTitle.contains("*"), "\(node.id): \(node.heTitle)")
            if node.title == "Mourner's Kaddish" { mournersKaddish.append(node.heTitle) }
            if node.ref.contains("Minchah") { refsWithMinchah += 1 }
            node.children?.forEach(walk)
        }
        Nusach.allCases.forEach { walk(SiddurLibrary.root(for: $0)) }
        #expect(!mournersKaddish.isEmpty)
        #expect(mournersKaddish.allSatisfy { $0 == "קדיש יתום" })
        #expect(refsWithMinchah > 0, "Refs are lookup keys and must keep Sefaria's spelling")

        for slot in [ServiceSlot.mincha, .shabbatMincha] {
            let node = try #require(SiddurLibrary.node(for: slot, in: .ashkenaz))
            #expect(node.title.hasSuffix("Mincha"))
            #expect(BundledTexts.leaf(for: node.leaves[0].ref) != nil)
        }
    }

    @Test("Bookmarks saved with old titles decode with clean ones")
    func bookmarkDecoding() throws {
        let json = #"[{"nusach":"ashkenaz","nodeID":"1.2","title":"Minchah","heTitle":"קדיש יתום (**)","created":0}]"#
        let bookmarks = try JSONDecoder().decode([Bookmark].self, from: Data(json.utf8))
        #expect(bookmarks.first?.title == "Mincha")
        #expect(bookmarks.first?.heTitle == "קדיש יתום")
    }

    @Test("A reading anchor is a prayer and a fraction that survives reflow")
    func readingAnchor() throws {
        let order = ["a", "b", "c"]
        let frames: [String: CGRect] = [
            "a": CGRect(x: 0, y: 0, width: 300, height: 400),
            "b": CGRect(x: 0, y: 428, width: 300, height: 1000),
            "c": CGRect(x: 0, y: 1456, width: 300, height: 200),
        ]
        let inB = try #require(ReadingAnchor.locate(frames: frames, order: order, top: 678))
        #expect(inB == ReadingAnchor(id: "b", fraction: 0.25))
        // In the spacing between two prayers: the next one, from its heading.
        #expect(ReadingAnchor.locate(frames: frames, order: order, top: 410) == ReadingAnchor(id: "b", fraction: 0))
        #expect(ReadingAnchor.locate(frames: frames, order: order, top: 5000) == ReadingAnchor(id: "c", fraction: 1))
        #expect(ReadingAnchor.locate(frames: [:], order: order, top: 0) == nil)

        // Zoomed out: "b" moves up and shrinks; the same lines stay at the top.
        let zoomed = CGRect(x: 0, y: 230, width: 300, height: 540)
        #expect(inB.contentY(in: zoomed) == 230 + 0.25 * 540)
    }

    @Test("Jumps step toward a prayer using measured frames only")
    @MainActor
    func jumpSteps() {
        let layout = ReaderLayout()
        layout.order = ["a", "b", "c", "d", "e"]
        layout.viewportHeight = 600
        for (id, y) in [("b", 1000.0), ("c", 1800.0)] {
            layout.record(id, frame: CGRect(x: 0, y: y, width: 300, height: 800))
            layout.appeared(id)
        }
        layout.scrolled(readableTop: 1200)
        #expect(layout.nextStop(toward: "c") == 1800)
        #expect(layout.nextStop(toward: "e") == 2600)
        #expect(layout.nextStop(toward: "a") == 400)
        layout.scrolled(readableTop: 1800)
        #expect(layout.nextStop(toward: "c") == nil)
        #expect(layout.offset(of: "c") == 0)
        layout.disappeared("c")
        #expect(layout.offset(of: "c") == nil)
    }

    @Test("Relayout puts the reading position back, except at the very start")
    @MainActor
    func relayoutHold() {
        let layout = ReaderLayout()
        var scrolledTo: [CGFloat] = []
        layout.scrollToContentY = { scrolledTo.append($0) }
        layout.order = ["a", "b"]
        layout.record("a", frame: CGRect(x: 0, y: 8, width: 300, height: 1000))
        layout.record("b", frame: CGRect(x: 0, y: 1036, width: 300, height: 1000))
        layout.appeared("a"); layout.appeared("b")

        // Nothing scrolled past yet: the top of the page stays the top.
        layout.pin()
        layout.record("a", frame: CGRect(x: 0, y: 8, width: 300, height: 600))
        #expect(scrolledTo.isEmpty)
        layout.unpin()

        layout.isScrolling = true
        layout.scrolled(readableTop: 1536)
        layout.scrollingEnded()
        #expect(layout.anchor == ReadingAnchor(id: "b", fraction: 0.5))
        layout.pin()
        layout.record("b", frame: CGRect(x: 0, y: 636, width: 300, height: 600))
        #expect(scrolledTo == [936])
    }

    @Test("A language change laid out before the pin still keeps the prayer at the top")
    @MainActor
    func relayoutBeforePin() {
        let layout = ReaderLayout()
        var scrolledTo: [CGFloat] = []
        layout.scrollToContentY = { scrolledTo.append($0) }
        layout.order = ["a", "b"]
        layout.record("a", frame: CGRect(x: 0, y: 8, width: 300, height: 4000))
        layout.record("b", frame: CGRect(x: 0, y: 4036, width: 300, height: 800))
        layout.appeared("a"); layout.appeared("b")
        layout.scrolled(readableTop: 4036)
        layout.landed(on: "b")

        // The new layout reports first, then the change pins.
        layout.record("b", frame: CGRect(x: 0, y: 3500, width: 300, height: 1600))
        layout.pin()
        #expect(scrolledTo == [3500])
        layout.scrolled(readableTop: 3500)

        // The scroll view moves the page underneath without the prayer moving.
        layout.scrolled(readableTop: 3000)
        #expect(scrolledTo == [3500, 3500])
        layout.scrolled(readableTop: 3500)
        #expect(scrolledTo == [3500, 3500])
        layout.unpin()
    }

    @Test("A restore the scroll view can't reach is asked for once, and restores stop at the budget")
    @MainActor
    func restoreLoopGuard() {
        let layout = ReaderLayout()
        var scrolledTo: [CGFloat] = []
        layout.scrollToContentY = { scrolledTo.append($0) }
        layout.order = ["a", "b"]
        layout.maxReadableTop = 43801
        layout.record("a", frame: CGRect(x: 0, y: 8, width: 300, height: 48000))
        layout.record("b", frame: CGRect(x: 0, y: 48375, width: 300, height: 400))
        layout.appeared("a"); layout.appeared("b")
        layout.scrolled(readableTop: 40000)
        layout.landed(on: "b")

        // The prayer starts past the end of the scrollable range: scroll to the end, once.
        layout.pin()
        #expect(scrolledTo == [43801])
        layout.scrolled(readableTop: 43801)
        for _ in 0..<50 { layout.record("b", frame: CGRect(x: 0, y: 48375, width: 300, height: 400)) }
        #expect(scrolledTo == [43801])

        // The scroll view keeps settling short: the same request from the same place isn't repeated.
        layout.scrolled(readableTop: 43700)
        layout.scrolled(readableTop: 43700)
        layout.record("b", frame: CGRect(x: 0, y: 48375, width: 300, height: 400))
        #expect(scrolledTo == [43801, 43801])

        // Frames that never settle run out of restores instead of scrolling forever.
        for step in 0..<200 { layout.scrolled(readableTop: 43000 + CGFloat(step)) }
        #expect(scrolledTo.count == ReaderLayout.restoreBudget)
        #expect(scrolledTo.allSatisfy { $0 <= layout.maxReadableTop })
        layout.unpin()
    }

    @Test("After a posture change deep in a service, the anchor is reached by stepping, not from a stale frame")
    @MainActor
    func deepPostureChange() {
        let layout = ReaderLayout()
        var scrolledTo: [CGFloat] = []
        layout.scrollToContentY = { scrolledTo.append($0) }
        layout.order = (0..<106).map { "p\($0)" }
        layout.viewportHeight = 600
        layout.record("p81", frame: CGRect(x: 0, y: 30000, width: 300, height: 800))
        layout.appeared("p81")
        layout.isScrolling = true
        layout.scrolled(readableTop: 30200)
        layout.scrollingEnded()
        #expect(layout.anchor == ReadingAnchor(id: "p81", fraction: 0.25))

        // Reopened: the new width estimates the page, which ends up at the end of the service.
        layout.disappeared("p81")
        for (index, y) in [(104, 52000.0), (105, 52900.0)] {
            layout.record("p\(index)", frame: CGRect(x: 0, y: y, width: 500, height: 900))
            layout.appeared("p\(index)")
        }
        layout.scrolled(readableTop: 52400)
        layout.pin()
        #expect(scrolledTo.isEmpty)
        // Back a page from the first prayer laid out.
        #expect(layout.nextStop(toward: layout.anchor!) == 51400)

        // Once the prayer is laid out on screen, its measured frame puts the same line back on top.
        layout.record("p81", frame: CGRect(x: 0, y: 24000, width: 500, height: 1200))
        layout.appeared("p81")
        layout.record("p81", frame: CGRect(x: 0, y: 24000, width: 500, height: 1200))
        #expect(scrolledTo == [24300])
        #expect(layout.anchor == ReadingAnchor(id: "p81", fraction: 0.25))
        layout.unpin()
    }

    @Test("A Contents jump holds its target through a relayout that happens mid-jump")
    @MainActor
    func contentsJumpPath() {
        let layout = ReaderLayout()
        var scrolledTo: [CGFloat] = []
        layout.scrollToContentY = { scrolledTo.append($0) }
        layout.order = ["a", "b", "c", "d", "e"]
        layout.viewportHeight = 600
        for (id, y) in [("a", 8.0), ("b", 900.0)] {
            layout.record(id, frame: CGRect(x: 0, y: y, width: 300, height: 880))
            layout.appeared(id)
        }
        layout.isScrolling = true
        layout.scrolled(readableTop: 100)
        layout.scrollingEnded()
        #expect(layout.anchor?.id == "a")

        // The jump starts: the target is the reading position from now on.
        layout.unpin()
        layout.landed(on: "d")
        layout.pin()
        #expect(scrolledTo.isEmpty)
        #expect(layout.nextStop(toward: layout.anchor!) == 1780)

        layout.appeared("d")
        layout.record("d", frame: CGRect(x: 0, y: 2700, width: 300, height: 900))
        #expect(scrolledTo == [2700])
        layout.scrolled(readableTop: 2700)
        layout.unpin()
        #expect(layout.nextStop(toward: "d") == nil)
        #expect(layout.prayerAtTop() == "d")
    }

    @Test("The text preview grows with the text up to a cap")
    @MainActor
    func typographyPreviewCap() {
        #expect(TypographySheet.previewHeight(natural: 0) == 1)
        #expect(TypographySheet.previewHeight(natural: 80) == 80)
        #expect(TypographySheet.previewHeight(natural: 900) == TypographySheet.previewCap)
    }

    @Test("Rows split across a spread in reading order, the left page first")
    func spreadSplit() {
        let five = SpreadPages.split(Array(1...5))
        #expect(Array(five.left) == [1, 2, 3])
        #expect(Array(five.right) == [4, 5])
        let one = SpreadPages.split([1])
        #expect(Array(one.left) == [1])
        #expect(one.right.isEmpty)
        #expect(SpreadPages.split([Int]()).left.isEmpty)
    }

    @Test("Each reader theme maps to a color scheme and persists")
    @MainActor
    func themes() {
        #expect(ReaderTheme.system.colorScheme == nil)
        #expect(ReaderTheme.light.colorScheme == .light)
        #expect(ReaderTheme.sepia.colorScheme == .light)
        #expect(ReaderTheme.dark.colorScheme == .dark)

        let suiteName = "com.rowshr.siddur.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        ReadingSettings(defaults: defaults).theme = .sepia
        #expect(ReadingSettings(defaults: defaults).theme == .sepia)
    }
}

@Suite("Location consent")
@MainActor
struct LocationConsentTests {
    @Test("Opting out does not initialize location even if iOS permission already exists")
    func defaultOffWithExistingPermission() {
        var creations = 0
        let manager = TestLocationManager(authorization: .authorizedWhenInUse)
        let location = LocationService {
            creations += 1
            return manager
        }

        location.setEnabled(false)
        #expect(creations == 0)
        #expect(manager.delegate == nil)
        #expect(manager.locationRequests == 0)
        #expect(location.coordinate == nil)
    }

    @Test("First opt-in requests approximate location only after permission is granted")
    func consentBeforeLocation() {
        let manager = TestLocationManager(authorization: .notDetermined)
        let location = LocationService { manager }

        location.setEnabled(true)
        location.setEnabled(true)
        #expect(manager.desiredAccuracy == kCLLocationAccuracyReduced)
        #expect(manager.authorizationRequests == 1)
        #expect(manager.locationRequests == 0)

        location.authorizationChanged(.denied, from: manager)
        #expect(manager.locationRequests == 0)
        #expect(location.coordinate == nil)

        location.authorizationChanged(.authorizedWhenInUse, from: manager)
        location.authorizationChanged(.authorizedWhenInUse, from: manager)
        #expect(manager.locationRequests == 1)
        location.receivedLocation(.init(latitude: 40, longitude: -74), from: manager)
        #expect(location.coordinate?.latitude == 40)

        location.authorizationChanged(.denied, from: manager)
        #expect(location.coordinate == nil)
    }

    @Test("Turning location off clears the position and ignores callbacks from the old session")
    func optOutAndReenable() {
        let oldManager = TestLocationManager(authorization: .authorizedWhenInUse)
        let newManager = TestLocationManager(authorization: .authorizedWhenInUse)
        var managers = [oldManager, newManager]
        let location = LocationService { managers.removeFirst() }

        location.setEnabled(true)
        #expect(oldManager.authorizationRequests == 0)
        #expect(oldManager.locationRequests == 1)
        location.receivedLocation(.init(latitude: 40, longitude: -74), from: oldManager)
        #expect(location.coordinate != nil)

        location.setEnabled(false)
        #expect(oldManager.delegate == nil)
        #expect(location.coordinate == nil)
        #expect(!location.isAuthorized)
        location.receivedLocation(.init(latitude: 40, longitude: -74), from: oldManager)
        location.authorizationChanged(.authorizedAlways, from: oldManager)
        #expect(location.coordinate == nil)
        #expect(oldManager.locationRequests == 1)

        location.setEnabled(true)
        location.receivedLocation(.init(latitude: 40, longitude: -74), from: oldManager)
        location.authorizationChanged(.denied, from: oldManager)
        #expect(location.isAuthorized)
        #expect(location.coordinate == nil)
        #expect(newManager.locationRequests == 1)
        location.receivedLocation(.init(latitude: 41, longitude: -74), from: newManager)
        #expect(location.coordinate?.latitude == 41)
    }
}

@MainActor
private final class TestLocationManager: LocationManaging {
    weak var delegate: (any CLLocationManagerDelegate)?
    var desiredAccuracy: CLLocationAccuracy = kCLLocationAccuracyBest
    let authorizationStatus: CLAuthorizationStatus
    private(set) var authorizationRequests = 0
    private(set) var locationRequests = 0

    init(authorization: CLAuthorizationStatus) {
        authorizationStatus = authorization
    }

    func requestWhenInUseAuthorization() { authorizationRequests += 1 }
    func requestLocation() { locationRequests += 1 }
}
