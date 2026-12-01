import Observation

@MainActor
@Observable
final class CounterModel {
    private(set) var count: Int = 0

    var statusLabel: String {
        count == 1 ? "1 build check" : "\(count) build checks"
    }

    func increment() {
        count += 1
    }

    func reset() {
        count = 0
    }
}
