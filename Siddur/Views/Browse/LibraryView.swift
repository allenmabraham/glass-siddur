import SwiftUI

/// The Library tab: the full table of contents of the chosen nusach.
struct LibraryView: View {
    @Environment(ReadingSettings.self) private var settings
    @Environment(\.layoutDirection) private var direction
    @State private var arrangement = ReadingArrangement.page

    /// On an open Duo the picker belongs to the left page, not across the fold.
    private var pickerWidth: CGFloat? {
        if case .spread(let pages) = arrangement { return pages.left }
        return nil
    }

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 0) {
            // The picker sizes itself; the list below it says where the fold is.
            NusachPicker(nusach: $settings.nusach)
                .environment(\.layoutDirection, direction)
                .frame(width: pickerWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            SectionListView(nusach: settings.nusach, node: SiddurLibrary.root(for: settings.nusach), showsBackdrop: false)
                .onGeometryChange(for: ReadingArrangement.self) { proxy in
                    ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: 18)
                } action: { arrangement = $0 }
        }
        .background(Backdrop(style: .home))
    }
}

/// The Search tab: find any prayer by English or Hebrew title.
struct SearchView: View {
    @Environment(ReadingSettings.self) private var settings
    @Environment(\.layoutDirection) private var direction
    @State private var query = ""
    @State private var isSpread = false

    private struct Hit: Identifiable {
        let node: SiddurNode
        let trail: String
        var id: String { node.id }
    }

    private var hits: [Hit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        let root = SiddurLibrary.root(for: settings.nusach)
        var out: [Hit] = []
        func walk(_ n: SiddurNode, trail: [String]) {
            if n.id != "root", n.title.localizedCaseInsensitiveContains(q) || n.heTitle.contains(q) {
                out.append(Hit(node: n, trail: trail.joined(separator: " › ")))
            }
            for c in n.children ?? [] { walk(c, trail: n.id == "root" ? [] : trail + [n.title]) }
        }
        walk(root, trail: [])
        return Array(out.prefix(80))
    }

    var body: some View {
        let results = FoldReader { arrangement in
            switch arrangement {
            case .spread(let pages):
                VStack(spacing: 0) {
                    PageSearchField(text: $query, prompt: prompt)
                        .environment(\.layoutDirection, direction)
                        .frame(width: pages.left)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                    ScrollView {
                        SpreadColumns(items: hits, pages: pages) { hit in
                            link(to: hit)
                                .buttonStyle(.plain)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(.thinMaterial, in: .rect(cornerRadius: 18, style: .continuous))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                    }
                    .overlay { emptyState(in: arrangement) }
                }
            case .page, .tabletop:
                List(hits) { hit in
                    link(to: hit).listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay { emptyState(in: arrangement) }
                .clearOfFold(arrangement, direction: direction)
            }
        }
        .onGeometryChange(for: Bool.self) { proxy in
            if case .spread = ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: 18) { return true }
            return false
        } action: { isSpread = $0 }
        .softScrollEdges()
        .background(Backdrop(style: .home))

        Group {
            // The system search field spans the whole bar, across the fold on an open Duo.
            if isSpread {
                results
            } else {
                results.searchable(text: $query, placement: searchPlacement, prompt: prompt)
            }
        }
        .navigationTitle("Search")
        .modifier(SearchSnapshotHooks(query: $query))
    }

    private let prompt = "Prayers, psalms, blessings…"

    private func link(to hit: Hit) -> some View {
        NavigationLink(value: hit.node.isLeaf ? Route.reader(settings.nusach, hit.node.id) : Route.section(settings.nusach, hit.node.id)) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(hit.node.title)
                    Spacer()
                    Text(hit.node.heTitle).foregroundStyle(.secondary)
                }
                if !hit.trail.isEmpty {
                    Text(hit.trail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
    }

    @ViewBuilder private func emptyState(in arrangement: ReadingArrangement) -> some View {
        if hits.isEmpty {
            ContentUnavailableView(
                query.count < 2 ? "Search \(settings.nusach.displayName)" : "No matches",
                systemImage: "magnifyingglass",
                description: Text(query.count < 2 ? "Find any prayer by its English or Hebrew name." : "Try another spelling, or browse the Library.")
            )
            .clearOfFold(arrangement, direction: direction)
        }
    }

    private var searchPlacement: SearchFieldPlacement {
        #if os(iOS)
        if #available(iOS 27.0, *) {
            return .navigationBarDrawer(displayMode: .always)
        }
        #endif
        return .automatic
    }
}

/// A search field that fits on one page of an open Duo.
private struct PageSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// The Saved tab: bookmarks.
struct SavedView: View {
    @Environment(UserLibrary.self) private var library
    @Environment(ReadingSettings.self) private var settings
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        FoldReader { arrangement in
            switch arrangement {
            case .spread(let pages):
                ScrollView {
                    SpreadColumns(items: library.bookmarks, pages: pages) { bookmark in
                        link(to: bookmark)
                            .buttonStyle(.plain)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(.thinMaterial, in: .rect(cornerRadius: 18, style: .continuous))
                            .contextMenu {
                                Button("Remove", systemImage: "trash", role: .destructive) { library.remove(bookmark) }
                            }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                }
                .overlay { emptyState(in: arrangement) }
            case .page, .tabletop:
                List {
                    ForEach(library.bookmarks) { bookmark in
                        link(to: bookmark).listRowBackground(Color.clear)
                    }
                    .onDelete { offsets in
                        for i in offsets { library.remove(library.bookmarks[i]) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay { emptyState(in: arrangement) }
            }
        }
        .softScrollEdges()
        .background(Backdrop(style: .home))
        .navigationTitle("Saved")
    }

    private func link(to bookmark: Bookmark) -> some View {
        NavigationLink(value: Route.reader(bookmark.nusach, bookmark.nodeID)) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(bookmark.title)
                    Text(bookmark.nusach.displayName).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(bookmark.heTitle)
                    .font(settings.hebrewFont.font(size: 18))
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
    }

    @ViewBuilder private func emptyState(in arrangement: ReadingArrangement) -> some View {
        if library.bookmarks.isEmpty {
            ContentUnavailableView("No bookmarks yet", systemImage: "bookmark", description: Text("Tap the bookmark in any prayer to keep it here."))
                .clearOfFold(arrangement, direction: direction)
        }
    }
}

/// Snapshot driver hooks; compile to nothing in Release.
private struct SearchSnapshotHooks: ViewModifier {
    @Binding var query: String
    func body(content: Content) -> some View {
        #if DEBUG
        content
            .onAppear { query = SnapshotDriver.shared.searchQuery }
            .onChange(of: SnapshotDriver.shared.searchQuery) { _, q in query = q }
        #else
        content
        #endif
    }
}
