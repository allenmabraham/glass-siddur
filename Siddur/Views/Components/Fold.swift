import SwiftUI
import Observation

// MARK: - The hinge and the fold
//
// iPhone Duo (iOS 27.1) reports two things an app can lay out around:
//   • the hinge, through `onHingeChange` — closed / partially open / fully open plus an angle;
//   • the fold, through `GeometryProxy.reservedRegions(kind: .division)` — the strip of the
//     display where content should split into two, in the view's own coordinates.
// Both compile only against the iOS 27.1 SDK (SwiftUICore 8.0.85); older SDKs see none of it.

enum HingeStatus: Equatable { case closed, partiallyOpen, fullyOpen }

struct HingeState: Equatable {
    var status: HingeStatus
    var angleDegrees: Double
}

/// Device-level state that isn't part of any one view: the hinge of a foldable, nil elsewhere.
@MainActor
@Observable
final class DeviceContext {
    static let shared = DeviceContext()
    var hinge: HingeState?

    /// True on a foldable whose hinge is not closed, that is when the inner display is in use.
    var isOpen: Bool { hinge.map { $0.status != .closed } ?? false }
    /// True on hardware that has a hinge at all.
    var isFoldable: Bool { hinge != nil }
}

/// The fold as seen from one view. `vertical` runs top to bottom (the spine of an open book);
/// `horizontal` runs left to right (the device half open on a table, like a laptop).
struct FoldRegion: Equatable {
    enum Axis: Equatable { case vertical, horizontal }
    var axis: Axis
    var frame: CGRect
}

extension GeometryProxy {
    /// Active division regions (the fold) intersecting this view; empty on flat devices.
    var foldRegions: [FoldRegion] {
        #if canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, macOS 27.1, *) {
            return reservedRegions(kind: .division, layoutDirectionBehavior: .fixed).map { region in
                FoldRegion(axis: region.frame.height >= region.frame.width ? .vertical : .horizontal, frame: region.frame)
            }
        }
        #endif
        return []
    }
}

/// Observes the hinge and publishes it through `DeviceContext`. A no-op before iOS 27.1.
struct HingeObserver: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, macOS 27.1, *) {
            content.onHingeChange { _, context in
                DeviceContext.shared.hinge = context.hinge.map { hinge in
                    let status: HingeStatus = hinge.status == .closed ? .closed : hinge.status == .fullyOpen ? .fullyOpen : .partiallyOpen
                    return HingeState(status: status, angleDegrees: hinge.angle.degrees)
                }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Arrangements

/// Two facing pages with the crease between them. Widths are content widths: the outer page
/// margins and the margins either side of the fold are already taken out.
struct SpreadPages: Equatable {
    var left: CGFloat
    var gutter: CGFloat
    var right: CGFloat
}

/// How a screen lays itself out around the fold.
enum ReadingArrangement: Equatable {
    /// One column: every flat phone, and the Duo's cover display.
    case page
    /// The device open like a book, the fold vertical: two pages, the crease as the gutter.
    case spread(SpreadPages)
    /// The device half open on a table, the fold horizontal: reading surface above, controls below.
    case tabletop(top: CGFloat, gap: CGFloat)

    static func resolve(size: CGSize, folds: [FoldRegion], hinge: HingeState?, inset: CGFloat) -> ReadingArrangement {
        if let fold = folds.first(where: { $0.axis == .vertical }),
           fold.frame.minX > 140, size.width - fold.frame.maxX > 140 {
            return .spread(SpreadPages(left: fold.frame.minX - 2 * inset,
                                       gutter: fold.frame.width + 2 * inset,
                                       right: size.width - fold.frame.maxX - 2 * inset))
        }
        if let fold = folds.first(where: { $0.axis == .horizontal }), hinge?.status == .partiallyOpen,
           fold.frame.minY > 180, size.height - fold.frame.maxY > 140 {
            return .tabletop(top: fold.frame.minY, gap: fold.frame.height)
        }
        return .page
    }

    var spread: SpreadPages? { if case .spread(let pages) = self { pages } else { nil } }
}

/// Set by `ReaderView` when the page is a two-page spread, so rows and headings can put
/// English on the left page and Hebrew on the right with the crease between them.
private struct ReaderSpreadKey: EnvironmentKey { static let defaultValue: SpreadPages? = nil }
extension EnvironmentValues {
    var readerSpread: SpreadPages? {
        get { self[ReaderSpreadKey.self] }
        set { self[ReaderSpreadKey.self] = newValue }
    }
}
