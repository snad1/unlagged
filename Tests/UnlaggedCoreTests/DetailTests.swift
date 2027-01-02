import XCTest
@testable import UnlaggedCore

final class DetailTests: XCTestCase {
    func testAddsHelpersToTheirApp() {
        let list = ProcessMeter.parse("""
          10  1  10.0  1000 /Applications/Web View.app/Contents/MacOS/Web View
          11  1  20.0  3000 /Applications/Web View.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper
          12  1   5,0   500 /Applications/Notes.app/Contents/MacOS/Notes
          13  1  50.0  9000 /usr/libexec/something
        """)
        let apps = AppUsage.group(list)
        XCTAssertEqual(apps.map(\.name), ["Web View", "Notes"])
        XCTAssertEqual(apps[0].processor, 30)
        XCTAssertEqual(apps[0].memory, 4_000 * 1024)
        XCTAssertEqual(apps[0].processes, 2)
        XCTAssertEqual(apps[1].processor, 5)
    }

    func testCountsToolsTowardTheAppThatStartedThem() {
        let apps = AppUsage.group(ProcessMeter.parse("""
          10  1  0.0  1000 /Applications/Editor.app/Contents/MacOS/Editor
          11 10  0.0  2000 /bin/zsh
          12 11  0.0  4000 /opt/homebrew/bin/node
          20 21  0.0  8000 /usr/local/bin/loop
          21 20  0.0  8000 /usr/local/bin/loop
        """))
        XCTAssertEqual(apps.map(\.name), ["Editor"])
        XCTAssertEqual(apps.first?.memory, 7_000 * 1024)
    }

    func testListsLargeBackgroundProgramsByThemselves() {
        let apps = AppUsage.group(ProcessMeter.parse("""
          10  1  0.0  3000000 /System/Library/Frameworks/Virtualization.framework/com.apple.Virtualization.VirtualMachine
          11  1  0.0  1000 /usr/libexec/small
        """))
        XCTAssertEqual(apps.map(\.name), ["Virtual machine"])
    }

    /// Checks our reading of this test's own processor time against the standard library's.
    func testMeasuresProcessorTimeAndMemory() throws {
        let end = Date().addingTimeInterval(0.5)
        var total = 0.0
        while Date() < end { total += sqrt(Double.random(in: 1...2)) }
        XCTAssertGreaterThan(total, 0)
        let found = try XCTUnwrap(ProcessMeter.detail(getpid()))
        var usage = rusage()
        XCTAssertEqual(getrusage(RUSAGE_SELF, &usage), 0)
        let expected = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        XCTAssertEqual(found.seconds, expected, accuracy: max(0.3, expected * 0.2))
        XCTAssertGreaterThan(found.memory, 1_000_000)
        XCTAssertNil(ProcessMeter.detail(-1))
    }

    func testReadsThisMac() {
        XCTAssertFalse(MacInfo.chip.isEmpty)
        XCTAssertLessThan(MacInfo.started ?? .distantFuture, Date())
        XCTAssertGreaterThanOrEqual(MacInfo.swapUsed, 0)
        let monitor = SystemMonitor()
        _ = monitor.read()
        Thread.sleep(forTimeInterval: 0.3)
        let reading = monitor.read()
        XCTAssertLessThanOrEqual(reading.system, reading.processor)
        XCTAssertEqual(
            reading.memoryApps + reading.memoryWired + reading.memoryCompressed, reading.memoryUsed)
        XCTAssertLessThanOrEqual(reading.memoryUsed + reading.memoryCached, reading.memoryTotal)
        XCTAssertEqual(MacInfo.load.count, 3)
        XCTAssertGreaterThan(MacInfo.cores, 0)
    }

    func testRatesWiFiSecurity() {
        XCTAssertEqual(WiFiSafety.rate(0), .open)
        XCTAssertEqual(WiFiSafety.rate(3), .outdated)
        XCTAssertEqual(WiFiSafety.rate(11), .good)
        XCTAssertEqual(WiFiSafety.rate(Int.max), .unknown)
    }

    func testDiskSharesAddUpToUsedSpace() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent("Movies")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 50_000).write(to: folder.appendingPathComponent("a"))
        let shares = DiskScanner(home: home, applications: []).diskShares(used: 1_000_000)
        XCTAssertEqual(shares.map(\.name), ["Movies", "macOS and everything else"])
        XCTAssertEqual(shares.reduce(Int64(0)) { $0 + $1.bytes }, 1_000_000)
    }
}
