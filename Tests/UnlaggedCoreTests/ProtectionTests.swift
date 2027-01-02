import SQLite3
import XCTest
@testable import UnlaggedCore

final class ProtectionTests: XCTestCase {
    var home: URL!
    var scanner: DiskScanner!
    let support = "Library/Application Support"

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        scanner = DiskScanner(home: home, applications: [home.appendingPathComponent("Applications")])
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    func write(_ path: String) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 5_000).write(to: url)
    }

    func testFindsBrowserDataAcrossProfiles() throws {
        try write("\(support)/Google/Chrome/Default/History")
        try write("\(support)/Google/Chrome/Profile 2/History")
        try write("\(support)/Google/Chrome/Default/Network/Cookies")
        try write("\(support)/Google/Chrome/Default/Bookmarks")
        try write("\(support)/Firefox/Profiles/a.default/cookies.sqlite")
        try write("\(support)/Firefox/Profiles/a.default/places.sqlite")
        let found = scanner.scanBrowsers()
        XCTAssertEqual(found.map(\.id), [
            "com.google.Chrome History", "com.google.Chrome Cookies", "org.mozilla.firefox Cookies",
        ])
        XCTAssertEqual(found[0].files.count, 2)
    }

    func testBookmarksAndPasswordsAreProtected() {
        func allows(_ path: String) -> Bool {
            scanner.safety.allows(home.appendingPathComponent(path), scope: .privacy)
        }
        XCTAssertTrue(allows("\(support)/Google/Chrome/Default/History"))
        XCTAssertTrue(allows("Library/Safari/History.db"))
        XCTAssertFalse(allows("\(support)/Google/Chrome/Default/Bookmarks"))
        XCTAssertFalse(allows("\(support)/Google/Chrome/Default/Login Data"))
        XCTAssertFalse(allows("\(support)/Google/Chrome/Default"))
        XCTAssertFalse(allows("\(support)/Google/Chrome/Other/History"))
        XCTAssertFalse(allows("\(support)/Firefox/Profiles/a/places.sqlite"))
        XCTAssertFalse(allows("Library/Safari/Bookmarks.plist"))
    }

    func testReadsAllowedPermissionsOnly() throws {
        let url = home.appendingPathComponent("permissions.db")
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &database), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(database, """
            CREATE TABLE access (service TEXT, client TEXT, auth_value INTEGER);
            INSERT INTO access VALUES ('kTCCServiceCamera', 'com.example.video', 2);
            INSERT INTO access VALUES ('kTCCServiceCamera', 'com.example.denied', 0);
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(database)
        let groups = PermissionReader.load(databases: [url])
        XCTAssertEqual(groups?.first { $0.title == "Camera" }?.allowed, ["com.example.video"])
        XCTAssertNil(PermissionReader.load(databases: [home.appendingPathComponent("none.db")]))
    }

    func testChecksSignatures() throws {
        XCTAssertEqual(Signature.check(URL(fileURLWithPath: "/bin/ls")), .identified)
        XCTAssertTrue(Signature.isApple(URL(fileURLWithPath: "/bin/ls")))
        try write("plain")
        XCTAssertFalse(Signature.isApple(home.appendingPathComponent("plain")))
    }

    func testFlagsOddBackgroundItems() {
        func item(_ label: String, _ program: String) -> BackgroundItem {
            BackgroundItem(
                url: home.appendingPathComponent("\(label).plist"), label: label,
                program: program, programMissing: false, removable: true)
        }
        let findings = scanner.scanSafety(apps: [], background: [
            item("com.apple.real", "/bin/ls"),
            item("com.example.hidden", "/Users/someone/.cache/run"),
            item("com.example.temporary", "/tmp/run"),
        ])
        XCTAssertEqual(findings.map(\.title), ["com.example.hidden", "com.example.temporary"])
    }

    func testReadsVirusScannerResults() {
        guard case .clean = VirusScanner.outcome(status: 0, output: Data()) else { return XCTFail() }
        guard case .failed = VirusScanner.outcome(status: 2, output: Data()) else { return XCTFail() }
        guard case .found(let names) = VirusScanner.outcome(
            status: 1, output: Data("/a/file: Test-Name FOUND\n".utf8)) else { return XCTFail() }
        XCTAssertEqual(names, ["/a/file: Test-Name"])
    }

    func testReportsHowOldTheVirusDefinitionsAre() throws {
        let folder = home.appendingPathComponent("clamav")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertEqual(VirusScanner.definitions(in: [folder]), .missing)

        let daily = folder.appendingPathComponent("daily.cvd")
        try Data("database".utf8).write(to: daily)
        let now = Date()
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-2 * 86_400)], ofItemAtPath: daily.path)
        XCTAssertEqual(VirusScanner.definitions(in: [folder], now: now), .current(age: 2))

        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-12 * 86_400)], ofItemAtPath: daily.path)
        XCTAssertEqual(VirusScanner.definitions(in: [folder], now: now), .stale(age: 12))
    }

    func testVirusScannerExitCodesTellScriptsWhatHappened() {
        XCTAssertEqual(VirusScanner.Outcome.clean.exitCode, 0)
        XCTAssertEqual(VirusScanner.Outcome.found(["/a/file: Test-Name"]).exitCode, 1)
        XCTAssertEqual(VirusScanner.Outcome.failed.exitCode, 2)
    }
}
