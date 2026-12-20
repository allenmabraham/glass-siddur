import Foundation

/// Which parsha is read on a given Shabbat, for the Diaspora or Israel.
///
/// Rather than tabulating the fourteen kinds of year, the schedule is derived from
/// the fixed points every year shares (Shulchan Aruch, Orach Chaim 428:4):
///   • Bereshit on the first Shabbat after Simchat Torah;
///   • Tzav before Pesach in an ordinary year (פקדו ופסחו);
///   • Bamidbar before Shavuot (מנו ועצרו);
///   • Devarim on the Shabbat on or before 9 Av, Va'etchanan after it (צומו וצלו);
///   • Nitzavim before Rosh Hashanah (קומו ותקעו), and Vayeilech and Ha'azinu
///     on the free Shabbatot before Sukkot.
/// Between two fixed points the parshiyot fill the free Shabbatot, and when there
/// are fewer Shabbatot than parshiyot the customary pairs are joined in order of
/// preference. A Shabbat that is Yom Tov or Chol HaMoed has its festival reading
/// instead; the Diaspora keeps an eighth day of Pesach and a second day of Shavuot.
struct ParshaCalendar: Sendable {
    var israel = false

    enum Festival: String, Sendable, Hashable {
        case roshHashanah, yomKippur, sukkot, sukkotCholHamoed, sheminiAtzeret, simchatTorah
        case pesach, pesachCholHamoed, shavuot

        var title: String {
            switch self {
            case .roshHashanah: "Rosh Hashanah"
            case .yomKippur: "Yom Kippur"
            case .sukkot: "Sukkot"
            case .sukkotCholHamoed: "Shabbat Chol HaMoed Sukkot"
            case .sheminiAtzeret: "Shemini Atzeret"
            case .simchatTorah: "Simchat Torah"
            case .pesach: "Pesach"
            case .pesachCholHamoed: "Shabbat Chol HaMoed Pesach"
            case .shavuot: "Shavuot"
            }
        }

        var heTitle: String {
            switch self {
            case .roshHashanah: "ראש השנה"
            case .yomKippur: "יום כיפור"
            case .sukkot: "סוכות"
            case .sukkotCholHamoed: "שבת חול המועד סוכות"
            case .sheminiAtzeret: "שמיני עצרת"
            case .simchatTorah: "שמחת תורה"
            case .pesach: "פסח"
            case .pesachCholHamoed: "שבת חול המועד פסח"
            case .shavuot: "שבועות"
            }
        }
    }

    enum Reading: Hashable, Sendable {
        /// One parsha, or two read together.
        case parshiyot([Int])
        case festival(Festival)
    }

    /// The week a date belongs to, for Shnayim Mikra: the Shabbat that ends it, what
    /// is read on it, and which parshiyot to prepare.
    struct Week: Hashable, Sendable {
        /// Noon UTC on the Gregorian day of Shabbat.
        let shabbat: Date
        let reading: Reading
        /// The parshiyot to review this week. When a festival displaces the reading,
        /// the next parsha to be read (V'Zot HaBerachah during Sukkot).
        let parshiyot: [Int]
        /// The Hebrew year whose cycle (Bereshit to V'Zot HaBerachah) this week belongs to.
        let cycleYear: Int

        var festival: Festival? {
            if case .festival(let f) = reading { f } else { nil }
        }
    }

    static let vezotHaberachah = 53

    // MARK: - Lookups

    /// The week ending on the first Shabbat on or after `date`. `calendar` supplies the
    /// local day; pass the day after once Shabbat has gone out (JewishClock's Hebrew date).
    func week(containing date: Date, calendar: Calendar = .current) -> Week {
        let civil = calendar.dateComponents([.year, .month, .day], from: date)
        let day = Self.dayNumber(year: civil.year!, month: civil.month!, day: civil.day!)
        return week(endingOnOrAfter: day)
    }

    func week(endingOnOrAfter day: Int) -> Week {
        let shabbat = Self.saturday(onOrAfter: day)
        let cycle = cycleYear(ofShabbat: shabbat)
        let schedule = self.schedule(cycle: cycle)
        let reading = schedule[shabbat] ?? .parshiyot([])
        let parshiyot: [Int]
        switch reading {
        case .parshiyot(let list):
            parshiyot = list
        case .festival:
            let (_, month, date) = Self.hebrew(shabbat)
            if month == 1 && date > 2 {
                parshiyot = [Self.vezotHaberachah]
            } else {
                parshiyot = week(endingOnOrAfter: shabbat + 1).parshiyot
            }
        }
        return Week(shabbat: Self.date(shabbat), reading: reading, parshiyot: parshiyot, cycleYear: cycle)
    }

    /// The reading on a Shabbat (day number), or nil if `day` isn't a Saturday.
    func reading(onShabbat day: Int) -> Reading? {
        guard Self.weekday(day) == 6 else { return nil }
        return schedule(cycle: cycleYear(ofShabbat: day))[day]
    }

    /// The Shabbat on which `parsha` is read in the cycle that begins in Tishrei of `cycleYear`.
    func shabbat(of parsha: Int, cycleYear: Int) -> Date? {
        schedule(cycle: cycleYear).first { _, reading in
            if case .parshiyot(let list) = reading { list.contains(parsha) } else { false }
        }.map { Self.date($0.key) }
    }

    private func cycleYear(ofShabbat day: Int) -> Int {
        let (year, _, _) = Self.hebrew(day)
        return day <= simchatTorah(year) ? year - 1 : year
    }

    // MARK: - The year's schedule

    /// Every Shabbat from the one after Simchat Torah of `year` through Simchat Torah of the next.
    func schedule(cycle year: Int) -> [Int: Reading] {
        let start = simchatTorah(year), end = simchatTorah(year + 1)
        var out: [Int: Reading] = [:]
        var free: [Int] = []
        var shabbat = Self.saturday(onOrAfter: start + 1)
        while shabbat <= end {
            if let festival = festival(on: shabbat) { out[shabbat] = .festival(festival) } else { free.append(shabbat) }
            shabbat += 7
        }

        let pesach = Self.dayNumber(hebrewYear: year, month: 8, day: 15)
        let shavuot = Self.dayNumber(hebrewYear: year, month: 10, day: 6)
        let tishaBav = Self.dayNumber(hebrewYear: year, month: 12, day: 9)
        let roshHashanah = Self.dayNumber(hebrewYear: year + 1, month: 1, day: 1)

        let beforePesach = free.filter { $0 < pesach }
        let toShavuot = free.filter { $0 > pesach && $0 < shavuot }
        let toTishaBav = free.filter { $0 > shavuot && $0 <= tishaBav }
        let toRoshHashanah = free.filter { $0 > tishaBav && $0 < roshHashanah }
        let tishrei = free.filter { $0 >= roshHashanah }

        func assign(_ days: [Int], _ groups: [[Int]]) {
            for (day, group) in zip(days, groups) { out[day] = .parshiyot(group) }
        }

        if Self.isLeap(year) {
            // A leap year has room for every winter and spring parsha on its own, so
            // Bereshit … Masei run straight through to Devarim; Bamidbar still falls before Shavuot.
            let slots = beforePesach + toShavuot + toTishaBav.dropLast()
            assign(slots, Self.fill(slots.count, 0...42, joining: [41, 38, 21, 26, 28, 31]))
        } else {
            // Bereshit … Tzav before Pesach, Shmini … Bechukotai after it, Bamidbar right before Shavuot.
            assign(beforePesach, Self.fill(beforePesach.count, 0...24, joining: [21]))
            let spring = Array(toShavuot.dropLast())
            assign(spring, Self.fill(spring.count, 25...32, joining: [26, 28, 31]))
            if let last = toShavuot.last { out[last] = .parshiyot([33]) }
            // Nasso … Masei.
            let summer = Array(toTishaBav.dropLast())
            assign(summer, Self.fill(summer.count, 34...42, joining: [41, 38]))
        }
        // Devarim on the Shabbat on or before 9 Av.
        if let last = toTishaBav.last { out[last] = .parshiyot([43]) }

        // Va'etchanan … Nitzavim before Rosh Hashanah. With two free Shabbatot before
        // Sukkot, Vayeilech and Ha'azinu each have one; with one, Nitzavim takes Vayeilech.
        let elul = tishrei.count >= 2 ? 44...50 : 44...51
        assign(toRoshHashanah, Self.fill(toRoshHashanah.count, elul, joining: [50]))
        assign(tishrei, tishrei.count >= 2 ? [[51], [52]] : [[52]])
        return out
    }

    /// Groups `parshiyot` into `slots` readings, joining pairs in the order given.
    static func fill(_ slots: Int, _ parshiyot: ClosedRange<Int>, joining preference: [Int]) -> [[Int]] {
        let joins = Set(preference.prefix(max(0, parshiyot.count - slots)))
        var groups: [[Int]] = []
        var p = parshiyot.lowerBound
        while p <= parshiyot.upperBound {
            if joins.contains(p) && p < parshiyot.upperBound {
                groups.append([p, p + 1]); p += 2
            } else {
                groups.append([p]); p += 1
            }
        }
        return groups
    }

    private func simchatTorah(_ year: Int) -> Int {
        Self.dayNumber(hebrewYear: year, month: 1, day: israel ? 22 : 23)
    }

    /// The festival on a day, if any, that displaces the weekly reading.
    func festival(on day: Int) -> Festival? {
        let (_, month, date) = Self.hebrew(day)
        switch (month, date) {
        case (1, 1), (1, 2): return .roshHashanah
        case (1, 10): return .yomKippur
        case (1, 15): return .sukkot
        case (1, 16): return israel ? .sukkotCholHamoed : .sukkot
        case (1, 17...21): return .sukkotCholHamoed
        case (1, 22): return .sheminiAtzeret
        case (1, 23): return israel ? nil : .simchatTorah
        case (8, 15), (8, 21): return .pesach
        case (8, 16): return israel ? .pesachCholHamoed : .pesach
        case (8, 17...20): return .pesachCholHamoed
        case (8, 22): return israel ? nil : .pesach
        case (10, 6): return .shavuot
        case (10, 7): return israel ? nil : .shavuot
        default: return nil
        }
    }

    // MARK: - Days

    /// Days are counted from 1 January 2001 (a Monday) so weekday arithmetic is exact
    /// and nothing depends on time zones or daylight saving.
    private static let utc = TimeZone(identifier: "UTC")!
    private static let gregorian: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = utc; return c }()
    /// Foundation numbers Hebrew months from Tishrei (1); Adar I is 6 and exists only in a
    /// leap year, Adar (II) is 7, Nisan 8, Sivan 10, Av 12, Elul 13.
    private static let hebrewCalendar: Calendar = { var c = Calendar(identifier: .hebrew); c.timeZone = utc; return c }()

    static func date(_ day: Int) -> Date { Date(timeIntervalSinceReferenceDate: Double(day) * 86_400 + 43_200) }
    static func dayNumber(_ date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate / 86_400).rounded(.down)) }

    static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        dayNumber(gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
    }

    static func dayNumber(hebrewYear: Int, month: Int, day: Int) -> Int {
        dayNumber(hebrewCalendar.date(from: DateComponents(year: hebrewYear, month: month, day: day, hour: 12))!)
    }

    static func hebrew(_ day: Int) -> (year: Int, month: Int, day: Int) {
        let c = hebrewCalendar.dateComponents([.year, .month, .day], from: date(day))
        return (c.year!, c.month!, c.day!)
    }

    /// 0 = Sunday … 6 = Saturday.
    static func weekday(_ day: Int) -> Int { ((day + 1) % 7 + 7) % 7 }

    static func saturday(onOrAfter day: Int) -> Int { day + (6 - weekday(day)) }

    static func isLeap(_ hebrewYear: Int) -> Bool { (7 * hebrewYear + 1) % 19 < 7 }
}
