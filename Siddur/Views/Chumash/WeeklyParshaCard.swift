import SwiftUI

/// A small ring showing how much of a week's Shnayim Mikra is done.
struct ProgressRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 4
    var tint: Color = .brand

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.18), lineWidth: lineWidth)
            if fraction > 0 {
                Circle()
                    .trim(from: 0, to: min(1, fraction))
                    .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if fraction >= 1 {
                Image(systemName: "checkmark")
                    .font(.system(size: lineWidth * 2.6, weight: .bold))
                    .foregroundStyle(tint)
            }
        }
        .animation(.snappy, value: fraction)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// The seven aliyot of a parsha as dots marked with their Hebrew letter, filled once read.
struct AliyahDots: View {
    let parsha: Int
    let cycle: Int
    var onDark = false
    @Environment(ShnayimMikraProgress.self) private var progress
    @Environment(ReadingSettings.self) private var settings

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { aliyah in
                let done = progress.isComplete(parsha: parsha, aliyah: aliyah, cycle: cycle)
                NavigationLink(value: Route.chumash(.parsha(parsha), focus: aliyah == 0 ? nil : ReadingSegment.anchor(parsha: parsha, aliyah: aliyah))) {
                    Text(HebrewNumeral.string(aliyah + 1))
                        .font(settings.hebrewFont.font(size: 14).weight(.semibold))
                        .frame(width: 28, height: 28)
                        .foregroundStyle(done ? Color.white : (onDark ? Color.white : Color.brand))
                        .background {
                            Circle().fill(done ? Color.brand : (onDark ? Color.white.opacity(0.16) : Color.brand.opacity(0.1)))
                        }
                        .overlay { Circle().strokeBorder(onDark ? Color.white.opacity(0.35) : Color.brand.opacity(0.35), lineWidth: done ? 0 : 0.8) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Aliyah.englishName(aliyah)) aliyah")
                .accessibilityValue(done ? "Read" : "Not read")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// This week's parsha for Shnayim Mikra: its name, when it is read, how much is done,
/// and a button that picks up at the first unread aliyah.
struct WeeklyParshaCard: View {
    let week: ParshaCalendar.Week
    /// A shorter layout for the Today screen.
    var compact = false

    @Environment(ReadingSettings.self) private var settings
    @Environment(ShnayimMikraProgress.self) private var progress
    @Environment(ChumashSettings.self) private var chumash

    private var parshiyot: [Parsha] { week.parshiyot.compactMap(ChumashLibrary.parsha) }
    private var fraction: Double { progress.fraction(of: week.parshiyot, cycle: week.cycleYear) }

    private var hebrewTitle: String {
        "פרשת " + parshiyot.map(\.heTitle).joined(separator: "־")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    captionText
                    Spacer(minLength: 20)
                    motto
                }
                VStack(alignment: .leading, spacing: 4) {
                    captionText
                    motto
                }
            }
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(hebrewTitle)
                        .font(settings.hebrewFont.boldFont(size: compact ? 28 : 34) ?? settings.hebrewFont.font(size: compact ? 28 : 34).bold())
                        .environment(\.layoutDirection, .rightToLeft)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                    if chumash.englishNames {
                        Text(chumash.name(ofParshiyot: week.parshiyot))
                            .font(.system(compact ? .title3 : .title2, design: .serif, weight: .semibold))
                    }
                    Text(parshiyot.map(\.range.description).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                ZStack {
                    ProgressRing(fraction: fraction, lineWidth: 5, tint: .white)
                    if fraction < 1 {
                        Text("\(Int((fraction * 7 * Double(week.parshiyot.count)).rounded()))/\(7 * week.parshiyot.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
                }
                .frame(width: 54, height: 54)
            }
            if let festival = week.festival {
                Label("Shabbat is \(festival.title); review the next reading.", systemImage: "sparkles")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.9))
            }
            ForEach(parshiyot) { parsha in
                HStack(spacing: 10) {
                    if parshiyot.count > 1 {
                        Text(parsha.heTitle)
                            .font(settings.hebrewFont.font(size: 15))
                            .frame(minWidth: 44, alignment: .leading)
                    }
                    AliyahDots(parsha: parsha.number, cycle: week.cycleYear, onDark: true)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    continueButton
                    Spacer(minLength: 0)
                    modeBadge
                }
                continueButton
            }
        }
        .padding(20)
        .foregroundStyle(.white)
        .background { ParchmentSky() }
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
    }

    private var captionText: some View {
        Text(caption)
            .font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .tracking(1)
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .fixedSize()
    }

    private var motto: some View {
        Text("שנים מקרא ואחד תרגום")
            .font(settings.hebrewFont.font(size: 14))
            .foregroundStyle(.white.opacity(0.8))
            .lineLimit(1)
            .fixedSize()
    }

    private var continueButton: some View {
        NavigationLink(value: continueRoute) {
            Label(continueTitle, systemImage: fraction >= 1 ? "checkmark.seal.fill" : "book.fill")
                .font(.headline)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.glassProminent)
        .tint(.white)
        .foregroundStyle(Color(red: 0.16, green: 0.12, blue: 0.05))
        .controlSize(compact ? .regular : .large)
    }

    private var modeBadge: some View {
        Label(chumash.mode.title, systemImage: chumash.mode.symbol)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.22), in: .capsule)
            .accessibilityLabel("Reading structure: \(chumash.mode.title)")
    }

    private var caption: String {
        var style = Date.FormatStyle(timeZone: TimeZone(identifier: "UTC")!).month(.abbreviated).day()
        style.locale = .current
        return "This week · Shabbat \(week.shabbat.formatted(style))"
    }

    private var next: (parsha: Int, aliyah: Int)? { progress.nextUnread(in: week.parshiyot, cycle: week.cycleYear) }

    private var continueRoute: Route {
        if let next {
            return .chumash(.parsha(next.parsha), focus: next.aliyah == 0 ? nil : ReadingSegment.anchor(parsha: next.parsha, aliyah: next.aliyah))
        }
        return .parsha(week.parshiyot.first ?? 0)
    }

    private var continueTitle: String {
        guard let next else { return "Completed" }
        if next.aliyah == 0 && next.parsha == week.parshiyot.first { return "Begin" }
        return "Continue · \(chumash.name(ofAliyah: next.aliyah))"
    }
}

/// The warm gradient behind the weekly parsha, a companion to the Today screen's sky.
struct ParchmentSky: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.55, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: dark ? [
                Color(red: 0.30, green: 0.20, blue: 0.10), Color(red: 0.36, green: 0.24, blue: 0.12), Color(red: 0.26, green: 0.18, blue: 0.14),
                Color(red: 0.34, green: 0.22, blue: 0.10), Color(red: 0.42, green: 0.28, blue: 0.12), Color(red: 0.24, green: 0.18, blue: 0.20),
                Color(red: 0.20, green: 0.14, blue: 0.10), Color(red: 0.28, green: 0.18, blue: 0.12), Color(red: 0.18, green: 0.14, blue: 0.18),
            ] : [
                Color(red: 0.62, green: 0.42, blue: 0.20), Color(red: 0.70, green: 0.50, blue: 0.24), Color(red: 0.56, green: 0.40, blue: 0.30),
                Color(red: 0.66, green: 0.46, blue: 0.22), Color(red: 0.76, green: 0.56, blue: 0.28), Color(red: 0.48, green: 0.38, blue: 0.40),
                Color(red: 0.50, green: 0.34, blue: 0.18), Color(red: 0.58, green: 0.40, blue: 0.24), Color(red: 0.40, green: 0.32, blue: 0.42),
            ]
        )
    }
}
