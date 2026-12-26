import Observation
import XCTest
@testable import MacFan

@MainActor
@Observable
private final class Counter {
    var value = 0
    var ignored = 0
}

@MainActor
final class ObservationLoopTests: XCTestCase {
    func testRunsAtOnceThenOncePerChangeOfWhatItRead() async {
        let counter = Counter()
        var seen: [Int] = []
        let loop = ObservationLoop { seen.append(counter.value) }
        XCTAssertEqual(seen, [0])

        counter.value = 1
        await settle()
        counter.value = 2
        counter.value = 3
        await settle()
        XCTAssertEqual(seen, [0, 1, 3], "Changes made in one turn count as one")

        counter.ignored = 9
        await settle()
        XCTAssertEqual(seen, [0, 1, 3], "A value the closure never read must not wake it")
        withExtendedLifetime(loop) {}
    }

    func testStopsWithItsOwner() async {
        let counter = Counter()
        var runs = 0
        var loop: ObservationLoop? = ObservationLoop {
            _ = counter.value
            runs += 1
        }
        XCTAssertNotNil(loop)
        loop = nil
        counter.value = 1
        await settle()
        XCTAssertEqual(runs, 1)
    }

    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }
}
