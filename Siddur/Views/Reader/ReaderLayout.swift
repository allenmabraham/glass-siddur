import SwiftUI

/// Where the reader is, measured rather than estimated.
///
/// A `LazyVStack` only knows the real height of the prayers near the screen and scrolls
/// by estimates for the rest, so the content's height changes as prayers are laid out.
/// `ReaderLayout` keeps the measured frames of laid-out prayers and the reading position
/// as a prayer plus a fraction of its height, and puts that position back whenever the
/// text is laid out again (zoom, fonts, language, a Duo unfolding).
///
/// Not observable on purpose: frames change while scrolling, and nothing should
/// re-render because of that.
@MainActor
final class ReaderLayout {
    /// Coordinate space of the scroll view's content, so frames don't move while scrolling.
    static let space = "reader.content"

    /// Prayer ids in reading order.
    var order: [String] = []
    /// Last measured frames in the content's coordinate space. A frame doesn't change
    /// while scrolling, so a prayer scrolled back on screen reports nothing new: frames
    /// are kept after a prayer leaves the screen and only trusted while it is `onScreen`.
    private var measured: [String: CGRect] = [:]
    private var onScreen: Set<String> = []
    var frames: [String: CGRect] { measured.filter { onScreen.contains($0.key) } }
    /// Content y at the top of the readable region (below the navigation bar).
    private(set) var readableTop: CGFloat = 0
    /// Where the reader last put the page, by scrolling or jumping.
    private(set) var anchor: ReadingAnchor?
    /// While true, relayout is happening underneath the reader: keep `anchor` where it is.
    private(set) var isPinned = false
    /// Height of the readable region.
    var viewportHeight: CGFloat = 600
    /// True while a finger or momentum moves the page.
    var isScrolling = false

    /// Scrolls so that a content y sits at the top of the readable region.
    var scrollToContentY: ((CGFloat) -> Void)?

    func record(_ id: String, frame: CGRect) {
        measured[id] = frame
        if isPinned, anchor?.id == id { restore() }
    }

    func appeared(_ id: String) { onScreen.insert(id) }
    func disappeared(_ id: String) { onScreen.remove(id) }

    func scrolled(readableTop top: CGFloat) {
        readableTop = top
        if isPinned && !isScrolling { restore() } else if isScrolling && !isPinned { anchor = readingAnchor() }
    }

    func scrollingEnded() {
        isScrolling = false
        if !isPinned { anchor = readingAnchor() }
    }

    /// Holds the reading position through a relayout. A setting change can lay the text
    /// out again before this is called, so the position is put back at once as well.
    func pin() {
        if anchor == nil { anchor = readingAnchor() }
        isPinned = true
        restore()
    }

    /// Nothing scrolled past yet: relayout below keeps the page at the top by itself.
    private var isAtStart: Bool {
        guard let first = order.first(where: { measured[$0] != nil }), let frame = measured[first] else { return true }
        return readableTop <= frame.minY
    }

    func unpin() {
        isPinned = false
    }

    /// A jump landed: this prayer's heading is the new reading position.
    func landed(on id: String) {
        anchor = ReadingAnchor(id: id, fraction: 0)
    }

    /// How far below the top of the readable region a prayer starts, if it is laid out.
    func offset(of id: String) -> CGFloat? {
        guard onScreen.contains(id) else { return nil }
        return measured[id].map { $0.minY - readableTop }
    }

    /// The next content y to scroll to on the way to a prayer's heading, from measured
    /// frames only; nil once the heading is at the top. Until the prayer is laid out,
    /// this steps from the prayers on screen toward it, which lays out the ones between.
    func nextStop(toward id: String) -> CGFloat? {
        if onScreen.contains(id), let frame = measured[id] {
            return abs(frame.minY - readableTop) < 1 ? nil : frame.minY
        }
        guard let target = order.firstIndex(of: id) else { return nil }
        let laidOut = order.indices.filter { onScreen.contains(order[$0]) && measured[order[$0]] != nil }
        guard let first = laidOut.first, let last = laidOut.last,
              let firstFrame = measured[order[first]], let lastFrame = measured[order[last]] else { return nil }
        if target > last { return lastFrame.maxY }
        return max(0, firstFrame.minY - viewportHeight)
    }

    /// The prayer at the top of the readable region.
    func prayerAtTop() -> String? { locate()?.id }

    /// The reading position as measured now.
    func currentAnchor() -> ReadingAnchor? { locate() }

    /// The reading position, or nil at the very start of the text.
    private func readingAnchor() -> ReadingAnchor? {
        isAtStart ? nil : locate()
    }

    private func locate() -> ReadingAnchor? {
        ReadingAnchor.locate(frames: frames, order: order, top: readableTop)
    }

    private func restore() {
        guard let anchor, let frame = measured[anchor.id] else { return }
        let target = anchor.contentY(in: frame)
        if abs(target - readableTop) > 0.5 { scrollToContentY?(target) }
    }
}

/// A place in the text that survives relayout: a prayer and a fraction of its height.
/// Text reflows proportionally when its size changes, so the same fraction lands on the
/// same lines after zooming.
struct ReadingAnchor: Equatable {
    var id: String
    var fraction: CGFloat

    /// The prayer covering `top`, or the first one below it (in the gap between prayers).
    static func locate(frames: [String: CGRect], order: [String], top: CGFloat) -> ReadingAnchor? {
        let laidOut = order.compactMap { id in frames[id].map { (id: id, frame: $0) } }
        if let hit = laidOut.first(where: { $0.frame.minY <= top + 0.5 && $0.frame.maxY > top + 0.5 }) {
            let fraction = hit.frame.height > 0 ? (top - hit.frame.minY) / hit.frame.height : 0
            return ReadingAnchor(id: hit.id, fraction: fraction.clamped(to: 0...1))
        }
        if let next = laidOut.first(where: { $0.frame.minY > top }) {
            return ReadingAnchor(id: next.id, fraction: 0)
        }
        return laidOut.last.map { ReadingAnchor(id: $0.id, fraction: 1) }
    }

    /// The content y that should sit at the top of the page, given the prayer's frame now.
    func contentY(in frame: CGRect) -> CGFloat {
        frame.minY + fraction * frame.height
    }
}
