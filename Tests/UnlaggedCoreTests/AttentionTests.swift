import XCTest
@testable import UnlaggedCore

final class AttentionTests: XCTestCase {
    func testWaitingHidesAnAppUntilItRecovers() {
        var gate = AttentionGate()
        XCTAssertEqual(gate.visible(frozen: [1, 2]), [1, 2])
        gate.wait(for: [1])
        XCTAssertEqual(gate.visible(frozen: [1, 2]), [2])
        XCTAssertEqual(gate.visible(frozen: [1]), [])
        // It recovered, then froze again.
        XCTAssertEqual(gate.visible(frozen: []), [])
        XCTAssertEqual(gate.visible(frozen: [1]), [1])
    }

    func testMemoryStaysQuietForHalfAnHour() {
        var gate = AttentionGate()
        let now = Date()
        XCTAssertTrue(gate.allowsMemory(now: now))
        gate.quietMemory(now: now)
        XCTAssertFalse(gate.allowsMemory(now: now.addingTimeInterval(1_799)))
        XCTAssertTrue(gate.allowsMemory(now: now.addingTimeInterval(1_800)))
    }

    func testSuggestsOnlyLargeAppsThatMayBeQuit() {
        func app(_ name: String, _ memory: Int64) -> AppUsage {
            AppUsage(path: "/Applications/\(name).app", name: name, processor: 0, memory: memory)
        }
        let all = [
            app("Small", 50_000_000), app("Medium", 400_000_000), app("System", 9_000_000_000),
            app("Large", 2_000_000_000), app("Third", 500_000_000), app("Fourth", 350_000_000),
        ]
        let allowed = Set(all.map(\.path)).subtracting(["/Applications/System.app"])
        XCTAssertEqual(
            AppUsage.heaviest(all, among: allowed).map(\.name), ["Large", "Third", "Medium"])
        XCTAssertEqual(AppUsage.heaviest(all, among: []), [])
    }
}
