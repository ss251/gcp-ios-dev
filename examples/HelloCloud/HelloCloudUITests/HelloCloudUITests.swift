import XCTest

final class HelloCloudUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testIncrementAndResetFlow() throws {
        let app = XCUIApplication()
        app.launch()

        let title = app.staticTexts["hello.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))

        let countLabel = app.staticTexts["hello.count"]
        XCTAssertEqual(countLabel.label, "0 build checks")

        let incrementButton = app.buttons["hello.increment"]
        XCTAssertTrue(incrementButton.waitForExistence(timeout: 5))
        incrementButton.tap()
        XCTAssertEqual(countLabel.label, "1 build check")

        incrementButton.tap()
        XCTAssertEqual(countLabel.label, "2 build checks")

        let resetButton = app.buttons["hello.reset"]
        XCTAssertTrue(resetButton.isEnabled)
        resetButton.tap()
        XCTAssertEqual(countLabel.label, "0 build checks")
    }
}
