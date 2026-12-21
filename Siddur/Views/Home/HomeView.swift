import SwiftUI

/// Front screen: what to daven now, quick language/nusach switches, and the services.
struct HomeView: View {
    @Environment(ReadingSettings.self) private var settings
    @Environment(UserLibrary.self) private var library
    @Environment(LocationService.self) private var location
    @Environment(ChumashSettings.self) private var chumash
    @State private var showSettings = false

    @Environment(DeviceContext.self) private var device
    @Environment(\.layoutDirection) private var direction

    /// Margin at the outer edges and on either side of the crease when the Duo is open.
    private let pageInset: CGFloat = 18

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let moment = JewishClock(now: context.date, location: settings.useLocation ? location.coordinate : nil).moment()
            GeometryReader { proxy in
                let arrangement = ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: pageInset)
                switch arrangement {
                case .spread(let pages):
                    // Scroll the service index without losing the current prayer.
                    HStack(spacing: pages.gutter - 2 * pageInset) {
                        today(moment, includeServices: false)
                            .frame(width: pages.left + 2 * pageInset)
                            .environment(\.layoutDirection, direction)
                        serviceIndex(moment)
                            .frame(width: pages.right + 2 * pageInset)
                            .environment(\.layoutDirection, direction)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                case .tabletop(let top, let gap):
                    VStack(spacing: gap) {
                        tabletopToday(moment).frame(height: top)
                        tabletopServices(moment)
                    }
                case .page:
                    today(moment, includeServices: true)
                }
            }
            .navigationSubtitle("\(moment.weekdayName) · \(moment.hebrewDateEnglish)")
        }
        .softScrollEdges()
        .background(Backdrop(style: .home))
        .navigationTitle("Siddur")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
        }
        .sheet(isPresented: $showSettings) {
            // Explicit detents: on iPhone Duo (iOS 27.1 beta) a sheet with the default
            // configuration draws a blank close disc in the vertical bar; this form doesn't.
            SettingsView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onAppear { if settings.useLocation { location.requestIfNeeded() } }
        .modifier(HomeSnapshotHooks(showSettings: $showSettings))
    }

    private func today(_ moment: JewishClock.Moment, includeServices: Bool) -> some View {
        @Bindable var settings = settings
        return ScrollView {
            VStack(spacing: 18) {
                NowCard(moment: moment, nusach: settings.nusach)
                WeeklyParshaCard(week: chumash.calendar.week(containing: moment.hebrewDay), compact: true)
                VStack(spacing: 12) {
                    if settings.nusach.hasEnglish {
                        LanguageModePicker(mode: settings.languageModeBinding(open: device.isOpen))
                    }
                    NusachPicker(nusach: $settings.nusach)
                }
                continueCardIfAny
                if includeServices { servicesGrid(moment: moment) }
                browseAll
                footer
            }
            .padding(.horizontal, pageInset)
            .padding(.top, 6)
            .padding(.bottom, 32)
        }
    }

    /// The upper half on a table: the cards side by side, so neither is cut off at the fold.
    private func tabletopToday(_ moment: JewishClock.Moment) -> some View {
        @Bindable var settings = settings
        return ScrollView {
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    NowCard(moment: moment, nusach: settings.nusach)
                        .frame(maxWidth: .infinity)
                    WeeklyParshaCard(week: chumash.calendar.week(containing: moment.hebrewDay), compact: true)
                        .frame(maxWidth: .infinity)
                }
                HStack(spacing: 12) {
                    if settings.nusach.hasEnglish {
                        LanguageModePicker(mode: settings.languageModeBinding(open: device.isOpen))
                    }
                    NusachPicker(nusach: $settings.nusach)
                }
            }
            .padding(.horizontal, pageInset)
            .padding(.vertical, 6)
        }
    }

    private func tabletopServices(_ moment: JewishClock.Moment) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                continueCardIfAny
                servicesGrid(moment: moment)
                browseAll
                footer
            }
            .padding(.horizontal, pageInset)
            .padding(.top, 6)
            .padding(.bottom, 32)
        }
    }

    private func serviceIndex(_ moment: JewishClock.Moment) -> some View {
        List {
            Section {
                serviceRows([.shacharit, .mincha, .maariv, .bedtimeShema], current: moment.slot)
            } header: {
                SectionHeading(title: "Daily", hebrew: "חול")
            }
            if settings.nusach.hasShabbat {
                Section {
                    serviceRows([.kabbalatShabbat, .shabbatMaariv, .shabbatShacharit, .shabbatMusaf, .shabbatMincha, .havdalah], current: moment.slot)
                } header: {
                    SectionHeading(title: "Shabbat", hebrew: "שבת")
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 6, for: .scrollContent)
        .scrollContentBackground(.hidden)
    }

    private func serviceRows(_ slots: [ServiceSlot], current: ServiceSlot) -> some View {
        ForEach(slots) { slot in
            if let node = SiddurLibrary.node(for: slot, in: settings.nusach) {
                NavigationLink(value: Route.reader(settings.nusach, node.id)) {
                    HStack(spacing: 12) {
                        Image(systemName: slot.symbol)
                            .foregroundStyle(Color.brand)
                            .frame(width: 24)
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                Text(slot.title)
                                Spacer()
                                Text(slot.hebrewTitle).foregroundStyle(.secondary)
                            }
                            VStack(alignment: .leading) {
                                Text(slot.title)
                                Text(slot.hebrewTitle).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .fontWeight(slot == current ? .semibold : .regular)
                }
                .listRowBackground(Color.brand.opacity(slot == current ? 0.16 : 0).background(.thinMaterial))
            }
        }
    }

    @ViewBuilder private var continueCardIfAny: some View {
        if let last = library.lastRead, last.nusach == settings.nusach,
           let node = SiddurLibrary.root(for: last.nusach).node(withID: last.nodeID) {
            continueCard(node: node, nusach: last.nusach)
        }
    }

    private func continueCard(node: SiddurNode, nusach: Nusach) -> some View {
        NavigationLink(value: Route.reader(nusach, node.id)) {
            SurfaceCard(padding: 16, cornerRadius: 22) {
                HStack(spacing: 14) {
                    Image(systemName: "book.pages")
                        .font(.title2)
                        .foregroundStyle(Color.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Continue").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                        Text(node.title).font(.headline)
                    }
                    Spacer()
                    Text(node.heTitle).font(.body).foregroundStyle(.secondary)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func servicesGrid(moment: JewishClock.Moment) -> some View {
        let nusach = settings.nusach
        let slots: [ServiceSlot] = nusach.hasShabbat
            ? [.shacharit, .mincha, .maariv, .kabbalatShabbat, .shabbatShacharit, .shabbatMusaf, .shabbatMincha, .havdalah, .bedtimeShema]
            : [.shacharit, .mincha, .maariv, .bedtimeShema]
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "Services", hebrew: "תפילות")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(slots) { slot in
                    if let node = SiddurLibrary.node(for: slot, in: nusach) {
                        NavigationLink(value: Route.reader(nusach, node.id)) {
                            ServiceTile(slot: slot, node: node, highlighted: slot == moment.slot)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var browseAll: some View {
        NavigationLink(value: Route.section(settings.nusach, "root")) {
            SurfaceCard(padding: 16, cornerRadius: 22) {
                HStack {
                    Label("Browse the whole siddur", systemImage: "books.vertical")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        Text("Texts from Sefaria · Translation based on the Metsudah Siddur")
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(.top, 8)
    }
}

/// The hero: the service for this moment, with the Hebrew date.
struct NowCard: View {
    let moment: JewishClock.Moment
    let nusach: Nusach
    @Environment(ReadingSettings.self) private var settings

    private var node: SiddurNode? { SiddurLibrary.node(for: moment.slot, in: nusach) }

    private var evening: Bool {
        [.maariv, .shabbatMaariv, .bedtimeShema, .havdalah].contains(moment.slot)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(dayLabel)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1)
                Spacer()
                Text(moment.hebrewDateHebrew).font(settings.hebrewFont.font(size: 19))
            }
            .foregroundStyle(.white.opacity(0.88))
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(moment.slot.title)
                        .font(.system(.largeTitle, design: .serif, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(moment.slot.hebrewTitle)
                        .font(settings.hebrewFont.font(size: 24))
                }
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Image(systemName: evening ? "moon.stars.fill" : "sun.max.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(.white, .yellow)
                    .shadow(color: .yellow.opacity(0.65), radius: 15)
                    .padding(.trailing, 12)
                    .accessibilityHidden(true)
            }
            if moment.isRoshChodesh {
                Label("Rosh Chodesh", systemImage: "moon.circle.fill").font(.subheadline)
            }
            HStack {
                if let node {
                    NavigationLink(value: Route.reader(nusach, node.id)) {
                        Label("Begin", systemImage: "book.fill")
                            .font(.headline)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.white)
                    .foregroundStyle(Color(red: 0.09, green: 0.13, blue: 0.32))
                    .controlSize(.large)
                    .accessibilityLabel("Begin \(moment.slot.title)")
                }
                if let sunset = moment.sunset {
                    Label(sunset.formatted(date: .omitted, time: .shortened), systemImage: "sunset.fill")
                        .font(.caption.weight(.medium))
                        .padding(8)
                        .background(.black.opacity(0.35), in: .capsule)
                }
            }
        }
        .padding(20)
        .foregroundStyle(.white)
        .background { PrayerSky(evening: evening) }
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
    }

    private var dayLabel: String {
        switch moment.dayType {
        case .weekday: moment.weekdayName
        case .erevShabbat: "Erev Shabbat"
        case .shabbat: "Shabbat Kodesh"
        case .motzaeiShabbat: "Motza'ei Shabbat"
        }
    }
}

struct ServiceTile: View {
    let slot: ServiceSlot
    let node: SiddurNode
    let highlighted: Bool
    @Environment(ReadingSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: slot.symbol)
                    .font(.title3)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(highlighted ? Color.white : Color.brand)
                Spacer()
                Text(slot.hebrewTitle)
                    .font(settings.hebrewFont.font(size: 17))
                    .foregroundStyle(highlighted ? Color.white.opacity(0.9) : Color.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.title).font(.headline)
                Text("\(node.leafCount) \(node.leafCount == 1 ? "prayer" : "prayers")")
                    .font(.caption)
                    .foregroundStyle(highlighted ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
        .foregroundStyle(highlighted ? Color.white : Color.primary)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.brand.gradient)
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.thinMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.35), lineWidth: 0.6)
                .blendMode(.plusLighter)
        }
        .shadow(color: .black.opacity(highlighted ? 0.18 : 0.06), radius: 16, y: 8)
    }
}

/// Snapshot driver hooks; compile to nothing in Release.
private struct HomeSnapshotHooks: ViewModifier {
    @Binding var showSettings: Bool
    func body(content: Content) -> some View {
        #if DEBUG
        content.onChange(of: SnapshotDriver.shared.showSettings) { _, show in showSettings = show }
        #else
        content
        #endif
    }
}

