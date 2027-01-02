import AppKit
import SwiftUI
import UnlaggedCore

@MainActor
final class AppModel: ObservableObject {
    let scanner = DiskScanner.standard

    @Published var disk: DiskSpace?
    @Published var clutter: [ClutterGroup] = []
    @Published var clutterScanned = false
    @Published var largeFiles: [CleanItem] = []
    @Published var largeFilesScanned = false
    @Published var apps: [InstalledApp] = []
    @Published var pieces: [CleanItem] = []
    @Published var downloads: [ClutterGroup] = []
    @Published var downloadsScanned = false
    @Published var duplicates: [DuplicateGroup] = []
    @Published var duplicatesScanned = false
    @Published var photos: [DuplicateGroup] = []
    @Published var photosScanned = false
    @Published var photoCopies: [PhotoPrivacy.Cleaned] = []
    @Published var photoCopiesSkipped: [URL] = []
    @Published var photoCopiesFailed: [URL] = []
    @Published var leftovers: [CleanItem] = []
    @Published var leftoversScanned = false
    @Published var background: [BackgroundItem] = []
    @Published var backgroundLoaded = false
    @Published var spaceFolder = DiskScanner.standard.home
    @Published var spaceRoot = DiskScanner.standard.home
    @Published var spaceEntries: [SpaceEntry] = []
    @Published private(set) var history = AppModel.savedHistory()
    @Published var developer = DeveloperScan()
    @Published var simulators: [Simulator] = []
    @Published var developerScanned = false
    @Published var simulatorDeleteFailed = false
    @Published var updates: UpdateReport?
    @Published var lastOpened: [String: Date] = [:]
    @Published var trashSize: Int64?
    @Published var runningTask: String?
    @Published var taskResults: [String: Bool] = [:]
    @Published var browsers: [BrowserData] = []
    @Published var browsersScanned = false
    @Published var permissions: [PermissionGroup]?
    @Published var permissionsLoaded = false
    @Published var safetyFindings: [SafetyFinding]?
    @Published var virusResult: VirusScanner.Outcome?
    @Published var virusFolder: URL?
    @Published var virusDefinitions: VirusScanner.Definitions?
    @Published var cloud = CloudReport()
    @Published var cloudScanned = false
    @Published var cloudProblems = 0
    @Published private(set) var ignored = Set(
        UserDefaults.standard.stringArray(forKey: "ignoredPaths") ?? [])
    @Published var mail: [MailMessage] = []
    @Published var mailFolder = MailFolder.inbox
    @Published var mailScanned = false
    @Published var mailFailed = false
    @Published var mailProblems = 0
    @Published var tabs: [BrowserTab] = []
    @Published var tabsScanned = false
    @Published var tabsFailed: [String] = []
    @Published var networks: [String] = []
    @Published var networksScanned = false
    @Published var networksKept = false
    @Published var mailIndexResult: String?
    @Published var frozen: [NSRunningApplication] = []
    let attention = Attention()
    @Published var health: HealthReport?
    @Published var diskShares: [DiskShare] = []
    @Published var measuringDisk = false
    @Published var battery: BatteryHealth?
    @Published var devices: [ConnectedDevice] = []
    @Published var speed: SpeedResult?
    @Published var testingSpeed = false
    @Published var speedFailed = false
    @Published private(set) var searchFolder: URL?
    @Published var folderRefused = false
    /// Set by the menu bar panel to choose what the main window shows.
    @Published var requestedSection: Section?
    @Published private var lastCheckup =
        UserDefaults.standard.object(forKey: "lastCheckup") as? Date
    @Published var checkupDone = false
    @Published var selection: Set<String> = []
    @Published var busy: String?
    @Published var report: RemovalReport?

    init() {
        attention.startWatchingMemory()
        Task { [weak self] in
            while let self {
                await self.watchForFrozenApps()
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
        Task { [weak self] in
            while let self {
                await self.loadDisk()
                await self.warnIfLowOnSpace()
                await self.sendHelperAlerts()
                try? await Task.sleep(nanoseconds: 300_000_000_000)
            }
        }
    }

    /// Without this, macOS slows background apps down and pop-ups could arrive minutes late.
    private var stayAwake: NSObjectProtocol?

    private func keepWatching(_ on: Bool) {
        if on, stayAwake == nil {
            stayAwake = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching for frozen apps")
        } else if !on, let activity = stayAwake {
            ProcessInfo.processInfo.endActivity(activity)
            stayAwake = nil
        }
    }

    private func watchForFrozenApps() async {
        let settings = UserDefaults.standard
        guard settings.bool(forKey: "frozenAlerts"), FrozenApps.isAllowed else {
            keepWatching(false)
            if !frozen.isEmpty {
                frozen = []
                attention.frozenChanged([])
            }
            return
        }
        keepWatching(true)
        let ids = await FrozenApps.find()
        let found = NSWorkspace.shared.runningApplications
            .filter { ids.contains($0.processIdentifier) }
        if found != frozen { frozen = found }
        attention.frozenChanged(found)
    }

    func forceQuit(_ app: NSRunningApplication) {
        attention.forceQuit(app)
        if attention.problem == nil { frozen.removeAll { $0 == app } }
    }

    func refreshDisk() {
        Task { await loadDisk() }
    }

    /// macOS can take seconds to answer, which would freeze the window if it waited here.
    private func loadDisk() async {
        let home = scanner.home
        disk = await Task.detached { DiskSpace.current(home: home) }.value
    }

    /// Each alert appears at most once a day.
    private func sendHelperAlerts() async {
        let settings = UserDefaults.standard
        guard settings.bool(forKey: "helperAlerts") else { return }
        let home = scanner.home
        let alerts = await Task.detached {
            HelperAlert.find(
                pressure: .current(), trash: TrashBin.size(home: home),
                devices: ConnectedDevice.load(), disks: ExternalDisk.connected())
        }.value
        var sent = settings.dictionary(forKey: "sentAlerts") as? [String: Date] ?? [:]
        sent = sent.filter { Date().timeIntervalSince($0.value) < 86_400 }
        // The pop-up already covers memory, and can do something about it.
        let hasPopup = settings.bool(forKey: "memoryPopup")
        for alert in alerts where sent[alert.id] == nil && !(hasPopup && alert.id == "memory") {
            sent[alert.id] = Date()
            await Reminders.send(alert)
        }
        settings.set(sent, forKey: "sentAlerts")
    }

    private func warnIfLowOnSpace() async {
        let settings = UserDefaults.standard
        let last = settings.object(forKey: "lastSpaceWarning") as? Date
        guard settings.bool(forKey: "warnLowSpace"), let disk,
              LowSpace.shouldWarn(disk, last: last)
        else { return }
        settings.set(Date(), forKey: "lastSpaceWarning")
        await Reminders.warnLowSpace(free: disk.free.fileSize)
    }

    // MARK: Email

    func clearMail() {
        mail = []
        mailScanned = false
        mailFailed = false
        selection = []
    }

    func scanMail() async {
        guard busy == nil else { return }
        clearMail()
        let folder = mailFolder
        guard let found = await scan("Reading Mail. Large mailboxes take a while…", { _ in
            MailBridge.list(folder)
        }) else { return }
        mail = found ?? []
        mailFailed = found == nil
        mailScanned = found != nil
    }

    func deleteMail(_ messages: [MailMessage]) async {
        let folder = mailFolder
        guard let deleted = await scan("Deleting messages…", { _ in
            MailBridge.delete(messages, from: folder)
        }) else { return }
        mail.removeAll { deleted.contains($0.id) }
        mailProblems = messages.count - deleted.count
        selection = []
    }

    // MARK: Tabs, networks and Mail's index

    func scanTabs() async {
        let open = TabBridge.browsers.map(\.id).filter { isRunning(bundleID: $0) }
        guard let report = await scan("Asking your browsers…", { _ in
            TabBridge.list(open)
        }) else { return }
        tabs = report?.tabs ?? []
        let failed = report?.failed ?? open
        tabsFailed = TabBridge.browsers.filter { failed.contains($0.id) }.map(\.name)
        tabsScanned = true
        selection = []
    }

    func closeTabs(_ chosen: [BrowserTab]) async {
        guard await scan("Closing tabs…", { _ in TabBridge.close(chosen) }) != nil else { return }
        // Positions shift when tabs close, so read them afresh.
        await scanTabs()
    }

    func loadNetworks() async {
        guard let found = await scan("Reading saved networks…", { _ in SavedWiFi.list() })
        else { return }
        networks = found ?? []
        networksScanned = true
        networksKept = false
        selection = []
    }

    func forgetNetworks(_ names: [String]) async {
        guard await scan("Forgetting networks…", { _ in SavedWiFi.remove(names) }) != nil
        else { return }
        await loadNetworks()
        networksKept = names.contains { networks.contains($0) }
    }

    func tidyMailIndex() async {
        guard !isRunning(bundleID: "com.apple.mail") else {
            mailIndexResult = "Quit Mail first, then try again."
            return
        }
        mailIndexResult = nil
        guard let outcome = await scan("Tidying Mail's index…", {
            MailIndex.tidy(home: $0.home)
        }) else { return }
        switch outcome {
        case .done(let saved): mailIndexResult = "Done. The index is \(saved.fileSize) smaller."
        case .noAccess: mailIndexResult = "No index found. Unlagged needs Full Disk Access to see it."
        case .failed: mailIndexResult = "The index couldn't be tidied, so it was left as it was."
        }
    }

    // MARK: Health

    func refreshHealth() async {
        await loadDisk()
        let found = await Task.detached { (BatteryHealth.load(), ConnectedDevice.load()) }.value
        battery = found.0
        devices = found.1
        health = HealthReport.judge(
            disk: disk, pressure: .current(), heat: ProcessInfo.processInfo.thermalState,
            battery: battery)
    }

    func measureDisk() async {
        guard !measuringDisk, let used = disk?.used else { return }
        measuringDisk = true
        let scanner = self.scanner
        diskShares = await Task.detached { scanner.diskShares(used: used) }.value
        measuringDisk = false
        await measureTrash()
    }

    func testSpeed() async {
        guard !testingSpeed else { return }
        testingSpeed = true
        speedFailed = false
        let result = await Task.detached { SpeedResult.measure() }.value
        if let result { speed = result }
        speedFailed = result == nil
        testingSpeed = false
    }

    /// Built from what scans have already found. Most useful first.
    var suggestions: [Suggestion] {
        var found: [Suggestion] = []
        func size(_ groups: [ClutterGroup]) -> Int64 { groups.reduce(Int64(0)) { $0 + $1.bytes } }
        if let last = lastCheckup, Date().timeIntervalSince(last) < 14 * 86_400 {} else {
            found.append(Suggestion(
                section: .overview, title: "Run a check-up",
                detail: "It's been a while, or you haven't run one yet."))
        }
        if let disk, disk.total > 0, Double(disk.free) / Double(disk.total) < 0.15 {
            found.append(Suggestion(
                section: .space, title: "See what's filling your disk",
                detail: "\(disk.free.fileSize) is left."))
        }
        let caches = size(clutter)
        if caches > 1_000_000_000 {
            found.append(Suggestion(
                section: .clutter, title: "Review caches and logs",
                detail: "\(caches.fileSize) found."))
        }
        let old = size(downloads)
        if old > 200_000_000 {
            found.append(Suggestion(
                section: .downloads, title: "Sort through old downloads",
                detail: "\(old.fileSize) found."))
        }
        if let count = updates?.updates.count, count > 0 {
            found.append(Suggestion(
                section: .updates, title: "Update \(counted(count, "app"))",
                detail: "Updates often fix security problems."))
        }
        if let count = safetyFindings?.count, count > 0 {
            found.append(Suggestion(
                section: .safety, title: "Look at \(counted(count, "safety note"))",
                detail: "These aren't proof of a problem."))
        }
        if health?.reasons.contains(where: { $0.contains("emory") }) == true {
            found.append(Suggestion(
                section: .monitor, title: "See what's using memory",
                detail: "Quitting apps you don't need will help."))
        }
        return found
    }

    // MARK: Folder to search

    func chooseSearchFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = scanner.home
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        if folder.path == scanner.home.path {
            setSearchFolder(nil)
        } else if scanner.isInsideHome(folder) {
            setSearchFolder(folder)
        } else {
            folderRefused = true
        }
    }

    /// Clears old results so the list always matches the folder shown.
    func setSearchFolder(_ folder: URL?) {
        searchFolder = folder
        folderRefused = false
        largeFiles = []
        largeFilesScanned = false
        duplicates = []
        duplicatesScanned = false
        photos = []
        photosScanned = false
        selection = []
    }

    // MARK: History

    var totalMoved: Int64 { history.reduce(Int64(0)) { $0 + $1.bytes } }

    private static func kind(_ scope: SafetyGuard.Scope) -> String {
        switch scope {
        case .clutter: return "Caches and logs"
        case .largeFiles: return "Your files"
        case .downloads: return "Downloads"
        case .developer: return "Developer files"
        case .uninstall, .leftovers: return "Apps"
        case .backgroundItems: return "Background items"
        case .privacy: return "Browser data"
        }
    }

    private static func savedHistory() -> [CleanRecord] {
        guard let data = UserDefaults.standard.data(forKey: "history") else { return [] }
        return (try? JSONDecoder().decode([CleanRecord].self, from: data)) ?? []
    }

    func clearHistory() { save([]) }

    private func save(_ records: [CleanRecord]) {
        history = records
        UserDefaults.standard.set(try? JSONEncoder().encode(records), forKey: "history")
    }

    func chooseSpaceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Measure"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        spaceRoot = folder
        Task { await measure(folder) }
    }

    func scanClutter() async {
        guard busy == nil else { return }
        busy = "Measuring caches and logs…"
        let scanner = self.scanner
        let groups = await Task.detached(priority: .userInitiated) {
            scanner.scanClutter()
        }.value
        clutter = kept(groups)
        clutterScanned = true
        selectClutterDefaults()
        busy = nil
    }

    func scanLargeFiles(minimumBytes: Int64) async {
        guard busy == nil else { return }
        busy = "Looking through your folders…"
        let scanner = self.scanner
        let folder = searchFolder
        let files = await Task.detached(priority: .userInitiated) {
            scanner.scanLargeFiles(minimumBytes: minimumBytes, within: folder)
        }.value
        largeFiles = kept(files)
        largeFilesScanned = true
        selection = []
        busy = nil
    }

    func selectClutterDefaults() {
        selection = Set(clutter.filter(\.selectedByDefault).flatMap(\.items).map(\.id))
    }

    /// Runs one job off the main thread, showing a message meanwhile.
    private func scan<Value: Sendable>(
        _ message: String, _ work: @escaping @Sendable (DiskScanner) -> Value
    ) async -> Value? {
        guard busy == nil else { return nil }
        busy = message
        defer { busy = nil }
        let scanner = self.scanner
        return await Task.detached(priority: .userInitiated) { work(scanner) }.value
    }

    func scanDownloads() async {
        guard let found = await scan("Checking Downloads…", { $0.scanDownloads() }) else { return }
        downloads = kept(found)
        downloadsScanned = true
        selection = []
    }

    func scanDuplicates() async {
        let folder = searchFolder
        guard let found = await scan("Comparing files…", {
            $0.scanDuplicates(within: folder)
        }) else { return }
        duplicates = kept(found)
        duplicatesScanned = true
        selection = []
    }

    func scanPhotos() async {
        let folder = searchFolder
        guard let found = await scan("Comparing photos…", {
            $0.scanSimilarPhotos(within: folder)
        }) else { return }
        photos = kept(found)
        photosScanned = true
        selection = []
    }

    /// Writes copies of the chosen photos without the details that say where
    /// and with what they were taken. The originals are left alone.
    func cleanPhotos(_ items: [CleanItem]) async {
        guard busy == nil, !items.isEmpty else { return }
        photoCopies = []
        photoCopiesSkipped = []
        photoCopiesFailed = []
        let batch = await scan("Copying \(counted(items.count, "photo")) without private details…") { _ in
            PhotoPrivacy.cleanAll(items.map(\.url))
        }
        photoCopies = batch?.copies ?? []
        photoCopiesSkipped = batch?.skipped ?? []
        photoCopiesFailed = batch?.failed ?? []
    }

    func scanLeftovers() async {
        guard let found = await scan("Looking for leftovers…", { $0.scanLeftovers() }) else { return }
        leftovers = kept(found)
        leftoversScanned = true
        selection = []
    }

    func scanDeveloper() async {
        guard let found = await scan("Looking through your projects…", {
            ($0.scanDeveloper(), SimulatorStore.load(home: $0.home))
        }) else { return }
        developer = DeveloperScan(
            projects: kept(found.0.projects), shared: kept(found.0.shared))
        simulators = found.1
        developerScanned = true
        selection = []
    }

    func delete(_ chosen: [Simulator]) async {
        guard let deleted = await scan("Deleting simulators…", { _ in
            SimulatorStore.delete(chosen)
        }) else { return }
        simulators.removeAll { deleted.contains($0.id) }
        selection.subtract(deleted)
        simulatorDeleteFailed = deleted.count < chosen.count
        refreshDisk()
    }

    func loadBackground() async {
        let scanner = self.scanner
        background = await Task.detached { scanner.backgroundItems() }.value
        backgroundLoaded = true
    }

    func measure(_ folder: URL) async {
        guard let found = await scan("Measuring folders…", { $0.measure(folder) }) else { return }
        spaceFolder = folder
        spaceEntries = found
    }

    /// Looks everywhere quick and changes nothing.
    func runCheckup() async {
        await scanClutter()
        await scanDownloads()
        await scanLeftovers()
        await loadBackground()
        await scanSafety()
        await refreshHealth()
        checkupDone = true
        lastCheckup = Date()
        UserDefaults.standard.set(lastCheckup, forKey: "lastCheckup")
    }

    func openLoginItems() {
        let address = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    func loadApps() async {
        let scanner = self.scanner
        let found = await Task.detached(priority: .userInitiated) { () -> ([InstalledApp], [String: Date]) in
            let apps = scanner.installedApps()
            var opened: [String: Date] = [:]
            for app in apps { opened[app.id] = app.lastOpened }
            return (apps, opened)
        }.value
        apps = found.0
        lastOpened = found.1
    }

    func scanCloud() async {
        guard let found = await scan("Checking cloud folders…", { $0.scanCloud() }) else { return }
        cloud = found
        cloud.files = kept(found.files)
        cloudScanned = true
        selection = []
    }

    func removeLocalCopies(_ items: [CleanItem]) async {
        guard let result = await scan("Removing local copies…", {
            $0.removeLocalCopies(items)
        }) else { return }
        cloud.files.removeAll { result.movedPaths.contains($0.id) }
        selection.subtract(result.movedPaths)
        cloudProblems = result.failures.count
        refreshDisk()
    }

    // MARK: Ignore list

    func ignore(_ item: CleanItem) {
        saveIgnored(ignored.union([item.id]))
        clutter = kept(clutter)
        downloads = kept(downloads)
        duplicates = kept(duplicates)
        photos = kept(photos)
        developer = DeveloperScan(
            projects: kept(developer.projects), shared: kept(developer.shared))
        leftovers = kept(leftovers)
        largeFiles = kept(largeFiles)
        cloud.files = kept(cloud.files)
        selection.remove(item.id)
    }

    func stopIgnoring(_ path: String) { saveIgnored(ignored.subtracting([path])) }

    private func saveIgnored(_ paths: Set<String>) {
        ignored = paths
        UserDefaults.standard.set(paths.sorted(), forKey: "ignoredPaths")
    }

    private func kept(_ items: [CleanItem]) -> [CleanItem] {
        items.filter { !IgnoreList.covers($0.id, ignored) }
    }

    private func kept(_ groups: [ClutterGroup]) -> [ClutterGroup] {
        Self.without(Set(groups.flatMap(\.items).map(\.id).filter {
            IgnoreList.covers($0, ignored)
        }), groups)
    }

    private func kept(_ groups: [DuplicateGroup]) -> [DuplicateGroup] {
        Self.without(Set(groups.flatMap(\.copies).map(\.id).filter {
            IgnoreList.covers($0, ignored)
        }), groups)
    }

    func scanBrowsers() async {
        guard let found = await scan("Looking for browser data…", { $0.scanBrowsers() }) else { return }
        browsers = found
        browsersScanned = true
        selection = []
    }

    func loadPermissions() async {
        let home = scanner.home
        permissions = await Task.detached { PermissionReader.load(home: home) }.value
        permissionsLoaded = true
    }

    func scanSafety() async {
        guard let found = await scan("Checking apps…", { $0.scanSafety() }) else { return }
        safetyFindings = found
    }

    func scanForViruses() async {
        await scanForViruses(in: scanner.home.appendingPathComponent("Downloads"))
    }

    /// ClamAV can scan any folder the person picks. Reports only.
    func scanForViruses(in folder: URL) async {
        virusResult = nil
        virusFolder = folder
        virusResult = await scan("Scanning \(folder.lastPathComponent). This can take a while…") { _ in
            VirusScanner.scan(folder)
        }
        await loadVirusDefinitions()
    }

    /// Reads the definitions' age once, so redrawing the view doesn't touch the disk.
    func loadVirusDefinitions() async {
        virusDefinitions = await Task.detached { VirusScanner.definitions() }.value
    }

    /// Asks for a folder, then scans it with ClamAV.
    func chooseFolderForVirusScan() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Scan"
        panel.message = "Choose a folder to scan with ClamAV"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Task { await scanForViruses(in: folder) }
    }

    func openPrivacySettings(_ page: String) {
        let address = "x-apple.systempreferences:com.apple.preference.security?\(page)"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    func checkUpdates() async {
        guard busy == nil else { return }
        busy = "Asking for the latest versions…"
        defer { busy = nil }
        await loadApps()
        updates = await UpdateChecker().check(apps)
    }

    func run(_ task: MaintenanceTask) async {
        await perform(task.id, "Running: \(task.title)") { task.run() }
    }

    func emptyTrash() async {
        await perform("trash", "Emptying the Trash…") { TrashBin.empty() }
        await measureTrash()
    }

    func measureTrash() async {
        let home = scanner.home
        trashSize = await Task.detached { TrashBin.size(home: home) }.value
    }

    private func perform(
        _ id: String, _ message: String, _ work: @escaping @Sendable () -> Bool
    ) async {
        guard busy == nil else { return }
        runningTask = id
        taskResults[id] = nil
        let worked = await scan(message) { _ in work() }
        taskResults[id] = worked
        runningTask = nil
        refreshDisk()
    }

    func inspect(_ app: InstalledApp) async {
        pieces = []
        selection = []
        let scanner = self.scanner
        let found = await Task.detached(priority: .userInitiated) {
            scanner.pieces(of: app)
        }.value
        // The user may have picked another app while this one was measured.
        guard !Task.isCancelled else { return }
        pieces = found
        // Folders matched only by name could be shared, so they start unticked.
        selection = Set(found.filter { $0.name != app.name }.map(\.id))
    }

    func isRunning(_ app: InstalledApp) -> Bool { isRunning(bundleID: app.bundleID) }

    func isRunning(bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    func remove(_ items: [CleanItem], scope: SafetyGuard.Scope) async {
        guard busy == nil, !items.isEmpty else { return }
        busy = "Moving to Trash…"
        let remover = Remover(safety: scanner.safety)
        let result = await Task.detached(priority: .userInitiated) {
            remover.moveToTrash(items, scope: scope)
        }.value

        let gone = result.movedPaths
        clutter = Self.without(gone, clutter)
        downloads = Self.without(gone, downloads)
        duplicates = Self.without(gone, duplicates)
        photos = Self.without(gone, photos)
        developer.projects.removeAll { gone.contains($0.id) }
        developer.shared.removeAll { gone.contains($0.id) }
        browsers = browsers.compactMap { data in
            let files = data.files.filter { !gone.contains($0.id) }
            return files.isEmpty ? nil : BrowserData(
                browser: data.browser, bundleID: data.bundleID, kind: data.kind, files: files)
        }
        leftovers.removeAll { gone.contains($0.id) }
        background.removeAll { gone.contains($0.id) }
        largeFiles.removeAll { gone.contains($0.id) }
        pieces.removeAll { gone.contains($0.id) }
        apps.removeAll { gone.contains($0.id) }
        selection.subtract(gone)
        report = result
        if !gone.isEmpty {
            save(history + [CleanRecord(
                date: Date(), items: gone.count, bytes: result.movedBytes, kind: Self.kind(scope))])
        }
        busy = nil
        refreshDisk()
    }

    private static func without(_ gone: Set<String>, _ groups: [ClutterGroup]) -> [ClutterGroup] {
        groups.map { group in
            ClutterGroup(
                id: group.id, title: group.title, detail: group.detail, symbol: group.symbol,
                selectedByDefault: group.selectedByDefault,
                items: group.items.filter { !gone.contains($0.id) })
        }.filter { !$0.items.isEmpty }
    }

    private static func without(
        _ gone: Set<String>, _ groups: [DuplicateGroup]
    ) -> [DuplicateGroup] {
        groups
            .map { group in
                DuplicateGroup(id: group.id, copies: group.copies.filter { !gone.contains($0.id) })
            }
            .filter { $0.copies.count > 1 }
    }

    func reveal(_ item: CleanItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func openTrash() {
        NSWorkspace.shared.open(scanner.home.appendingPathComponent(".Trash"))
    }
}

extension Int64 {
    var fileSize: String {
        self == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
