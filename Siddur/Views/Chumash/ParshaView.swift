import SwiftUI

/// One book: its parshiyot, and its perakim for reading by chapter.
struct ChumashBookView: View {
    let book: Int
    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(\.layoutDirection) private var direction

    private let pageInset: CGFloat = 18

    /// Where a perek tile goes: that one chapter, by itself.
    nonisolated static func route(book: Int, chapter: Int) -> Route {
        .chumash(.chapter(book: book, chapter: chapter), focus: nil)
    }

    var body: some View {
        let info = ChumashLibrary.books[safe: book]
        let week = chumash.currentWeek()
        GeometryReader { proxy in
            switch ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: pageInset) {
            case .spread(let pages):
                HStack(spacing: pages.gutter - 2 * pageInset) {
                    scroll { parshiyot(week) }
                        .frame(width: pages.left + 2 * pageInset)
                        .environment(\.layoutDirection, direction)
                    scroll { perakim(info) }
                        .frame(width: pages.right + 2 * pageInset)
                        .environment(\.layoutDirection, direction)
                }
                .environment(\.layoutDirection, .leftToRight)
            case .tabletop(let top, let gap):
                VStack(spacing: gap) {
                    scroll { perakim(info) }.frame(height: top)
                    scroll { parshiyot(week) }
                }
            case .page:
                scroll {
                    parshiyot(week)
                    perakim(info)
                }
            }
        }
        .softScrollEdges()
        .background(Backdrop(style: .home))
        .navigationTitle(chumash.name(ofBook: book))
        .navigationSubtitle(chumash.englishNames ? info?.heTitle ?? "" : "")
        .inlineTitle()
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: 18) { content() }
                .padding(.horizontal, pageInset)
                .padding(.top, 6)
                .padding(.bottom, 32)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
        }
    }

    private func parshiyot(_ week: ParshaCalendar.Week) -> some View {
        SurfaceCard(padding: 0, cornerRadius: 24) {
            VStack(spacing: 0) {
                SectionHeading(title: "Parshiyot", hebrew: "פרשיות")
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
                ForEach(ChumashLibrary.parshiyot(inBook: book)) { parsha in
                    Divider().padding(.leading, 50)
                    NavigationLink(value: Route.parsha(parsha.number)) {
                        HStack(spacing: 12) {
                            ParshaRow(parsha: parsha, cycle: week.cycleYear, isThisWeek: week.parshiyot.contains(parsha.number))
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func perakim(_ info: ChumashBookInfo?) -> some View {
        SurfaceCard(padding: 16, cornerRadius: 24) {
            VStack(spacing: 12) {
                SectionHeading(title: "Perakim", hebrew: "פרקים")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 8)], spacing: 8) {
                    ForEach(1...(info?.chapterCount ?? 1), id: \.self) { chapter in
                        NavigationLink(value: Self.route(book: book, chapter: chapter)) {
                            VStack(spacing: 0) {
                                Text(HebrewNumeral.string(chapter))
                                    .font(settings.hebrewFont.font(size: 19))
                                Text("\(chapter)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
                            .contentShape(.rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Chapter \(chapter)")
                    }
                }
            }
        }
    }
}

/// A parsha's front page: when it's read, the reading structure, and its aliyot with progress.
struct ParshaView: View {
    let parsha: Int
    @Environment(ReadingSettings.self) private var settings
    @Environment(ChumashSettings.self) private var chumash
    @Environment(ShnayimMikraProgress.self) private var progress
    @Environment(\.layoutDirection) private var direction

    private let pageInset: CGFloat = 18

    var body: some View {
        if let info = ChumashLibrary.parsha(parsha) {
            let week = chumash.currentWeek()
            GeometryReader { proxy in
                switch ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: pageInset) {
                case .spread(let pages):
                    HStack(spacing: pages.gutter - 2 * pageInset) {
                        scroll { header(info, cycle: week.cycleYear); structure }
                            .frame(width: pages.left + 2 * pageInset)
                            .environment(\.layoutDirection, direction)
                        scroll { aliyot(info, cycle: week.cycleYear) }
                            .frame(width: pages.right + 2 * pageInset)
                            .environment(\.layoutDirection, direction)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                case .tabletop(let top, let gap):
                    VStack(spacing: gap) {
                        scroll { header(info, cycle: week.cycleYear); structure }.frame(height: top)
                        scroll { aliyot(info, cycle: week.cycleYear) }
                    }
                case .page:
                    scroll {
                        header(info, cycle: week.cycleYear)
                        aliyot(info, cycle: week.cycleYear)
                        structure
                    }
                }
            }
            .softScrollEdges()
            .background(Backdrop(style: .home))
            .navigationTitle(chumash.name(of: info))
            .navigationSubtitle(info.range.description)
            .inlineTitle()
        } else {
            ContentUnavailableView("Parsha not found", systemImage: "book.closed")
        }
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: 18) { content() }
                .padding(.horizontal, pageInset)
                .padding(.top, 6)
                .padding(.bottom, 32)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
        }
    }

    private func header(_ info: Parsha, cycle: Int) -> some View {
        let done = progress.completedCount(parsha: info.number, cycle: cycle)
        let next = (0..<7).first { !progress.isComplete(parsha: info.number, aliyah: $0, cycle: cycle) }
        return VStack(spacing: 14) {
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    Rule()
                    Text(info.heading)
                        .font(settings.hebrewFont.boldFont(size: 34) ?? settings.hebrewFont.font(size: 34).bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .layoutPriority(1)
                    Rule()
                }
                if chumash.englishNames {
                    Text("PARASHAT \(info.title.uppercased())")
                        .font(.caption.weight(.semibold))
                        .tracking(2.2)
                        .foregroundStyle(.secondary)
                }
                Text("\(info.range.description) · \(info.range.hebrewDescription)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(readOn(info, cycle: cycle))
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                NavigationLink(value: Route.chumash(.parsha(info.number), focus: next.flatMap { $0 == 0 ? nil : ReadingSegment.anchor(parsha: info.number, aliyah: $0) })) {
                    Label(next == nil ? "Read again" : (done == 0 ? "Begin" : "Continue · \(chumash.name(ofAliyah: next ?? 0))"), systemImage: "book.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.brand)
                .controlSize(.large)
                ZStack {
                    ProgressRing(fraction: Double(done) / 7, lineWidth: 4)
                    if done < 7 {
                        Text("\(done)/7").font(.caption2.weight(.semibold).monospacedDigit())
                    }
                }
                .frame(width: 44, height: 44)
            }
        }
        .padding(.top, 8)
    }

    private func readOn(_ info: Parsha, cycle: Int) -> String {
        if info.number == ParshaCalendar.vezotHaberachah { return "Read on Simchat Torah" }
        guard let date = chumash.calendar.shabbat(of: info.number, cycleYear: cycle) else { return "" }
        let style = Date.FormatStyle(date: .long, time: .omitted, timeZone: TimeZone(identifier: "UTC")!)
        return "Read on Shabbat, \(date.formatted(style))" + (chumash.israelSchedule ? " in Israel" : "")
    }

    private func aliyot(_ info: Parsha, cycle: Int) -> some View {
        SurfaceCard(padding: 0, cornerRadius: 24) {
            VStack(spacing: 0) {
                HStack {
                    Text("Aliyot").font(.headline)
                    Spacer()
                    Text("עליות").font(settings.hebrewFont.font(size: 18)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
                ForEach(info.aliyot.indices, id: \.self) { index in
                    Divider().padding(.leading, 56)
                    AliyahRow(parsha: info.number, aliyah: index, range: info.aliyot[index], cycle: cycle)
                }
                if let maftir = info.maftir {
                    Divider().padding(.leading, 56)
                    NavigationLink(value: Route.chumash(.parsha(info.number), focus: "v\(maftir.start.key)")) {
                        HStack(spacing: 12) {
                            Image(systemName: "text.badge.star")
                                .foregroundStyle(Color.brand)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Maftir")
                                Text(maftir.description).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Aliyah.maftirHebrew).font(settings.hebrewFont.font(size: 19)).foregroundStyle(.secondary)
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 6)
        }
    }

    private var structure: some View {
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
}

/// An aliyah with a check to mark it read, opening the reader at its start.
struct AliyahRow: View {
    let parsha: Int
    let aliyah: Int
    let range: VerseRange
    let cycle: Int
    @Environment(ReadingSettings.self) private var settings
    @Environment(ShnayimMikraProgress.self) private var progress

    var body: some View {
        let done = progress.isComplete(parsha: parsha, aliyah: aliyah, cycle: cycle)
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { progress.toggle(parsha: parsha, aliyah: aliyah, cycle: cycle) }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? Color.brand : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Mark \(Aliyah.englishName(aliyah)) aliyah unread" : "Mark \(Aliyah.englishName(aliyah)) aliyah read")
            NavigationLink(value: Route.chumash(.parsha(parsha), focus: aliyah == 0 ? nil : ReadingSegment.anchor(parsha: parsha, aliyah: aliyah))) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Aliyah.englishName(aliyah))
                        Text(range.description).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Aliyah.hebrewName(aliyah))
                        .font(settings.hebrewFont.font(size: 19))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

/// The hairline a printed Chumash sets either side of a heading.
struct Rule: View {
    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.35))
            .frame(height: 0.7)
            .frame(maxWidth: .infinity)
    }
}
