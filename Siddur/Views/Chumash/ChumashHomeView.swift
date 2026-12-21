import SwiftUI

/// The Chumash tab: this week's parsha for Shnayim Mikra, where reading stopped,
/// and the Five Books by parsha.
struct ChumashHomeView: View {
    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(ShnayimMikraProgress.self) private var progress
    @Environment(LocationService.self) private var location
    @Environment(\.layoutDirection) private var direction
    @State private var showSettings = false

    private let pageInset: CGFloat = 18

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let week = chumash.currentWeek(now: context.date, location: settings.useLocation ? location.coordinate : nil)
            GeometryReader { proxy in
                switch ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: pageInset) {
                case .spread(let pages):
                    HStack(spacing: pages.gutter - 2 * pageInset) {
                        overview(week, includeBooks: false)
                            .frame(width: pages.left + 2 * pageInset)
                            .environment(\.layoutDirection, direction)
                        bookIndex(week)
                            .frame(width: pages.right + 2 * pageInset)
                            .environment(\.layoutDirection, direction)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                case .tabletop(let top, let gap):
                    VStack(spacing: gap) {
                        tabletopWeek(week).frame(height: top)
                        tabletopBooks(week)
                    }
                case .page:
                    overview(week, includeBooks: true)
                }
            }
            .navigationSubtitle(subtitle(week))
        }
        .softScrollEdges()
        .background(Backdrop(style: .home))
        .navigationTitle("Chumash")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private func subtitle(_ week: ParshaCalendar.Week) -> String {
        // Isolated, so a Hebrew name doesn't turn the whole line right-to-left.
        "\u{2068}\(chumash.name(ofParshiyot: week.parshiyot))\u{2069} · " + (chumash.israelSchedule ? "Israel" : "Diaspora")
    }

    private func overview(_ week: ParshaCalendar.Week, includeBooks: Bool) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                WeeklyParshaCard(week: week)
                continueCard(week)
                structureCard
                if includeBooks {
                    ForEach(ChumashLibrary.books.indices, id: \.self) { book in
                        BookCard(book: book, week: week)
                    }
                }
                ChumashAttribution()
            }
            .padding(.horizontal, pageInset)
            .padding(.top, 6)
            .padding(.bottom, 32)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
    }

    /// The upper half on a table: this week, with where reading stopped beside it.
    private func tabletopWeek(_ week: ParshaCalendar.Week) -> some View {
        ScrollView {
            Group {
                if progress.resumePlace(besides: week) != nil {
                    HStack(alignment: .top, spacing: 14) {
                        WeeklyParshaCard(week: week, compact: true).frame(maxWidth: .infinity)
                        continueCard(week).frame(maxWidth: .infinity)
                    }
                } else {
                    WeeklyParshaCard(week: week)
                }
            }
            .padding(.horizontal, pageInset)
            .padding(.vertical, 6)
        }
    }

    private func tabletopBooks(_ week: ParshaCalendar.Week) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                structureCard
                ForEach(ChumashLibrary.books.indices, id: \.self) { book in
                    BookCard(book: book, week: week)
                }
                ChumashAttribution()
            }
            .padding(.horizontal, pageInset)
            .padding(.top, 6)
            .padding(.bottom, 32)
        }
    }

    /// Picks up a passage opened outside this week's parsha, e.g. a perek or another week.
    @ViewBuilder private func continueCard(_ week: ParshaCalendar.Week) -> some View {
        if let place = progress.resumePlace(besides: week) {
            NavigationLink(value: Route.chumash(place.passage, focus: place.anchor)) {
                SurfaceCard(padding: 16, cornerRadius: 22) {
                    HStack(spacing: 14) {
                        Image(systemName: "bookmark.fill")
                            .font(.title2)
                            .foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Continue").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                            if chumash.englishNames {
                                Text(place.passage.title).font(.headline)
                            } else {
                                Text(place.passage.heTitle)
                                    .font(settings.hebrewFont.font(size: 19).weight(.semibold))
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        if chumash.englishNames {
                            Text(place.passage.heTitle)
                                .font(settings.hebrewFont.font(size: 18))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// The reading structure, chosen here once and changeable inside the reader.
    private var structureCard: some View {
        @Bindable var chumash = chumash
        return SurfaceCard(padding: 16, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Reading structure").font(.headline)
                    Spacer()
                    Text("סדר הקריאה").font(settings.hebrewFont.font(size: 17)).foregroundStyle(.secondary)
                }
                ModeGrid(mode: $chumash.mode)
            }
        }
    }

    private func bookIndex(_ week: ParshaCalendar.Week) -> some View {
        List {
            ForEach(ChumashLibrary.books.indices, id: \.self) { book in
                Section {
                    ForEach(ChumashLibrary.parshiyot(inBook: book)) { parsha in
                        NavigationLink(value: Route.parsha(parsha.number)) {
                            ParshaRow(parsha: parsha, cycle: week.cycleYear, isThisWeek: week.parshiyot.contains(parsha.number))
                        }
                        .listRowBackground(Color.brand.opacity(week.parshiyot.contains(parsha.number) ? 0.14 : 0).background(.thinMaterial))
                    }
                    NavigationLink(value: Route.chumashBook(book)) {
                        Label("Perakim", systemImage: "square.grid.3x3")
                            .foregroundStyle(Color.brand)
                    }
                } header: {
                    BookHeading(book: book)
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 6, for: .scrollContent)
        .scrollContentBackground(.hidden)
    }
}

/// The four reading structures as selectable tiles.
struct ModeGrid: View {
    @Binding var mode: ShnayimMikraMode
    @Environment(ReadingSettings.self) private var settings

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 10)], spacing: 10) {
            ForEach(ShnayimMikraMode.allCases) { option in
                let selected = option == mode
                Button { withAnimation(.snappy) { mode = option } } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: option.symbol)
                                .symbolRenderingMode(.hierarchical)
                            Spacer()
                            Text(option.heTitle).font(settings.hebrewFont.font(size: 15))
                        }
                        Text(option.title).font(.subheadline.weight(.semibold))
                        Text(option.summary)
                            .font(.caption)
                            .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(selected ? AnyShapeStyle(Color.brand.gradient) : AnyShapeStyle(Color.primary.opacity(0.05)))
                    }
                    .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// One parsha in a list: progress, English name and range, Hebrew name.
struct ParshaRow: View {
    let parsha: Parsha
    let cycle: Int
    var isThisWeek = false
    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(ShnayimMikraProgress.self) private var progress

    var body: some View {
        HStack(spacing: 12) {
            ProgressRing(fraction: Double(progress.completedCount(parsha: parsha.number, cycle: cycle)) / 7, lineWidth: 3)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if chumash.englishNames {
                        Text(parsha.title)
                    } else {
                        Text(parsha.heTitle).font(settings.hebrewFont.font(size: 20))
                    }
                    if isThisWeek {
                        Text("This week")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.brand.opacity(0.16), in: .capsule)
                            .foregroundStyle(Color.brand)
                    }
                }
                Text(parsha.range.description).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if chumash.englishNames {
                Text(parsha.heTitle)
                    .font(settings.hebrewFont.font(size: 19))
                    .foregroundStyle(.secondary)
            }
        }
        .fontWeight(isThisWeek ? .semibold : .regular)
    }
}

/// A book with its parshiyot as chips, for the single-page layout.
private struct BookCard: View {
    let book: Int
    let week: ParshaCalendar.Week
    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(ShnayimMikraProgress.self) private var progress

    var body: some View {
        let info = ChumashLibrary.books[book]
        SurfaceCard(padding: 16, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink(value: Route.chumashBook(book)) {
                    HStack(alignment: .firstTextBaseline) {
                        if chumash.englishNames {
                            Text(info.title).font(.system(.title3, design: .serif, weight: .semibold))
                            Spacer()
                            Text(info.heTitle).font(settings.hebrewFont.font(size: 22))
                        } else {
                            Text(info.heTitle).font(settings.hebrewFont.font(size: 24).weight(.semibold))
                            Spacer()
                        }
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the parshiyot and perakim of \(info.title)")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                    ForEach(ChumashLibrary.parshiyot(inBook: book)) { parsha in
                        chip(parsha)
                    }
                }
            }
        }
    }

    private func chip(_ parsha: Parsha) -> some View {
        let current = week.parshiyot.contains(parsha.number)
        let done = progress.isComplete(parsha: parsha.number, cycle: week.cycleYear)
        return NavigationLink(value: Route.parsha(parsha.number)) {
            VStack(spacing: 2) {
                Text(parsha.heTitle)
                    .font(settings.hebrewFont.font(size: 17))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if chumash.englishNames {
                    Text(parsha.title)
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(current ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .foregroundStyle(current ? Color.white : Color.primary)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(current ? AnyShapeStyle(Color.brand.gradient) : AnyShapeStyle(Color.primary.opacity(0.05)))
            }
            .overlay(alignment: .topTrailing) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(current ? Color.white : Color.brand)
                        .padding(4)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(parsha.title), \(parsha.range.description)")
        .accessibilityValue(done ? "Read" : current ? "This week" : "")
    }
}

/// A sefer's section heading: its Hebrew name, or English with the Hebrew beside it.
struct BookHeading: View {
    let book: Int
    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash

    var body: some View {
        let info = ChumashLibrary.books[book]
        if chumash.englishNames {
            SectionHeading(title: info.title, hebrew: info.heTitle)
        } else {
            Text(info.heTitle)
                .font(settings.hebrewFont.font(size: 22).weight(.semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }
}

/// Credits for the bundled texts, as their licenses ask.
struct ChumashAttribution: View {
    var body: some View {
        Text("Texts from Sefaria · Mikra: Miqra according to the Masorah (CC BY-SA) · Onkelos, Rashi and English: Metsudah Publications (CC BY, CC BY-NC)")
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(.top, 8)
    }
}
