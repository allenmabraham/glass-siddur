import SwiftUI

/// Reads a parsha or a perek in the chosen structure: each pasuk twice and its Targum,
/// each aliyah twice and its Targum, the whole passage twice and then all its Targum,
/// or the Chumash once for study.
///
/// It is laid out like the siddur's reader. On an open iPhone Duo, Hebrew and English
/// make a spread with Mikra and Onkelos on the right page and the English and Rashi on
/// the left; with one language, the facing page carries the aliyot and reading controls.
/// Half open on a table, the text stands on the upper half and the controls lie on the
/// lower one. A wide iPad window keeps the controls in a sidebar and sets the commentary
/// in its own column.
struct ChumashReaderView: View {
    let passage: ChumashPassage
    let focus: String?

    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(ShnayimMikraProgress.self) private var progress
    @Environment(DeviceContext.self) private var device
    @Environment(\.layoutDirection) private var direction

    @State private var verses: [VerseRef: ChumashVerse] = [:]
    @State private var loadError: String?
    @State private var lines: [ChumashLine] = []
    /// Line id → the aliyah anchor it reads in, for the contents and for resuming.
    @State private var anchors: [String: String] = [:]
    @State private var selection: String?
    @State private var expandedRashi: Set<String> = []
    @State private var currentLine: String?
    @State private var jumpTarget: String?
    @State private var showTypography = false
    @State private var pinchBase: Double?
    /// The row to keep at the top while text size changes, until the page settles.
    @State private var zoomAnchor = ReadingAnchor()
    @State private var zoomSettle: Task<Void, Never>?
    @State private var scrollSettle: Task<Void, Never>?
    /// The row being scrolled to, and where it sits in the page, once it's laid out.
    @State private var settling: String?
    @State private var settlingOffset: CGFloat?

    private let pageInset: CGFloat = 20
    /// Width of the iPad sidebar, and the window width from which it appears.
    private let sidebarWidth: CGFloat = 340
    private let sidebarThreshold: CGFloat = 1000

    private var mode: LanguageMode { settings.languageMode(open: device.isOpen) }
    private var segments: [ReadingSegment] { ShnayimMikraPlan.segments(for: passage) }
    private var currentAnchor: String? { currentLine.flatMap { anchors[$0] } }
    /// Worked out when progress is shown or saved, so a reader left open over Shabbat
    /// records the following week's reading in the new cycle.
    private var cycle: Int { chumash.currentWeek().cycleYear }

    var body: some View {
        GeometryReader { proxy in
            let panes = panes(in: proxy)
            ZStack {
                page(panes)
                    .environment(\.layoutDirection, direction)
                    .frame(width: panes.text.width, height: panes.text.height)
                    .position(x: panes.text.midX, y: panes.text.midY)
                if let controls = panes.controls {
                    ChumashControls(passage: passage, segments: segments, cycle: cycle, current: currentAnchor) { jumpTarget = $0 }
                        .environment(\.layoutDirection, direction)
                        .frame(width: controls.width, height: controls.height)
                        .position(x: controls.midX, y: controls.midY)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .background(Backdrop(style: .reader))
        .simultaneousGesture(pinchToZoom)
        .navigationTitle(chumash.title(of: passage))
        .navigationSubtitle(chumash.mode.title(for: passage))
        .inlineTitle()
        .hidesTabBar()
        .prefersToolbarItemsInVerticalBar()
        .minimizesReaderBarOnScroll()
        .keepsScreenAwake(settings.keepScreenAwake)
        .toolbar { toolbar }
        .sheet(isPresented: $showTypography) { TypographySheet(sample: typographySample) }
        .task(id: passage) { await load() }
        .onChange(of: focus) { _, focus in
            // The same passage opened again at another place keeps this view.
            if let focus, !verses.isEmpty { jumpTarget = focus }
        }
        .onChange(of: chumash.mode) { rebuild(keeping: currentLine) }
        .onChange(of: chumash.studyShowsOnkelos) { rebuild(keeping: currentLine) }
        .onChange(of: TextMetrics(settings)) { holdPositionWhileResizing() }
        .onChange(of: currentAnchor) { _, anchor in
            progress.remember(.init(passage: passage, anchor: anchor))
        }
        #if DEBUG
        .onChange(of: SnapshotDriver.shared.jumpTarget) { _, target in jumpTarget = target }
        #endif
        .modifier(ChumashSnapshotHooks(showTypography: $showTypography, selection: $selection))
    }

    // MARK: - Layout

    private func panes(in proxy: GeometryProxy) -> ReadingArrangement.Panes {
        let arrangement = ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: pageInset)
        if arrangement == .page, proxy.size.width >= sidebarThreshold {
            return .init(text: CGRect(x: sidebarWidth, y: 0, width: proxy.size.width - sidebarWidth, height: proxy.size.height),
                         controls: CGRect(x: 0, y: 0, width: sidebarWidth, height: proxy.size.height))
        }
        return arrangement.panes(in: proxy.size, mode: mode, inset: pageInset)
    }

    /// Companions beside the Hebrew on a spread or a wide page; under it otherwise.
    private func columns(for panes: ReadingArrangement.Panes) -> (VerseColumns, maxWidth: CGFloat) {
        if let spread = panes.spread {
            return (.columns(left: spread.left, gutter: spread.gutter, right: spread.right), .infinity)
        }
        let width = min(1100, panes.text.width - 2 * pageInset)
        let wantsColumns = mode != .hebrew || chumash.rashi == .inline
        if wantsColumns, settings.bilingualLayout != .stacked, width >= 700,
           settings.bilingualLayout == .sideBySide || settings.resolvedLayout(forWidth: width) == .sideBySide {
            let gutter: CGFloat = 36
            let column = (width - gutter) / 2
            return (.columns(left: column, gutter: gutter, right: column), 1100)
        }
        return (.stacked, 760)
    }

    private func page(_ panes: ReadingArrangement.Panes) -> some View {
        let (columns, maxWidth) = columns(for: panes)
        return ScrollViewReader { proxy in
            ScrollView {
                if verses.isEmpty {
                    status.frame(maxWidth: .infinity).padding(.top, 120)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        header(columns)
                        ForEach(lines) { line in
                            let tracked = line.id == settling
                            row(line, columns: columns)
                                .id(line.id)
                                .onGeometryChange(for: CGFloat?.self) { geometry in
                                    tracked ? geometry.frame(in: .scrollView).minY : nil
                                } action: { offset in
                                    if tracked, let offset { settlingOffset = offset }
                                }
                        }
                        ChumashAttribution().frame(maxWidth: .infinity)
                    }
                    .scrollTargetLayout()
                    .frame(maxWidth: maxWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, pageInset)
                    .padding(.top, 8)
                    .padding(.bottom, 48)
                }
            }
            .scrollPosition(id: $currentLine, anchor: .top)
            .scrollEdgeEffectStyle(device.isFoldable ? .hard : .soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .onChange(of: jumpTarget) { _, target in
                guard let target else { return }
                jumpTarget = nil
                settle(at: target, using: proxy)
            }
        }
    }

    @ViewBuilder private var status: some View {
        if let loadError {
            ContentUnavailableView("Couldn't open the Chumash", systemImage: "exclamationmark.triangle", description: Text(loadError))
        } else {
            ProgressView()
        }
    }

    private func header(_ columns: VerseColumns) -> some View {
        let size = settings.hebrewPointSize * 1.35
        return VStack(spacing: 8) {
            ColumnHeading(columns: columns) {
                HStack(spacing: 12) {
                    Rule()
                    Text(passage.heTitle)
                        .font(settings.hebrewFont.boldFont(size: size) ?? settings.hebrewFont.font(size: size).bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .layoutPriority(1)
                    Rule()
                }
            } english: {
                VStack(spacing: 4) {
                    if chumash.englishNames {
                        Text(englishHeading.uppercased())
                            .font(.system(size: max(11, settings.englishPointSize * 0.72), weight: .semibold))
                            .tracking(2.2)
                    }
                    Text(passage.range?.description ?? "")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
            }
            Label(chumash.mode.summary, systemImage: chumash.mode.symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
                .inHebrewColumn(columns)
        }
        .padding(.top, 4)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var englishHeading: String {
        switch passage {
        case .parsha: "Parashat \(passage.title)"
        case .chapter: passage.title
        }
    }

    @ViewBuilder private func row(_ line: ChumashLine, columns: VerseColumns) -> some View {
        switch line.kind {
        case .aliyahHeading(let segment, let primary):
            AliyahHeadingView(segment: segment, primary: primary, columns: columns,
                              showsParsha: passage.parshaNumber != segment.parsha || isChapter, cycle: cycle)
        case .chapterHeading(let book, let chapter):
            ChapterHeadingView(book: book, chapter: chapter, columns: columns)
        case .pass(let pass):
            PassBanner(pass: pass).inHebrewColumn(columns)
        case .verse(let ref, let texts, let companions):
            ChumashVerseView(ref: ref, verse: verses[ref], texts: texts, companions: companions, columns: columns,
                             isStudy: chumash.mode == .study, selection: $selection, expandedRashi: $expandedRashi)
        case .completion(let done):
            CompletionRow(segments: done, all: segments, cycle: cycle, mode: chumash.mode) { jumpTarget = $0 }
        }
    }

    private var isChapter: Bool {
        if case .chapter = passage { true } else { false }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        @Bindable var chumash = chumash
        ToolbarItemGroup(placement: .readerBar) {
            Menu {
                Picker("Reading structure", selection: $chumash.mode) {
                    ForEach(ShnayimMikraMode.allCases) { option in
                        Label { Text(option.title(for: passage)); Text(option.summary) } icon: { Image(systemName: option.symbol) }
                            .tag(option)
                    }
                }
            } label: {
                Label(chumash.mode.heTitle, systemImage: chumash.mode.symbol)
                    .labelStyle(.titleAndIcon)
            }
            .accessibilityLabel("Reading structure")
            .accessibilityValue(chumash.mode.title)
            Menu {
                Picker("Language", selection: settings.languageModeBinding(open: device.isOpen)) {
                    ForEach(LanguageMode.allCases) { mode in
                        Label(mode == .hebrew ? "Hebrew only" : mode == .english ? "With English" : "Hebrew and English", systemImage: mode.symbol).tag(mode)
                    }
                }
                Picker("Rashi", selection: $chumash.rashi) {
                    ForEach(RashiDisplay.allCases) { Text("Rashi: \($0.label)").tag($0) }
                }
                if chumash.mode == .study {
                    Toggle("Targum Onkelos", isOn: $chumash.studyShowsOnkelos)
                }
            } label: {
                Label("Texts", systemImage: "text.bubble")
            }
        }
        ToolbarSpacer(.flexible, placement: .readerBar)
        ToolbarItemGroup(placement: .readerBar) {
            Menu {
                ForEach(segments, id: \.anchor) { segment in
                    Button {
                        jumpTarget = segment.anchor
                    } label: {
                        Label {
                            Text("\(Aliyah.hebrewName(segment.aliyah)) · \(Aliyah.englishName(segment.aliyah))")
                            Text(segment.range.description)
                        } icon: {
                            Image(systemName: progress.isComplete(parsha: segment.parsha, aliyah: segment.aliyah, cycle: cycle) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                }
            } label: {
                Label("Aliyot", systemImage: "list.bullet")
            }
            Button {
                showTypography = true
            } label: {
                Label("Text size and fonts", systemImage: "textformat.size")
            }
        }
    }

    private var pinchToZoom: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.02)
            .onChanged { value in
                if pinchBase == nil { pinchBase = settings.fontScale }
                settings.setFontScale((pinchBase ?? 1) * value.magnification)
            }
            .onEnded { _ in pinchBase = nil }
    }

    // MARK: - Loading

    private func load() async {
        // A navigation stack can hand this view a new passage in place of the old one.
        verses = [:]
        loadError = nil
        currentLine = nil
        expandedRashi = []
        rebuild(keeping: nil)
        guard let range = passage.range else {
            loadError = "This passage isn't in the bundled Chumash."
            return
        }
        do {
            let list = try await Task.detached(priority: .userInitiated) { try ChumashLibrary.verses(in: range) }.value
            verses = Dictionary(uniqueKeysWithValues: list.map { ($0.ref, $0) })
        } catch {
            loadError = error.localizedDescription
            return
        }
        progress.remember(.init(passage: passage, anchor: focus.flatMap { anchors[$0] }))
        if let focus { jumpTarget = focus }
    }

    /// Rebuilds the reading order after the structure changes, keeping the same pasuk at the top.
    private func rebuild(keeping line: String?) {
        let old = lines
        lines = ShnayimMikraPlan.lines(for: passage, mode: chumash.mode, onkelosInStudy: chumash.studyShowsOnkelos)
        var map: [String: String] = [:]
        var current: String?
        for line in lines {
            if case .aliyahHeading(let segment, _) = line.kind { current = segment.anchor }
            if let current { map[line.id] = current }
        }
        anchors = map
        selection = nil
        if let line, !verses.isEmpty, let target = ShnayimMikraPlan.line(equivalentTo: line, in: old, to: lines) {
            jumpTarget = target
        }
    }

    /// Brings `target` to the top of the page. A lazy stack places rows it hasn't laid out
    /// yet by estimate, so one scroll can land short or long; scroll again as those rows are
    /// measured, until a scroll no longer moves the target.
    private func settle(at target: String, using proxy: ScrollViewProxy) {
        scrollSettle?.cancel()
        settling = target
        settlingOffset = nil
        scrollSettle = Task { @MainActor in
            defer {
                if settling == target { settling = nil }
                // A programmatic scroll doesn't update the scroll position's binding.
                if !Task.isCancelled { currentLine = target }
            }
            var last: CGFloat?
            for _ in 0..<24 {
                proxy.scrollTo(target, anchor: .top)
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                if let now = settlingOffset, let last, abs(now - last) < 0.5 { return }
                last = settlingOffset
            }
        }
    }

    /// Keeps the line at the top in place while the text grows or shrinks around it.
    private func holdPositionWhileResizing() {
        guard let anchor = zoomAnchor.hold(currentLine) else { return }
        jumpTarget = anchor
        zoomSettle?.cancel()
        zoomSettle = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            zoomAnchor.release()
        }
    }

    /// The pasuk at the top of the page, for the text sheet's preview.
    private var typographySample: TypographySample {
        let ref = lines.lazy.compactMap { line -> VerseRef? in
            if case .verse(let ref, _, _) = line.kind { ref } else { nil }
        }
        let top = currentLine.flatMap { id in lines.firstIndex { $0.id == id } }
        let verse = (top.map { Array(lines[$0...]) } ?? lines).lazy.compactMap { line -> ChumashVerse? in
            if case .verse(let ref, _, _) = line.kind { verses[ref] } else { nil }
        }.first ?? ref.first.flatMap { verses[$0] }
        return verse.map { TypographySample(hebrew: $0.mikra, english: $0.english) } ?? .bereshit
    }
}

/// What changes the height of the text: a change of any of these reflows the page.
private struct TextMetrics: Equatable {
    let scale: Double
    let lineSpacing: Double
    let hebrewFont: String
    let englishFont: String

    @MainActor init(_ settings: ReadingSettings) {
        scale = settings.fontScale
        lineSpacing = settings.lineSpacing
        hebrewFont = settings.hebrewFontID
        englishFont = settings.englishFontID
    }
}

/// The end of an aliyah (or of the whole passage): mark it read, then go on.
private struct CompletionRow: View {
    let segments: [ReadingSegment]
    let all: [ReadingSegment]
    let cycle: Int
    let mode: ShnayimMikraMode
    let jump: (String) -> Void
    @Environment(ShnayimMikraProgress.self) private var progress
    @Environment(ReadingSettings.self) private var settings

    /// The aliyot this stretch finishes; a perek that stops mid-aliyah finishes none of it.
    private var markable: [ReadingSegment] { segments.filter { $0.recordsProgress(in: mode) } }

    var body: some View {
        let markable = markable
        let done = !markable.isEmpty && markable.allSatisfy { progress.isComplete(parsha: $0.parsha, aliyah: $0.aliyah, cycle: cycle) }
        let next = segments.last.flatMap { last in all.firstIndex(of: last).flatMap { all[safe: $0 + 1] } }
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if !markable.isEmpty {
                    Button {
                        withAnimation(.snappy) { progress.setComplete(!done, segments: markable, cycle: cycle) }
                    } label: {
                        Label(done ? "Read twice with Targum" : markTitle, systemImage: done ? "checkmark.circle.fill" : "circle")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.glass)
                    .tint(done ? .brand : .primary)
                    .sensoryFeedback(.success, trigger: done) { _, now in now }
                }
                if let next {
                    Button {
                        jump(next.anchor)
                    } label: {
                        HStack(spacing: 6) {
                            Text(Aliyah.hebrewName(next.aliyah)).font(settings.hebrewFont.font(size: 16))
                            Image(systemName: "arrow.down")
                        }
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Next: \(Aliyah.englishName(next.aliyah)) aliyah")
                }
            }
            if markable.count < segments.count, let partial = segments.first(where: { !$0.isWholeAliyah }) {
                Text("The \(Aliyah.englishName(partial.aliyah).lowercased()) aliyah is only partly in this perek; mark it read from its parsha.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }

    private var markTitle: String {
        if markable.count == 1, let segment = markable.first {
            return "Mark \(Aliyah.englishName(segment.aliyah).lowercased()) aliyah read"
        }
        return "Mark all read"
    }
}

/// The facing page on an open Duo, the lower half on a table, or the iPad sidebar:
/// the reading structure, the texts shown, and the aliyot with progress.
struct ChumashControls: View {
    let passage: ChumashPassage
    let segments: [ReadingSegment]
    let cycle: Int
    let current: String?
    let jump: (String) -> Void

    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(ShnayimMikraProgress.self) private var progress
    @Environment(DeviceContext.self) private var device

    var body: some View {
        @Bindable var chumash = chumash
        List {
            Section {
                ForEach(segments, id: \.anchor) { segment in
                    let active = current == segment.anchor
                    let done = progress.isComplete(parsha: segment.parsha, aliyah: segment.aliyah, cycle: cycle)
                    HStack(spacing: 10) {
                        if segment.recordsProgress(in: chumash.mode) {
                            Button {
                                withAnimation(.snappy) { progress.toggle(parsha: segment.parsha, aliyah: segment.aliyah, cycle: cycle) }
                            } label: {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(done ? Color.brand : Color.secondary)
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(done ? "Mark unread" : "Mark read")
                        } else {
                            // Chumash study, or part of an aliyah: shown, but not marked from here.
                            Image(systemName: done ? "checkmark.circle.fill" : "circle.dotted")
                                .foregroundStyle(done ? Color.brand.opacity(0.6) : Color.secondary.opacity(0.6))
                                .accessibilityLabel(done ? "Read" : "Not read")
                        }
                        Button { jump(segment.anchor) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(Aliyah.englishName(segment.aliyah))
                                    Text(segment.range.description).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(Aliyah.hebrewName(segment.aliyah)).font(settings.hebrewFont.font(size: 17))
                            }
                            .fontWeight(active ? .semibold : .regular)
                            .foregroundStyle(active ? Color.brand : .primary)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            } header: {
                SectionHeading(title: "Aliyot", hebrew: "עליות")
            }
            Section {
                ForEach(ShnayimMikraMode.allCases) { option in
                    Button {
                        withAnimation(.snappy) { chumash.mode = option }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.symbol).foregroundStyle(Color.brand).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.title(for: passage))
                                Text(option.summary).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if option == chumash.mode {
                                Image(systemName: "checkmark").foregroundStyle(Color.brand).fontWeight(.semibold)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(option == chumash.mode ? .isSelected : [])
                }
            } header: {
                SectionHeading(title: "Structure", hebrew: "סדר")
            }
            Section {
                LanguageModePicker(mode: settings.languageModeBinding(open: device.isOpen))
                Picker("Rashi", selection: $chumash.rashi) {
                    ForEach(RashiDisplay.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if chumash.rashi != .off {
                    Toggle("Rashi script", isOn: $chumash.rashiScript)
                }
                if chumash.mode == .study {
                    Toggle("Targum Onkelos", isOn: $chumash.studyShowsOnkelos)
                }
                TextSizeSlider()
            } header: {
                SectionHeading(title: "Texts", hebrew: "טקסט")
            } footer: {
                Text("Rashi: Off hides it, Tap shows it under a pasuk on request, Inline shows it always.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 6, for: .scrollContent)
        .softScrollEdges()
    }
}

/// Snapshot driver hooks; compile to nothing in Release.
private struct ChumashSnapshotHooks: ViewModifier {
    @Binding var showTypography: Bool
    @Binding var selection: String?
    func body(content: Content) -> some View {
        #if DEBUG
        content
            .onChange(of: SnapshotDriver.shared.showTypography) { _, show in showTypography = show }
            .onChange(of: SnapshotDriver.shared.selectedRow) { _, row in withAnimation(nil) { selection = row } }
        #else
        content
        #endif
    }
}
