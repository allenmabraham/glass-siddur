import SwiftUI

/// The page. Loads every prayer under `node`, renders them as one continuous
/// scroll, and floats the reading controls in a glass bar at the bottom (or in the
/// vertical bar on iPhone Duo's cover display).
///
/// On an open Duo the reader becomes a book: bilingual text runs English on the
/// left page and Hebrew on the right with the crease as the gutter; a single
/// language keeps its page and the facing page carries the contents. Half open
/// on a table, the text sits on the upright half and the contents on the flat one.
struct ReaderView: View {
    let nusach: Nusach
    let node: SiddurNode

    @Environment(ReadingSettings.self) private var settings
    @Environment(UserLibrary.self) private var library
    @Environment(DeviceContext.self) private var device
    @Environment(\.layoutDirection) private var direction

    @State private var blocks: [PrayerBlock] = []
    @State private var showTypography = false
    @State private var pinchBase: Double?
    @State private var position = ScrollPosition(idType: String.self)
    /// The prayer at the top of the page, highlighted in the facing-page contents.
    @State private var activePrayer: String?
    @State private var jumpTarget: String?
    @State private var jumpTask: Task<Void, Never>?
    @State private var relayoutTask: Task<Void, Never>?
    @State private var selectedParagraph: String?
    @State private var layout = ReaderLayout()

    /// Margin at the outer edges of a page and on either side of the crease.
    private let pageInset: CGFloat = 20

    private var loadedCount: Int {
        blocks.filter { if case .loaded = $0.state { true } else { false } }.count
    }

    private var mode: LanguageMode { nusach.hasEnglish ? settings.languageMode(open: device.isOpen) : .hebrew }

    /// Everything that reflows the text.
    private var typesetting: Typesetting {
        Typesetting(scale: settings.fontScale, lineSpacing: settings.lineSpacing,
                    hebrewFont: settings.hebrewFontID, englishFont: settings.englishFontID,
                    vowels: settings.showVowels, cantillation: settings.showCantillation,
                    mode: mode, layout: settings.bilingualLayout)
    }

    var body: some View {
        @Bindable var settings = settings
        GeometryReader { proxy in
            let arrangement = ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: pageInset)
            let panes = arrangement.panes(in: proxy.size, mode: mode, inset: pageInset)
            ZStack {
                page(panes)
                    .environment(\.layoutDirection, direction)
                    .frame(width: panes.text.width, height: panes.text.height)
                    .position(x: panes.text.midX, y: panes.text.midY)
                if let controls = panes.controls {
                    facingPage
                        .environment(\.layoutDirection, direction)
                        .frame(width: controls.width, height: controls.height)
                        .position(x: controls.midX, y: controls.midY)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .background(Backdrop(style: .reader))
        .simultaneousGesture(pinchToZoom)
        .navigationTitle(node.title)
        .navigationSubtitle(node.heTitle)
        .inlineTitle()
        .hidesTabBar()
        .prefersToolbarItemsInVerticalBar()
        .minimizesReaderBarOnScroll()
        .keepsScreenAwake(settings.keepScreenAwake)
        .toolbar {
            ToolbarItemGroup(placement: .readerBar) {
                Menu {
                    Picker("Language", selection: settings.languageModeBinding(open: device.isOpen)) {
                        ForEach(LanguageMode.allCases) { mode in
                            Label(mode == .hebrew ? "Hebrew only" : mode == .english ? "English only" : "Hebrew and English", systemImage: mode.symbol).tag(mode)
                        }
                    }
                    if settings.languageMode(open: device.isOpen) == .bilingual {
                        Picker("Layout", selection: $settings.bilingualLayout) {
                            ForEach(BilingualLayout.allCases) { Text($0.label).tag($0) }
                        }
                    }
                } label: {
                    Label(settings.languageMode(open: device.isOpen).label, systemImage: "globe")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(!nusach.hasEnglish)
            }
            ToolbarSpacer(.flexible, placement: .readerBar)
            ToolbarItemGroup(placement: .readerBar) {
                if blocks.count > 1 {
                    Menu {
                        ForEach(blocks) { block in
                            Button(block.node.title) { jumpTarget = block.id }
                        }
                    } label: {
                        Label("Jump to", systemImage: "list.bullet")
                    }
                }
                Toggle(isOn: Binding(
                    get: { library.isBookmarked(node, in: nusach) },
                    set: { if $0 != library.isBookmarked(node, in: nusach) { library.toggleBookmark(node, in: nusach) } }
                )) {
                    Label("Bookmark", systemImage: library.isBookmarked(node, in: nusach) ? "bookmark.fill" : "bookmark")
                }
                .toggleStyle(.button)
                .sensoryFeedback(.impact(weight: .light), trigger: library.isBookmarked(node, in: nusach))
                Button {
                    showTypography = true
                } label: {
                    Label("Text size and fonts", systemImage: "textformat.size")
                }
            }
        }
        .overlay(alignment: .top) { loadingPill }
        .sheet(isPresented: $showTypography) {
            TypographySheet()
        }
        .task(id: node.id) { await loadAll() }
        .onChange(of: blocks.map(\.id), initial: true) { _, ids in layout.order = ids }
        .onChange(of: typesetting) { holdReadingPosition() }
        #if DEBUG
        .onChange(of: SnapshotDriver.shared.jumpTarget) { _, target in
            jumpTarget = target
        }
        .onAppear { SnapshotDriver.shared.reader = layout }
        #endif
        .modifier(SnapshotHooks(showTypography: $showTypography, selection: $selectedParagraph))
        .onAppear { library.markRead(node, in: nusach) }
    }

    // MARK: - Arrangements

    private func page(_ panes: ReadingArrangement.Panes) -> some View {
        ScrollViewReader { proxy in
            prayerScroll(panes)
                .onChange(of: jumpTarget) { _, target in
                    guard let target else { return }
                    jumpTarget = nil
                    jump(to: target)
                }
                .onAppear {
                    layout.scrollToContentY = { y in
                        // `scrollTo(y:)` also moves x by the page inset on a wide page.
                        withoutAnimation { position.scrollTo(point: CGPoint(x: 0, y: y)) }
                    }
                    #if DEBUG
                    SnapshotDriver.shared.midScroll = { [layout] id, y in
                        proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: y))
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(150))
                            layout.scrollingEnded()
                        }
                    }
                    #endif
                }
        }
    }

    private func prayerScroll(_ panes: ReadingArrangement.Panes) -> some View {
        let maxWidth: CGFloat = panes.spread == nil ? 760 : .infinity
        let width = max(0, min(maxWidth, panes.text.width - 2 * pageInset))
        return ScrollView {
            LazyVStack(spacing: 28) {
                if !nusach.hasEnglish && settings.languageMode(open: device.isOpen) != .hebrew {
                    noEnglishNotice
                }
                ForEach(blocks) { block in
                    PrayerBlockView(block: block, nusach: nusach, selection: $selectedParagraph) { Task { await load(block: block) } }
                        .id(block.id)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ReaderLayout.space)) } action: { frame in
                            layout.record(block.id, frame: frame)
                        }
                        .onAppear { layout.appeared(block.id) }
                        .onDisappear { layout.disappeared(block.id) }
                }
                attribution
                    .frame(maxWidth: panes.spread?.left ?? .infinity)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollTargetLayout()
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, pageInset)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .environment(\.readerWidth, width)
            .environment(\.readerSpread, panes.spread)
            .coordinateSpace(.named(ReaderLayout.space))
        }
        .scrollPosition($position, anchor: .top)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, top in
            layout.scrolled(readableTop: top)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom } action: { _, height in
            layout.viewportHeight = height
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom - $0.containerSize.height } action: { _, top in
            layout.maxReadableTop = max(0, top)
        }
        .onScrollPhaseChange { _, phase in
            layout.isScrolling = phase.isScrolling
            if phase == .interacting, pinchBase == nil {
                // A finger dragging the page takes over from a jump or a hold in progress.
                jumpTask?.cancel()
                jumpTask = nil
                relayoutTask?.cancel()
                relayoutTask = nil
                layout.unpin()
            }
            if phase == .idle {
                layout.scrollingEnded()
                if jumpTask == nil, let top = layout.prayerAtTop() { activePrayer = top }
            }
        }
        // Only a new width reflows the text; the height changes as the bars minimize.
        .onChange(of: panes.text.width) { holdReadingPosition() }
        .softScrollEdges()
    }

    /// Scrolls to a prayer's heading and keeps correcting until it is measured there.
    private func jump(to id: String) {
        jumpTask?.cancel()
        relayoutTask?.cancel()
        relayoutTask = nil
        layout.unpin()
        layout.landed(on: id)
        activePrayer = id
        jumpTask = Task { @MainActor in
            await seek(ReadingAnchor(id: id, fraction: 0))
            if Task.isCancelled { return }
            layout.landed(on: id)
            jumpTask = nil
        }
    }

    /// Brings a reading position to the top of the page.
    ///
    /// A scroll to a prayer that isn't laid out lands by estimated heights, which can be
    /// thousands of points off, and SwiftUI refines neither `ScrollPosition` nor
    /// `ScrollViewReader` reliably from there. So after one estimated scroll, the steps
    /// use measured frames only.
    private func seek(_ anchor: ReadingAnchor) async {
        if !layout.isOnScreen(anchor.id) {
            withoutAnimation { position.scrollTo(id: anchor.id, anchor: .top) }
        }
        var previous: CGFloat?
        for _ in 0..<80 {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return }
            guard let stop = layout.nextStop(toward: anchor) else { return }
            // As close as the end of the service allows.
            if let previous, abs(previous - layout.readableTop) < 0.5 { return }
            previous = layout.readableTop
            layout.scrollToContentY?(stop)
        }
    }

    /// Text is about to be laid out again under the reader: keep the same lines at the top,
    /// stepping back to them if the relayout moved them off the page.
    private func holdReadingPosition() {
        layout.pin()
        relayoutTask?.cancel()
        relayoutTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            // The lazy stack re-measures rows it had sized for the old text up to a second
            // later, without moving the page; letting go before then leaves the page wherever
            // that puts it. So hold until the layout has been still for a while.
            var quiet = 0
            var rounds = 0
            while quiet < 3, rounds < 24 {
                rounds += 1
                if Task.isCancelled { return }
                if jumpTask == nil, let anchor = layout.anchor { await seek(anchor) }
                let before = layout.settleState
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                quiet = layout.settleState == before ? quiet + 1 : 0
            }
            layout.unpin()
            relayoutTask = nil
        }
    }

    /// The page opposite the text on an open Duo, or the flat half on a table:
    /// the contents of this section, and the reading controls within thumb's reach.
    private var facingPage: some View {
        ScrollViewReader { proxy in
            contents
                .onAppear { if let activePrayer { proxy.scrollTo(activePrayer, anchor: .center) } }
                .onChange(of: activePrayer) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
        }
    }

    private var contents: some View {
        List {
            Section {
                if nusach.hasEnglish {
                    LanguageModePicker(mode: settings.languageModeBinding(open: device.isOpen))
                }
                TextSizeSlider()
            } header: {
                SectionHeading(title: "Reading", hebrew: "קריאה")
            }
            if blocks.count > 1 {
                Section {
                    ForEach(blocks) { block in
                        let active = (activePrayer ?? blocks.first?.id) == block.id
                        Button { jumpTarget = block.id } label: {
                            HStack {
                                Text(block.node.title)
                                Spacer()
                                Text(block.node.heTitle).font(settings.hebrewFont.font(size: 17))
                            }
                            .fontWeight(active ? .semibold : .regular)
                            .foregroundStyle(active ? Color.brand : .primary)
                        }
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .id(block.id)
                    }
                } header: {
                    SectionHeading(title: "Contents", hebrew: "תוכן")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 6, for: .scrollContent)
        .softScrollEdges()
    }

    // MARK: - Pieces

    private var noEnglishNotice: some View {
        Label("Sefaria has no English translation for Nusach Ari, so this siddur is shown in Hebrew.", systemImage: "info.circle")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: .rect(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var loadingPill: some View {
        if !blocks.isEmpty && loadedCount < blocks.count && blocks.contains(where: { if case .loading = $0.state { true } else { false } }) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading \(loadedCount + 1) of \(blocks.count)")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var attribution: some View {
        VStack(spacing: 4) {
            Text("Text courtesy of Sefaria")
            if let first = blocks.lazy.compactMap({ block -> PrayerLeafText? in
                if case .loaded(let t) = block.state { return t } else { return nil }
            }).first {
                if let en = first.englishVersionTitle, nusach.hasEnglish { Text(en) }
                if let he = first.hebrewVersionTitle { Text(he) }
            }
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .multilineTextAlignment(.center)
        .padding(.top, 24)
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

    private func loadAll() async {
        let leaves = node.leaves
        blocks = leaves.map { PrayerBlock(node: $0, state: .loading) }
        await withTaskGroup(of: (Int, PrayerBlock.State).self) { group in
            for (index, leaf) in leaves.enumerated() {
                group.addTask {
                    do {
                        let text = try await TextRepository.shared.text(for: leaf.ref)
                        return (index, .loaded(text))
                    } catch {
                        return (index, .failed(error.localizedDescription))
                    }
                }
            }
            for await (index, state) in group {
                guard blocks.indices.contains(index) else { continue }
                withAnimation(.easeOut(duration: 0.2)) { blocks[index].state = state }
            }
        }
    }

    private func load(block: PrayerBlock) async {
        guard let index = blocks.firstIndex(where: { $0.id == block.id }) else { return }
        blocks[index].state = .loading
        do {
            let text = try await TextRepository.shared.text(for: block.node.ref)
            blocks[index].state = .loaded(text)
        } catch {
            blocks[index].state = .failed(error.localizedDescription)
        }
    }
}

private struct Typesetting: Equatable {
    var scale: Double
    var lineSpacing: Double
    var hebrewFont: String
    var englishFont: String
    var vowels: Bool
    var cantillation: Bool
    var mode: LanguageMode
    var layout: BilingualLayout
}

/// Programmatic scrolls jump: an animated scroll across unmeasured prayers would run
/// on estimated heights.
@MainActor private func withoutAnimation(_ body: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, body)
}

/// Snapshot driver hooks; compile to nothing in Release.
private struct SnapshotHooks: ViewModifier {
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
