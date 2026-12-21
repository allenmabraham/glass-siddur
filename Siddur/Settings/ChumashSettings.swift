import CoreLocation
import Foundation
import Observation

/// How Rashi appears beside each pasuk.
enum RashiDisplay: String, CaseIterable, Codable, Identifiable, Sendable {
    case off, collapsed, inline
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .collapsed: "Tap"
        case .inline: "Inline"
        }
    }
}

/// Chumash reading preferences. Language, fonts, nikud and ta'amim come from `ReadingSettings`.
@MainActor
@Observable
final class ChumashSettings {
    static let shared = ChumashSettings()

    var mode: ShnayimMikraMode { didSet { save("chumash.mode", mode.rawValue) } }
    var rashi: RashiDisplay { didSet { save("chumash.rashi", rashi.rawValue) } }
    /// Whether Chumash study shows Onkelos under each pasuk (Shnayim Mikra always does).
    var studyShowsOnkelos: Bool { didSet { save("chumash.studyShowsOnkelos", studyShowsOnkelos) } }
    /// Read the weekly parsha on the Israel schedule rather than the Diaspora's.
    var israelSchedule: Bool { didSet { save("chumash.israelSchedule", israelSchedule) } }
    /// Title parshiyot and sefarim in English ("Vayechi", "Genesis") rather than Hebrew.
    var englishNames: Bool { didSet { save("chumash.englishNames", englishNames) } }
    /// Set Rashi's Hebrew in Rashi script, as a printed Chumash does, rather than the Hebrew typeface.
    var rashiScript: Bool { didSet { save("chumash.rashiScript", rashiScript) } }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = ShnayimMikraMode(rawValue: defaults.string(forKey: "chumash.mode") ?? "") ?? .verse
        rashi = RashiDisplay(rawValue: defaults.string(forKey: "chumash.rashi") ?? "") ?? .collapsed
        studyShowsOnkelos = defaults.object(forKey: "chumash.studyShowsOnkelos") as? Bool ?? true
        israelSchedule = defaults.object(forKey: "chumash.israelSchedule") as? Bool ?? false
        englishNames = defaults.object(forKey: "chumash.englishNames") as? Bool ?? false
        rashiScript = defaults.object(forKey: "chumash.rashiScript") as? Bool ?? false
    }

    var calendar: ParshaCalendar { ParshaCalendar(israel: israelSchedule) }

    // MARK: - Names

    func name(of parsha: Parsha) -> String { englishNames ? parsha.title : parsha.heTitle }

    /// A week's parshiyot, joined as a luach prints them: "ויקהל־פקודי", "Vayakhel–Pekudei".
    func name(ofParshiyot numbers: [Int]) -> String {
        numbers.compactMap(ChumashLibrary.parsha).map(name(of:)).joined(separator: englishNames ? "–" : "־")
    }

    func name(ofBook book: Int) -> String {
        guard let info = ChumashLibrary.books[safe: book] else { return "" }
        return englishNames ? info.title : info.heTitle
    }

    /// "ויחי" or "Vayechi"; "בראשית פרק לב" or "Genesis 32".
    func title(of passage: ChumashPassage) -> String {
        switch passage {
        case .parsha(let number): ChumashLibrary.parsha(number).map(name(of:)) ?? ""
        case .chapter: englishNames ? passage.title : passage.heTitle
        }
    }

    func name(ofAliyah aliyah: Int) -> String { englishNames ? Aliyah.englishName(aliyah) : Aliyah.hebrewName(aliyah) }

    /// This week's reading. The Hebrew day turns at sunset: the local sunset when the
    /// reader has allowed location, as on the Today screen, or an approximate one otherwise.
    func currentWeek(now: Date = .now, location: CLLocationCoordinate2D? = ChumashSettings.clockLocation) -> ParshaCalendar.Week {
        calendar.week(containing: JewishClock(now: now, location: location).moment().hebrewDay)
    }

    /// The location the app's clock uses: the device's, when the reader allows it.
    static var clockLocation: CLLocationCoordinate2D? {
        ReadingSettings.shared.useLocation ? LocationService.shared.coordinate : nil
    }

    private func save(_ key: String, _ value: Any) { defaults.set(value, forKey: key) }
}

/// Which aliyot of which parshiyot have been read twice with Targum, per reading cycle
/// (the Hebrew year that begins with Bereshit), and where reading last stopped.
@MainActor
@Observable
final class ShnayimMikraProgress {
    static let shared = ShnayimMikraProgress()

    /// Where to pick up again: a passage and the aliyah anchor last in view.
    struct Place: Codable, Hashable, Sendable {
        let passage: ChumashPassage
        let anchor: String?
    }

    /// "cycleYear.parsha" → read aliyot (0–6).
    private(set) var completed: [String: Set<Int>]
    private(set) var lastPlace: Place?

    private let defaults: UserDefaults
    private static let completedKey = "shnayimMikra.completed"
    private static let placeKey = "shnayimMikra.lastPlace"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = (defaults.data(forKey: Self.completedKey)).flatMap { try? JSONDecoder().decode([String: [Int]].self, from: $0) } ?? [:]
        completed = stored.mapValues(Set.init)
        lastPlace = defaults.data(forKey: Self.placeKey).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }

    private static func key(_ parsha: Int, _ cycle: Int) -> String { "\(cycle).\(parsha)" }

    func isComplete(parsha: Int, aliyah: Int, cycle: Int) -> Bool {
        completed[Self.key(parsha, cycle)]?.contains(aliyah) ?? false
    }

    func completedCount(parsha: Int, cycle: Int) -> Int { completed[Self.key(parsha, cycle)]?.count ?? 0 }

    func isComplete(parsha: Int, cycle: Int) -> Bool { completedCount(parsha: parsha, cycle: cycle) >= 7 }

    /// Read aliyot over the aliyot of `parshiyot` (a week may have two).
    func fraction(of parshiyot: [Int], cycle: Int) -> Double {
        guard !parshiyot.isEmpty else { return 0 }
        let done = parshiyot.reduce(0) { $0 + completedCount(parsha: $1, cycle: cycle) }
        return Double(done) / Double(parshiyot.count * 7)
    }

    /// The first unread aliyah across a week's parshiyot, or nil when all are read.
    func nextUnread(in parshiyot: [Int], cycle: Int) -> (parsha: Int, aliyah: Int)? {
        for parsha in parshiyot {
            if let aliyah = (0..<7).first(where: { !isComplete(parsha: parsha, aliyah: $0, cycle: cycle) }) {
                return (parsha, aliyah)
            }
        }
        return nil
    }

    func setComplete(_ done: Bool, parsha: Int, aliyah: Int, cycle: Int) {
        let key = Self.key(parsha, cycle)
        var set = completed[key] ?? []
        if done { set.insert(aliyah) } else { set.remove(aliyah) }
        completed[key] = set.isEmpty ? nil : set
        persist(keepingFrom: cycle - 1)
    }

    func toggle(parsha: Int, aliyah: Int, cycle: Int) {
        setComplete(!isComplete(parsha: parsha, aliyah: aliyah, cycle: cycle), parsha: parsha, aliyah: aliyah, cycle: cycle)
    }

    /// Marks (or clears) every segment at once, e.g. at the end of a whole-parsha reading.
    /// Only whole aliyot count: a perek that ends mid-aliyah leaves that aliyah as it was.
    func setComplete(_ done: Bool, segments: [ReadingSegment], cycle: Int) {
        for segment in segments where segment.isWholeAliyah {
            let key = Self.key(segment.parsha, cycle)
            var set = completed[key] ?? []
            if done { set.insert(segment.aliyah) } else { set.remove(segment.aliyah) }
            completed[key] = set.isEmpty ? nil : set
        }
        persist(keepingFrom: cycle - 1)
    }

    /// Where reading last stopped, unless that is this week's reading itself, which the
    /// weekly card already continues. Either parsha of a joined week counts as this week's.
    func resumePlace(besides week: ParshaCalendar.Week) -> Place? {
        guard let lastPlace else { return nil }
        if case .parsha(let number) = lastPlace.passage, week.parshiyot.contains(number) { return nil }
        return lastPlace
    }

    func remember(_ place: Place) {
        guard place != lastPlace else { return }
        lastPlace = place
        if let data = try? JSONEncoder().encode(place) { defaults.set(data, forKey: Self.placeKey) }
    }

    /// Only the current and previous cycles are kept; older weeks no longer matter.
    private func persist(keepingFrom oldestCycle: Int) {
        completed = completed.filter { key, _ in (Int(key.split(separator: ".").first ?? "") ?? 0) >= oldestCycle }
        if let data = try? JSONEncoder().encode(completed.mapValues { $0.sorted() }) {
            defaults.set(data, forKey: Self.completedKey)
        }
    }
}
