import XCTest

/// VoiceOver and XCUITest read a toggle's state from the selected trait.
final class BookmarkAccessibilityTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testBookmarkButtonReportsSelectedState() {
        let app = XCUIApplication()
        app.launch()

        let begin = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Begin '")).firstMatch
        XCTAssertTrue(begin.waitForExistence(timeout: 10))
        begin.tap()

        let bookmark = app.buttons["Bookmark"]
        XCTAssertTrue(bookmark.waitForExistence(timeout: 10))

        let wasSelected = bookmark.isSelected
        bookmark.tap()
        XCTAssertTrue(waitFor(bookmark, selected: !wasSelected), "Bookmark should report selected=\(!wasSelected) after one tap")
        bookmark.tap()
        XCTAssertTrue(waitFor(bookmark, selected: wasSelected), "Bookmark should report selected=\(wasSelected) after a second tap")
    }

    @MainActor
    private func waitFor(_ element: XCUIElement, selected: Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == %@", NSNumber(value: selected)), object: element)
        return XCTWaiter.wait(for: [expectation], timeout: 5) == .completed
    }
}
