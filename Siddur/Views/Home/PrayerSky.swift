import SwiftUI

/// A small, static illustration. Anchor the skyline to the bottom of the
/// card so larger text can grow into clear sky without stretching the city.
struct PrayerSky: View {
    let evening: Bool
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        LinearGradient(colors: evening
                       ? [Color(red: 0.09, green: 0.13, blue: 0.32), .indigo, .orange]
                       : [Color(red: 0.10, green: 0.30, blue: 0.54), .blue, .yellow],
                       startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 1.12))
            .overlay(alignment: .bottomTrailing) {
                skyline
                    .frame(width: 320, height: 100)
                    .scaleEffect(x: direction == .rightToLeft ? -1 : 1)
            }
            .overlay {
                LinearGradient(colors: [.black.opacity(0.48), .black.opacity(0.28), .clear],
                               startPoint: .leading, endPoint: .trailing)
            }
            .accessibilityHidden(true)
    }

    private var skyline: some View {
        Canvas { context, _ in
            let ink = Color(red: 0.07, green: 0.12, blue: 0.26)
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: 100))
            hills.addCurve(to: CGPoint(x: 320, y: 18), control1: CGPoint(x: 90, y: 8), control2: CGPoint(x: 164, y: 100))
            hills.addLine(to: CGPoint(x: 320, y: 100))
            hills.closeSubpath()
            context.fill(hills, with: .color(ink.opacity(0.28)))

            func house(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, domed: Bool = false) {
                let color = GraphicsContext.Shading.color(ink)
                if domed {
                    let diameter = width - 6
                    context.fill(Path(ellipseIn: CGRect(x: x + 3, y: y - diameter / 2, width: diameter, height: diameter)), with: color)
                }
                context.fill(Path(CGRect(x: x, y: y, width: width, height: 100 - y)), with: color)
                for offset in stride(from: CGFloat(5), to: width - 4, by: 8) {
                    let window = CGRect(x: x + offset, y: y + 6, width: 3, height: 6)
                    context.fill(Path(roundedRect: window, cornerRadius: 1.5), with: .color(.yellow.opacity(evening ? 0.8 : 0.35)))
                }
            }
            house(148, 87, 26)
            house(173, 72, 20, domed: true)
            house(192, 78, 24)
            house(215, 63, 16)
            house(230, 53, 38, domed: true)
            house(267, 65, 20)
            house(286, 43, 16)
            house(301, 52, 20)
            for x: CGFloat in [130, 139, 207, 277, 310] {
                let tree = CGRect(x: x, y: 100 - x / 4, width: 7, height: x / 4 + 12)
                context.fill(Path(ellipseIn: tree), with: .color(ink))
            }
            var foreground = Path()
            foreground.move(to: CGPoint(x: 34, y: 100))
            foreground.addQuadCurve(to: CGPoint(x: 320, y: 78), control: CGPoint(x: 198, y: 96))
            foreground.addLine(to: CGPoint(x: 320, y: 100))
            context.fill(foreground, with: .color(ink))
        }
    }
}
