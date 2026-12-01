import XCTest
@testable import HelloCloud

@MainActor
final class HelloCloudTests: XCTestCase {
    func testCounterIncrementsAndResets() {
        let model = CounterModel()
        XCTAssertEqual(model.count, 0)
        XCTAssertEqual(model.statusLabel, "0 build checks")

        model.increment()
        XCTAssertEqual(model.count, 1)
        XCTAssertEqual(model.statusLabel, "1 build check")

        model.increment()
        XCTAssertEqual(model.count, 2)
        XCTAssertEqual(model.statusLabel, "2 build checks")

        model.reset()
        XCTAssertEqual(model.count, 0)
    }
}
