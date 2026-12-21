import SwiftUI
import Observation

// MARK: - The hinge and the fold
//
// iPhone Duo (iOS 27.1) reports two things:
//   • the hinge, through `onHingeChange` — selects the language for the current display;
//   • the fold, through `GeometryProxy.reservedRegions(kind: .division)` — the strip of the
//     display where content should split into two, in the view's own coordinates.
// Both compile only against the iOS 27.1 SDK (SwiftUICore 8.0.85); older SDKs see none of it.

enum HingeStatus: Equatable { case closed, partiallyOpen, fullyOpen }

/// Device-level state that isn't part of any one view: the hinge of a foldable, nil elsewhere.
@MainActor
@Observable
final class DeviceContext {
    static let shared = DeviceContext()
    var hinge: HingeStatus?
    /// The vertical crease of the open inner display, in window coordinates. Sheets and other
    /// views that don't fill the window find it here, since their own geometry may not report it.
    var crease: CGRect?

    /// True on a foldable whose hinge is not closed, that is when the inner display is in use.
    var isOpen: Bool { hinge.map { $0 != .closed } ?? false }
    /// True on hardware that has a hinge at all.
    var isFoldable: Bool { hinge != nil }
}

/// The fold as seen from one view. `vertical` runs top to bottom (the spine of an open book);
/// `horizontal` runs left to right (the device half open on a table, like a laptop).
struct FoldRegion: Equatable {
    enum Axis: Equatable { case vertical, horizontal }
    var axis: Axis
    var frame: CGRect
    var isActive = true
}

extension GeometryProxy {
    /// At 180° the division is inactive. Preserve its reported frame even
    /// when the system reserves a nonzero gutter on the flat display.
    var foldRegions: [FoldRegion] {
        #if canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, macOS 27.1, *) {
            return reservedRegions(kind: .division, options: .includeInactive, layoutDirectionBehavior: .fixed).map { region in
                FoldRegion(axis: region.frame.height >= region.frame.width ? .vertical : .horizontal,
                           frame: region.frame, isActive: region.isActive)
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
            content
                .onGeometryChange(for: CGRect?.self) { proxy in
                    let origin = proxy.frame(in: .global).origin
                    return proxy.foldRegions.first { $0.axis == .vertical }?.frame.offsetBy(dx: origin.x, dy: origin.y)
                } action: { crease in
                    DeviceContext.shared.crease = crease
                }
                .onHingeChange { _, context in
                DeviceContext.shared.hinge = context.hinge.map { hinge in
                    hinge.status == .closed ? .closed : hinge.status == .fullyOpen ? .fullyOpen : .partiallyOpen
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

    static func resolve(size: CGSize, folds: [FoldRegion], inset: CGFloat) -> ReadingArrangement {
        if let fold = folds.first(where: { $0.axis == .vertical }),
           fold.frame.minX > 140, size.width - fold.frame.maxX > 140 {
            return .spread(SpreadPages(left: fold.frame.minX - 2 * inset,
                                       gutter: fold.frame.width + 2 * inset,
                                       right: size.width - fold.frame.maxX - 2 * inset))
        }
        if let fold = folds.first(where: { $0.axis == .horizontal && $0.isActive }),
           fold.frame.minY > 180, size.height - fold.frame.maxY > 140 {
            return .tabletop(top: fold.frame.minY, gap: fold.frame.height)
        }
        // Flat in portrait there is no active horizontal obstruction. Keep
        // two readable pages when the window has room, but not in Split View.
        if size.width >= 600, folds.contains(where: { $0.axis == .horizontal && !$0.isActive }) {
            let width = size.width / 2 - 2 * inset
            return .spread(SpreadPages(left: width, gutter: 2 * inset, right: width))
        }
        return .page
    }

    /// Frames are physical, not leading/trailing. Keep the same scrolling
    /// view in the hierarchy as the display changes underneath it.
    struct Panes: Equatable {
        let text: CGRect
        var controls: CGRect?
        var spread: SpreadPages?
    }

    func panes(in size: CGSize, mode: LanguageMode, inset: CGFloat) -> Panes {
        let bounds = CGRect(origin: .zero, size: size)
        switch self {
        case .page:
            return Panes(text: bounds)
        case .spread(let pages):
            if mode == .bilingual { return Panes(text: bounds, spread: pages) }
            let left = CGRect(x: 0, y: 0, width: pages.left + 2 * inset, height: size.height)
            let right = CGRect(x: left.maxX + pages.gutter - 2 * inset, y: 0,
                               width: pages.right + 2 * inset, height: size.height)
            return mode == .hebrew ? Panes(text: right, controls: left) : Panes(text: left, controls: right)
        case .tabletop(let top, let gap):
            return Panes(text: CGRect(x: 0, y: 0, width: size.width, height: top),
                         controls: CGRect(x: 0, y: top + gap, width: size.width, height: size.height - top - gap))
        }
    }
}

extension SpreadPages {
    /// Splits rows between the pages in reading order; the left page takes the odd one.
    static func split<Item>(_ items: [Item]) -> (left: ArraySlice<Item>, right: ArraySlice<Item>) {
        let middle = (items.count + 1) / 2
        return (items[..<middle], items[middle...])
    }
}

/// Resolves the arrangement for the space this view is given, so screens other than the
/// reader can keep their content off the fold.
struct FoldReader<Content: View>: View {
    var inset: CGFloat = 18
    @ViewBuilder var content: (ReadingArrangement) -> Content

    var body: some View {
        GeometryReader { proxy in
            content(ReadingArrangement.resolve(size: proxy.size, folds: proxy.foldRegions, inset: inset))
        }
    }
}

/// Rows that run down the left page and continue on the right, clear of the crease.
/// Pages are physical, like the reader's; each page keeps the app's layout direction.
struct SpreadColumns<Item: Identifiable, Header: View, Row: View>: View {
    let items: [Item]
    let pages: SpreadPages
    var spacing: CGFloat = 10
    @ViewBuilder var header: Header
    @ViewBuilder var row: (Item) -> Row
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let (left, right) = SpreadPages.split(items)
        HStack(alignment: .top, spacing: pages.gutter) {
            LazyVStack(spacing: spacing) {
                header
                ForEach(Array(left)) { row($0) }
            }
            .frame(width: pages.left)
            .environment(\.layoutDirection, direction)
            LazyVStack(spacing: spacing) {
                ForEach(Array(right)) { row($0) }
            }
            .frame(width: pages.right)
            .environment(\.layoutDirection, direction)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

extension SpreadColumns where Header == EmptyView {
    init(items: [Item], pages: SpreadPages, spacing: CGFloat = 10, @ViewBuilder row: @escaping (Item) -> Row) {
        self.init(items: items, pages: pages, spacing: spacing, header: { EmptyView() }, row: row)
    }
}

extension View {
    /// Keeps a view that doesn't scroll, such as an empty state, off the fold: on the left
    /// page of a spread, above the fold on a table. `direction` is the app's layout direction.
    @ViewBuilder
    func clearOfFold(_ arrangement: ReadingArrangement, direction: LayoutDirection, inset: CGFloat = 18) -> some View {
        switch arrangement {
        case .page:
            self
        case .spread(let pages):
            self.environment(\.layoutDirection, direction)
                .frame(width: pages.left + 2 * inset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
        case .tabletop(let top, _):
            self.frame(height: top)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// Gives sheet content the open Duo's crease in its own coordinates, as two page widths
/// and the gutter between them, or nil when the content doesn't straddle the crease.
struct CreaseReader<Content: View>: View {
    @ViewBuilder var content: (SpreadPages?) -> Content
    @Environment(DeviceContext.self) private var device

    var body: some View {
        GeometryReader { proxy in
            content(pages(in: proxy))
        }
    }

    private func pages(in proxy: GeometryProxy) -> SpreadPages? {
        let origin = proxy.frame(in: .global).origin
        let crease = proxy.foldRegions.first { $0.axis == .vertical }?.frame
            ?? device.crease.map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
        guard let crease, crease.minX > 160, proxy.size.width - crease.maxX > 160 else { return nil }
        return SpreadPages(left: crease.minX, gutter: crease.width, right: proxy.size.width - crease.maxX)
    }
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
