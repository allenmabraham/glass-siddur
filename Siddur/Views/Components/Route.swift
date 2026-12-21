import SwiftUI

enum Route: Hashable {
    case section(Nusach, String)
    case reader(Nusach, String)
    /// One of the five books: its parshiyot and perakim.
    case chumashBook(Int)
    /// A parsha's aliyot and progress.
    case parsha(Int)
    /// The Chumash reader, optionally opened at an aliyah anchor (see `ReadingSegment.anchor`).
    case chumash(ChumashPassage, focus: String?)
}

/// Resolves a route to its screen.
struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .section(let nusach, let id):
            if let node = SiddurLibrary.root(for: nusach).node(withID: id) {
                SectionListView(nusach: nusach, node: node)
            } else {
                missing
            }
        case .reader(let nusach, let id):
            if let node = SiddurLibrary.root(for: nusach).node(withID: id) {
                ReaderView(nusach: nusach, node: node)
            } else {
                missing
            }
        case .chumashBook(let book):
            if ChumashLibrary.books.indices.contains(book) {
                ChumashBookView(book: book)
            } else {
                missing
            }
        case .parsha(let number):
            if ChumashLibrary.parsha(number) != nil {
                ParshaView(parsha: number)
            } else {
                missing
            }
        case .chumash(let passage, let focus):
            if passage.range != nil {
                ChumashReaderView(passage: passage, focus: focus)
            } else {
                missing
            }
        }
    }

    private var missing: some View {
        ContentUnavailableView("Not found", systemImage: "book.closed", description: Text("This passage is no longer in the table of contents."))
    }
}
