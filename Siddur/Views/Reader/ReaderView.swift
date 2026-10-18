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

    @State private var blocks: [PrayerBlock] = []
    @State private var showTypography = false
    @State private var pinchBase: Double?
    @State private var scrollTarget: String?
    @State private var selectedParagraph: String?

    /// Margin at the outer edges of a page and on either side of the crease.
    private let pageInset: CGFloat = 20

    private var loadedCount: Int {
        blocks.filter { if case .loaded = $0.state { true } else { false } }.count
    }

    private var mode: LanguageMode { nusach.hasEnglish ? settings.languageMode(open: device.isOpen) : .hebrew }

    var body: some View {
        @Bindable var settings = settings
        GeometryReader { proxy in
            let arrangement = ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, hinge: device.hinge, inset: pageInset)
            layout(arrangement, size: proxy.size)
                .animation(.snappy(duration: 0.3), value: arrangement)
        }
        .background(Backdrop(style: .reader))
        .simultaneousGesture(pinchToZoom)
        .navigationTitle(node.title)
        .navigationSubtitle(node.heTitle)
        .inlineTitle()
        .hidesTabBar()
        .prefersToolbarItemsInVerticalBar()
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
                            Button(block.node.title) { scrollTarget = block.id }
                        }
                    } label: {
                        Label("Jump to", systemImage: "list.bullet")
                    }
                }
                Button {
                    library.toggleBookmark(node, in: nusach)
                } label: {
                    Label("Bookmark", systemImage: library.isBookmarked(node, in: nusach) ? "bookmark.fill" : "bookmark")
                }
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
        .modifier(SnapshotHooks(showTypography: $showTypography, selection: $selectedParagraph))
        .onAppear { library.markRead(node, in: nusach) }
    }

    // MARK: - Arrangements

    @ViewBuilder
    private func layout(_ arrangement: ReadingArrangement, size: CGSize) -> some View {
        switch arrangement {
        case .page:
            page(width: min(size.width, 800) - 2 * pageInset, spread: nil, maxWidth: 760)
        case .spread(let pages):
            if mode == .bilingual {
                page(width: size.width - 2 * pageInset, spread: pages, maxWidth: nil)
            } else {
                // Hebrew reads on the right-hand page, English on the left; the other page holds the contents.
                let textWidth = mode == .hebrew ? pages.right : pages.left
                HStack(spacing: pages.gutter - 2 * pageInset) {
                    if mode == .hebrew {
                        facingPage.frame(width: pages.left + 2 * pageInset)
                        page(width: textWidth, spread: nil, maxWidth: nil).frame(width: pages.right + 2 * pageInset)
                    } else {
                        page(width: textWidth, spread: nil, maxWidth: nil).frame(width: pages.left + 2 * pageInset)
                        facingPage.frame(width: pages.right + 2 * pageInset)
                    }
                }
            }
        case .tabletop(let top, let gap):
            VStack(spacing: gap) {
                page(width: min(size.width, 800) - 2 * pageInset, spread: nil, maxWidth: 760)
                    .frame(height: top)
                facingPage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// The continuous scroll of prayers, `width` being the width the rows may use.
    private func page(width: CGFloat, spread: SpreadPages?, maxWidth: CGFloat?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 28) {
                    if !nusach.hasEnglish && settings.languageMode(open: device.isOpen) != .hebrew {
                        noEnglishNotice
                    }
                    ForEach(blocks) { block in
                        PrayerBlockView(block: block, nusach: nusach, selection: $selectedParagraph) { Task { await load(block: block) } }
                            .id(block.id)
                    }
                    attribution
                }
                .frame(maxWidth: maxWidth ?? .infinity)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, pageInset)
                .padding(.top, 8)
                .padding(.bottom, 40)
                .environment(\.readerWidth, width)
                .environment(\.readerSpread, spread)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(target, anchor: .top) }
                scrollTarget = nil
            }
        }
    }

    /// The page opposite the text on an open Duo, or the flat half on a table:
    /// the contents of this section, and the reading controls within thumb's reach.
    private var facingPage: some View {
        @Bindable var settings = settings
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(node.title).font(.title2.weight(.semibold))
                    Text(node.heTitle).font(settings.hebrewFont.font(size: 20)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                if nusach.hasEnglish {
                    LanguageModePicker(mode: settings.languageModeBinding(open: device.isOpen))
                }
                SurfaceCard(padding: 14, cornerRadius: 20) {
                    HStack(spacing: 14) {
                        Button { settings.decreaseFont() } label: {
                            Text("A").font(.system(size: 15, weight: .semibold, design: .serif)).frame(width: 28, height: 28)
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Smaller text")
                        Slider(value: $settings.fontScale, in: ReadingSettings.fontScaleRange, step: 0.05).accessibilityLabel("Text size")
                        Button { settings.increaseFont() } label: {
                            Text("A").font(.system(size: 24, weight: .semibold, design: .serif)).frame(width: 28, height: 28)
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Larger text")
                    }
                }
                if blocks.count > 1 {
                    SectionHeading(title: "Contents", hebrew: "תוכן")
                    VStack(spacing: 8) {
                        ForEach(blocks) { block in
                            Button { scrollTarget = block.id } label: {
                                HStack {
                                    Text(block.node.title).font(.body.weight(.medium))
                                    Spacer()
                                    Text(block.node.heTitle).font(settings.hebrewFont.font(size: 17)).foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .background(.thinMaterial, in: .rect(cornerRadius: 14, style: .continuous))
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, pageInset)
            .padding(.vertical, 12)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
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
