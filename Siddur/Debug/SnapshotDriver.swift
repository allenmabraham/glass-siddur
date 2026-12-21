#if DEBUG
import SwiftUI
import Observation
#if canImport(AppKit)
import AppKit
#endif

/// Development aid (Debug builds only): when launched with SIDDUR_SNAPSHOT_DIR set,
/// walks through the app's screens. On macOS it saves a PNG of its own window per
/// scenario. On iOS it writes `<name>.ready` into the directory and waits for a
/// `<name>.done` marker, so a shell loop can run `simctl io booted screenshot`.
@MainActor
@Observable
final class SnapshotDriver {
    static let shared = SnapshotDriver()

    let directory: String? = ProcessInfo.processInfo.environment["SIDDUR_SNAPSHOT_DIR"]
    var isEnabled: Bool { directory != nil }

    // State the views observe so the driver can open sheets and type queries.
    var showTypography = false
    var showSettings = false
    var searchQuery = ""
    var selectedRow: String?
    var jumpTarget: String?
    /// The open reader's measurements, for `runAudit`.
    @ObservationIgnored var reader: ReaderLayout?
    /// Scrolls the open reader so a prayer's unit point lines up with the viewport's.
    @ObservationIgnored var midScroll: ((String, Double) -> Void)?

    struct Scenario {
        let name: String
        let wait: Double
        let apply: @MainActor (RootView.Controls) -> Void
    }

    func run(controls: RootView.Controls) async {
        guard let directory else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let settings = ReadingSettings.shared
        func setLanguage(_ mode: LanguageMode) {
            settings.setLanguageMode(mode, open: DeviceContext.shared.isOpen)
        }
        let ashk = SiddurLibrary.root(for: .ashkenaz)
        let shacharit = ashk.descendant(titled: ["Weekday", "Shacharit"])!
        let modeh = ashk.descendant(titled: ["Weekday", "Shacharit", "Preparatory Prayers"])!
        let kabbalat = ashk.descendant(titled: ["Shabbat", "Kabbalat Shabbat"])!
        let ariShacharit = SiddurLibrary.root(for: .ari).descendant(titled: ["Shacharit"])!

        let scenarios: [Scenario] = [
            // Whatever the saved settings are; on a fresh install, the Hebrew-only default.
            Scenario(name: "00-home-default", wait: 2.5) { c in
                settings.theme = .light; settings.nusach = .ashkenaz
                c.tab.wrappedValue = .today; c.todayPath.wrappedValue = []
            },
            Scenario(name: "00-reader-default", wait: 6) { c in c.todayPath.wrappedValue = [.reader(.ashkenaz, modeh.id)] },
            Scenario(name: "00-reader-jump-tefillin", wait: 2) { _ in
                self.jumpTarget = modeh.descendant(titled: ["Tefillin"])?.id
            },
            Scenario(name: "01-home-light", wait: 2.5) { c in
                settings.theme = .light; settings.nusach = .ashkenaz; setLanguage(.bilingual)
                c.tab.wrappedValue = .today; c.todayPath.wrappedValue = []
            },
            Scenario(name: "02-home-dark", wait: 1.5) { _ in settings.theme = .dark },
            Scenario(name: "03-home-sepia", wait: 1.5) { _ in settings.theme = .sepia },
            Scenario(name: "04-library", wait: 1.5) { c in settings.theme = .light; c.tab.wrappedValue = .library },
            Scenario(name: "05-section-shacharit", wait: 1.5) { c in c.libraryPath.wrappedValue = [.section(.ashkenaz, shacharit.id)] },
            Scenario(name: "06-reader-bilingual", wait: 6) { c in
                c.tab.wrappedValue = .today; c.todayPath.wrappedValue = [.reader(.ashkenaz, modeh.id)]
            },
            Scenario(name: "06b-reader-bilingual-tap", wait: 1.5) { _ in self.selectedRow = "\(modeh.leaves[0].id)#1" },
            Scenario(name: "07-reader-hebrew", wait: 1.5) { _ in self.selectedRow = nil; setLanguage(.hebrew) },
            Scenario(name: "07b-reader-hebrew-tap-reveal", wait: 1.5) { _ in self.selectedRow = "\(modeh.leaves[0].id)#1" },
            Scenario(name: "08-reader-english", wait: 1.5) { _ in setLanguage(.english) },
            Scenario(name: "09-reader-stacked", wait: 1.5) { _ in self.selectedRow = nil; setLanguage(.bilingual); settings.bilingualLayout = .stacked },
            Scenario(name: "10-reader-large-david", wait: 1.5) { _ in
                settings.bilingualLayout = .automatic; settings.fontScale = 1.5; settings.hebrewFontID = "he.david"
            },
            Scenario(name: "11-reader-dark", wait: 1.5) { _ in settings.fontScale = 1.0; settings.hebrewFontID = FontCatalog.hebrew[0].id; settings.theme = .dark },
            Scenario(name: "12-reader-no-nikud", wait: 1.5) { _ in settings.theme = .light; settings.showVowels = false },
            Scenario(name: "13-typography-sheet", wait: 2) { _ in settings.showVowels = true; self.showTypography = true },
            Scenario(name: "14-kabbalat-shabbat", wait: 6) { c in
                self.showTypography = false; c.todayPath.wrappedValue = [.reader(.ashkenaz, kabbalat.id)]
            },
            Scenario(name: "15-ari-hebrew-only", wait: 6) { c in
                settings.nusach = .ari; c.todayPath.wrappedValue = [.reader(.ari, ariShacharit.id)]
            },
            Scenario(name: "16-home-ari", wait: 1.5) { c in c.todayPath.wrappedValue = [] },
            Scenario(name: "17-home-sefard", wait: 1.5) { _ in settings.nusach = .sefard },
            Scenario(name: "18-search", wait: 2) { c in settings.nusach = .ashkenaz; c.tab.wrappedValue = .search; self.searchQuery = "kaddish" },
            Scenario(name: "19-settings", wait: 2) { c in c.tab.wrappedValue = .today; self.showSettings = true },
        ]

        let chumash = ChumashSettings.shared
        let progress = ShnayimMikraProgress.shared
        let week = chumash.currentWeek()
        let parsha = week.parshiyot.first ?? 0
        let chumashScenarios: [Scenario] = [
            Scenario(name: "c00-today", wait: 2.5) { c in
                settings.theme = .light; settings.nusach = .ashkenaz; setLanguage(.hebrew)
                settings.fontScale = 1; settings.showVowels = true; settings.showCantillation = true
                chumash.mode = .verse; chumash.rashi = .collapsed; chumash.studyShowsOnkelos = true
                chumash.englishNames = false; chumash.rashiScript = false; settings.hebrewFontID = FontCatalog.hebrew[0].id
                for aliyah in 0..<7 { progress.setComplete(aliyah < 2, parsha: parsha, aliyah: aliyah, cycle: week.cycleYear) }
                c.tab.wrappedValue = .today; c.todayPath.wrappedValue = []
            },
            Scenario(name: "c01-chumash-home", wait: 2) { c in c.tab.wrappedValue = .chumash; c.chumashPath.wrappedValue = [] },
            Scenario(name: "c02-parsha", wait: 2) { c in c.chumashPath.wrappedValue = [.parsha(parsha)] },
            Scenario(name: "c03-verse-hebrew", wait: 3) { c in c.chumashPath.wrappedValue = [.parsha(parsha), .chumash(.parsha(parsha), focus: nil)] },
            Scenario(name: "c04-verse-hebrew-tap", wait: 1.5) { _ in
                self.selectedRow = ChumashLibrary.parsha(parsha).map { "\($0.range.start.key)m1m2t" }
            },
            Scenario(name: "c05-verse-rashi-inline", wait: 1.5) { _ in self.selectedRow = nil; chumash.rashi = .inline },
            Scenario(name: "c06-verse-bilingual", wait: 1.5) { _ in setLanguage(.bilingual) },
            Scenario(name: "c07-aliyah-mode", wait: 2) { _ in chumash.rashi = .collapsed; chumash.mode = .aliyah },
            Scenario(name: "c08-aliyah-second-pass", wait: 2) { _ in self.jumpTarget = "p\(ReadingSegment.anchor(parsha: parsha, aliyah: 0))~2" },
            Scenario(name: "c09-passage-targum", wait: 2) { _ in chumash.mode = .passage; self.jumpTarget = "pass~t" },
            Scenario(name: "c10-study-rashi", wait: 2) { _ in chumash.mode = .study; chumash.rashi = .inline; self.jumpTarget = nil },
            Scenario(name: "c11-jump-third", wait: 2) { _ in chumash.rashi = .collapsed; self.jumpTarget = ReadingSegment.anchor(parsha: parsha, aliyah: 2) },
            Scenario(name: "c12-dark", wait: 1.5) { _ in settings.theme = .dark },
            Scenario(name: "c13-sepia-no-nikud", wait: 1.5) { _ in
                settings.theme = .sepia; settings.showVowels = false; settings.showCantillation = false
            },
            Scenario(name: "c14-large-type", wait: 1.5) { _ in
                settings.theme = .light; settings.showVowels = true; settings.showCantillation = true; settings.fontScale = 1.6
            },
            Scenario(name: "c15-typography", wait: 2) { _ in settings.fontScale = 1; self.showTypography = true },
            Scenario(name: "c15a-shevii-verse", wait: 3) { c in
                self.showTypography = false; chumash.mode = .verse
                c.chumashPath.wrappedValue = [.parsha(parsha), .chumash(.parsha(parsha), focus: ReadingSegment.anchor(parsha: parsha, aliyah: 6))]
            },
            Scenario(name: "c15b-shevii-aliyah", wait: 2.5) { _ in chumash.mode = .aliyah },
            Scenario(name: "c15c-shevii-passage", wait: 2.5) { _ in chumash.mode = .passage },
            Scenario(name: "c15d-shevii-study", wait: 2.5) { _ in chumash.mode = .study },
            Scenario(name: "c15e-shevii-verse-again", wait: 2.5) { _ in chumash.mode = .verse },
            Scenario(name: "c15f-zoom-in", wait: 2.5) { _ in settings.fontScale = 1.6 },
            Scenario(name: "c15g-zoom-out", wait: 2.5) { _ in settings.fontScale = 1 },
            Scenario(name: "c16-perek", wait: 3) { c in
                self.showTypography = false; chumash.mode = .verse; setLanguage(.hebrew)
                c.chumashPath.wrappedValue = [.chumashBook(0), .chumash(.chapter(book: 0, chapter: 1), focus: nil)]
            },
            Scenario(name: "c17-book", wait: 2) { c in c.chumashPath.wrappedValue = [.chumashBook(0)] },
            Scenario(name: "c17a-perek-32", wait: 3) { c in
                c.chumashPath.wrappedValue = [.chumashBook(0), ChumashBookView.route(book: 0, chapter: 32)]
            },
            Scenario(name: "c18-settings", wait: 2) { c in
                c.chumashPath.wrappedValue = []; c.tab.wrappedValue = .today; self.showSettings = true
            },
            Scenario(name: "c19-chumash-tab", wait: 2) { c in
                self.showSettings = false; c.tab.wrappedValue = .chumash; c.chumashPath.wrappedValue = []
            },
            Scenario(name: "c19-rashi-script", wait: 3) { c in
                chumash.mode = .study; chumash.rashi = .inline; chumash.rashiScript = true
                c.chumashPath.wrappedValue = [.parsha(parsha), .chumash(.parsha(parsha), focus: nil)]
            },
            Scenario(name: "c20-font-noto", wait: 2) { _ in chumash.rashiScript = false; chumash.rashi = .collapsed; chumash.mode = .verse; settings.hebrewFontID = "he.noto" },
            Scenario(name: "c21-font-cardo", wait: 2) { _ in settings.hebrewFontID = "he.cardo" },
            Scenario(name: "c22-english-names", wait: 2) { c in
                settings.hebrewFontID = FontCatalog.hebrew[0].id; chumash.englishNames = true; c.chumashPath.wrappedValue = []
            },
            Scenario(name: "c23-english-names-parsha", wait: 2) { c in c.chumashPath.wrappedValue = [.parsha(parsha)] },
            Scenario(name: "c24-done", wait: 0.5) { c in
                chumash.englishNames = false; c.chumashPath.wrappedValue = []
            },
        ]

        try? await Task.sleep(for: .seconds(1.5))
        #if os(macOS)
        NSApp.activate()
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
        #endif
        let environment = ProcessInfo.processInfo.environment
        var selected = environment["SIDDUR_SNAPSHOT_SET"] == "chumash" ? chumashScenarios : scenarios
        // A comma-separated list of name prefixes, e.g. "c00,c15", to retake a few.
        if let only = environment["SIDDUR_SNAPSHOT_ONLY"]?.split(separator: ",") {
            selected = selected.filter { scenario in only.contains { scenario.name.hasPrefix($0) } }
        }
        for scenario in selected {
            withAnimation(nil) { scenario.apply(controls) }
            try? await Task.sleep(for: .seconds(scenario.wait))
            #if os(macOS)
            capture(named: scenario.name, into: directory)
            #else
            await signalAndWait(named: scenario.name, in: directory)
            #endif
        }
        #if os(macOS)
        NSApp.terminate(nil)
        #else
        FileManager.default.createFile(atPath: directory + "/ALL-DONE", contents: nil)
        #endif
    }

    #if !os(macOS)
    private func signalAndWait(named name: String, in directory: String) async {
        let ready = directory + "/" + name + ".ready"
        let done = directory + "/" + name + ".done"
        FileManager.default.createFile(atPath: ready, contents: nil)
        for _ in 0..<100 {
            if FileManager.default.fileExists(atPath: done) { return }
            try? await Task.sleep(for: .milliseconds(200))
        }
        print("snapshot \(name): timed out waiting for screenshot")
    }
    #endif

    #if os(macOS)
    /// CGWindowListCreateImage is gone from the macOS 26 headers but still exported;
    /// capturing our own windows through it needs no Screen Recording permission.
    private typealias WindowListImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private func captureViaCoreGraphics(windows: [NSWindow], named name: String, into directory: String) -> Bool {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { print("no CGWindowListCreateImage symbol"); return false }
        let fn = unsafeBitCast(sym, to: WindowListImage.self)
        guard let base = windows.first(where: { $0.sheetParent == nil }) ?? windows.first else { return false }
        // kCGWindowListOptionIncludingWindow = 1 << 3, kCGWindowImageBoundsIgnoreFraming = 1 << 0, kCGWindowImageBestResolution = 1 << 3
        func save(_ window: NSWindow, suffix: String) -> Bool {
            guard let img = fn(.null, 1 << 3, UInt32(window.windowNumber), (1 << 0) | (1 << 3))?.takeRetainedValue(), img.width > 1 else { print("CG capture returned nothing"); return false }
            let rep = NSBitmapImageRep(cgImage: img)
            guard let png = rep.representation(using: .png, properties: [:]) else { return false }
            try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + suffix + ".png"))
            print("snapshot \(name)\(suffix) via CG: \(img.width)x\(img.height)")
            return true
        }
        let ok = save(base, suffix: "")
        for sheet in windows where sheet.sheetParent != nil { _ = save(sheet, suffix: "-sheet") }
        return ok
    }

    /// Renders every visible window (main + any sheet) from inside the process,
    /// so no Screen Recording permission is needed. Backdrop blur is approximated.
    private func capture(named name: String, into directory: String) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil }
        if captureViaCoreGraphics(windows: windows, named: name, into: directory) { return }
        guard let base = windows.first(where: { $0.sheetParent == nil }) ?? windows.first else { print("snapshot \(name): no window"); return }
        let scale = base.backingScaleFactor
        let ordered = windows.sorted { ($0.sheetParent == nil ? 0 : 1) < ($1.sheetParent == nil ? 0 : 1) }
        let union = ordered.reduce(base.frame) { $0.union($1.frame) }
        let size = NSSize(width: union.width * scale, height: union.height * scale)
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        for window in ordered {
            guard let view = window.contentView?.superview ?? window.contentView, let layer = view.layer,
                  let ctx = NSGraphicsContext.current?.cgContext else { continue }
            ctx.saveGState()
            ctx.translateBy(x: (window.frame.minX - union.minX) * scale, y: (window.frame.minY - union.minY) * scale)
            ctx.scaleBy(x: scale, y: scale)
            if view.isFlipped { ctx.translateBy(x: 0, y: view.bounds.height); ctx.scaleBy(x: 1, y: -1) }
            layer.render(in: ctx)
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = out.representation(using: .png, properties: [:]) else { return }
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name + ".png")
        try? png.write(to: url)
        print("snapshot \(name): \(Int(size.width))x\(Int(size.height)) windows=\(ordered.count)")
    }
    #endif
}
#endif
