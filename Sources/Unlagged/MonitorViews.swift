import AppKit
import ServiceManagement
import SwiftUI
import UnlaggedCore

@MainActor
final class MonitorModel: ObservableObject {
    private struct Snapshot {
        var reading = SystemReading()
        var ready = false
        var apps: [AppUsage] = []
        var disks: [ExternalDisk] = []
        var wifi: WiFiSafety?
        var load: [Double] = []
        var samples: [Sample] = []
    }

    /// Published as one value, so each reading redraws the screen once.
    @Published private var now = Snapshot()
    var reading: SystemReading { now.reading }
    var ready: Bool { now.ready }
    var apps: [AppUsage] { now.apps }
    var disks: [ExternalDisk] { now.disks }
    var wifi: WiFiSafety? { now.wifi }
    var load: [Double] { now.load }
    /// The last few minutes, oldest first.
    var samples: [Sample] { now.samples }
    private let monitor = SystemMonitor()
    private let meter = ProcessMeter()

    /// Runs only while something on screen is showing the numbers.
    func watch() async {
        _ = monitor.read()
        try? await Task.sleep(nanoseconds: 500_000_000)
        while !Task.isCancelled {
            let meter = self.meter
            let found = await Task.detached(priority: .utility) {
                (meter.read(), ExternalDisk.connected(), WiFiSafety.current())
            }.value
            let reading = monitor.read()
            var next = now
            next.reading = reading
            next.ready = true
            next.apps = found.0
            next.disks = found.1
            next.wifi = found.2
            next.load = MacInfo.load
            next.samples = Array((next.samples + [Sample(
                date: Date(), apps: max(0, reading.processor - reading.system),
                system: reading.system, down: Double(reading.downloading),
                up: Double(reading.uploading))]).suffix(60))
            now = next
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }
}

// MARK: iCloud Drive

struct CloudView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirming = false

    private var chosen: [CleanItem] {
        model.cloud.files.filter { model.selection.contains($0.id) }
    }
    private var chosenSize: String { chosen.reduce(Int64(0)) { $0 + $1.bytes }.fileSize }

    var body: some View {
        VStack(spacing: 0) {
            if model.cloud.files.isEmpty && model.cloud.otherServices.isEmpty {
                EmptyState(
                    title: model.cloudScanned ? "Nothing to free up" : "Free up cloud files",
                    message: model.cloudScanned
                        ? "No files over 10 MB are stored both here and in the cloud."
                        : "Finds files in iCloud Drive, Google Drive, OneDrive or Dropbox that also take up space here.",
                    action: "Scan") { Task { await model.scanCloud() } }
            } else {
                List {
                    if !model.cloud.files.isEmpty {
                        SwiftUI.Section("Stored here and in the cloud") {
                            ForEach(model.cloud.files) { ItemRow(item: $0, showsFolder: true) }
                        }
                    }
                    if !model.cloud.otherServices.isEmpty {
                        SwiftUI.Section("Space used by other services") {
                            ForEach(model.cloud.otherServices) { item in
                                HStack {
                                    Text(item.name)
                                    Spacer()
                                    Text(item.bytes.fileSize).foregroundStyle(.secondary)
                                    Button("Show in Finder") { model.reveal(item) }
                                }
                            }
                        }
                    }
                }
                Divider()
                HStack(spacing: 12) {
                    if let busy = model.busy {
                        ProgressView().controlSize(.small)
                        Text(busy)
                    } else {
                        Text("\(chosen.count) selected, \(chosenSize)").monospacedDigit()
                    }
                    Spacer()
                    Button("Scan again") { Task { await model.scanCloud() } }
                        .disabled(model.busy != nil)
                    Button("Remove local copies") { confirming = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(chosen.isEmpty || model.busy != nil)
                }
                .padding(14)
            }
        }
        .navigationTitle("Cloud files")
        .confirmationDialog(
            "Remove local copies of \(counted(chosen.count, "file")) (\(chosenSize))?",
            isPresented: $confirming
        ) {
            Button("Remove local copies") {
                let items = chosen
                Task { await model.removeLocalCopies(items) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The files stay in the cloud. You'll need the internet to open them again.")
        }
        .alert("Some copies weren't removed", isPresented: Binding(
            get: { model.cloudProblems > 0 }, set: { if !$0 { model.cloudProblems = 0 } }
        )) {
            Button("OK") {}
        } message: {
            Text("\(model.cloudProblems) files may still be uploading or in use. Try again later.")
        }
    }
}

// MARK: Settings

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("showMenuBar") private var showMenuBar = true
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @AppStorage("weeklyReminder") private var weeklyReminder = false
    @AppStorage("warnLowSpace") private var warnLowSpace = false
    @AppStorage("helperAlerts") private var helperAlerts = false
    @AppStorage("frozenAlerts") private var frozenAlerts = false
    @AppStorage("memoryPopup") private var memoryPopup = false
    @AppStorage("menuBarFreeSpace") private var menuBarFreeSpace = false
    @State private var noticesBlocked = false

    var body: some View {
        Form {
            Toggle("Show Unlagged in the menu bar", isOn: $showMenuBar)
            Toggle("Show free space beside the icon", isOn: $menuBarFreeSpace)
                .disabled(!showMenuBar)
            Toggle("Open Unlagged when I log in", isOn: Binding(
                get: { opensAtLogin }, set: setOpensAtLogin))
            if let loginProblem {
                Text(loginProblem).font(.caption).foregroundStyle(.secondary)
            }
            SwiftUI.Section("Pop-ups") {
                Toggle("When an app stops responding", isOn: Binding(
                    get: { frozenAlerts }, set: setFrozenAlerts))
                if frozenAlerts && !FrozenApps.isAllowed {
                    Text("Turn on Unlagged in System Settings, Privacy & Security, Accessibility.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("When memory has nearly run out", isOn: $memoryPopup)
                Text("Pop-ups let you wait or close an app. Nothing closes unless you choose it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SwiftUI.Section("Notifications") {
                Toggle("Remind me to run a check-up every Monday", isOn: Binding(
                    get: { weeklyReminder }, set: setWeekly))
                Toggle("Warn me when less than 10% of the disk is free", isOn: Binding(
                    get: { warnLowSpace }, set: setLowSpace))
                Toggle("Warn me about memory, a full Trash, device batteries and external disks",
                       isOn: Binding(get: { helperAlerts }, set: setHelperAlerts))
                Text(noticesBlocked
                     ? "Allow notifications for Unlagged in System Settings first."
                     : "Warnings and pop-ups work while Unlagged is open or in the menu bar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SwiftUI.Section("Cleaning history") {
                if model.history.isEmpty {
                    Text("Nothing moved to the Trash yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(model.history.suffix(8).reversed()) { record in
                        LabeledContent(
                            record.date.formatted(date: .abbreviated, time: .shortened),
                            value: "\(counted(record.items, "item")), \(record.bytes.fileSize)")
                    }
                    Button("Clear history") { model.clearHistory() }
                }
            }
            SwiftUI.Section("Ignored files and folders") {
                if model.ignored.isEmpty {
                    Text("Right-click any item in a scan and choose Always ignore.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.ignored.sorted(), id: \.self) { path in
                    HStack {
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle).help(path)
                        Spacer()
                        Button("Stop ignoring") { model.stopIgnoring(path) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 560)
    }

    private func setWeekly(_ on: Bool) {
        weeklyReminder = on
        Task {
            let worked = await Reminders.setWeekly(on)
            noticesBlocked = !worked
            if !worked { weeklyReminder = false }
        }
    }

    private func setHelperAlerts(_ on: Bool) {
        helperAlerts = on
        guard on else { return }
        Task {
            let allowed = await Reminders.askPermission()
            noticesBlocked = !allowed
            if !allowed { helperAlerts = false }
        }
    }

    private func setFrozenAlerts(_ on: Bool) {
        frozenAlerts = on
        if on && !FrozenApps.isAllowed { FrozenApps.askForAccess() }
    }

    private func setLowSpace(_ on: Bool) {
        warnLowSpace = on
        guard on else { return }
        Task {
            let allowed = await Reminders.askPermission()
            noticesBlocked = !allowed
            if !allowed { warnLowSpace = false }
        }
    }

    private func setOpensAtLogin(_ on: Bool) {
        loginProblem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginProblem = "macOS didn't allow this. Try moving Unlagged to Applications first."
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

extension Int64 {
    var memorySize: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .memory) }
}
