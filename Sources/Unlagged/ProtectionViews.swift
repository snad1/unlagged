import AppKit
import SwiftUI
import UnlaggedCore

// MARK: Browser privacy

struct PrivacyView: View {
    @EnvironmentObject var model: AppModel

    private var chosen: [CleanItem] {
        model.browsers
            .filter { model.selection.contains($0.id) && !model.isRunning(bundleID: $0.bundleID) }
            .flatMap(\.files)
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.browsers.isEmpty {
                EmptyState(
                    title: model.browsersScanned ? "Nothing to clear" : "Clear private traces",
                    message: model.browsersScanned
                        ? "Nothing was found. Safari and recent items need Full Disk Access."
                        : "Finds browser history, cookies and recent items. Bookmarks and passwords are never included.",
                    action: "Scan") { Task { await model.scanBrowsers() } }
            } else {
                List(model.browsers) { row($0) }
                RemovalBar(
                    items: chosen, scope: .privacy,
                    warning: "Clearing cookies signs you out of websites. "
                        + "Empty the Trash afterwards to erase these for good.") {
                    Button("Scan again") { Task { await model.scanBrowsers() } }
                }
            }
        }
        .navigationTitle("Privacy")
    }

    private func row(_ data: BrowserData) -> some View {
        let running = model.isRunning(bundleID: data.bundleID)
        return HStack(spacing: 12) {
            Toggle("Select \(data.browser) \(data.kind.rawValue)", isOn: Binding(
                get: { model.selection.contains(data.id) },
                set: { on in
                    if on { model.selection.insert(data.id) } else { model.selection.remove(data.id) }
                }))
                .labelsHidden().disabled(running)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(data.browser): \(data.kind.rawValue.lowercased())")
                if running {
                    Text("Quit \(data.browser), then scan again.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if data.kind == .history {
                    Text("If you sync this browser, history may come back from your other devices.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if data.kind == .recent {
                    Text("Clears Open Recent and the Apple menu. Log out and in to see the change.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(data.bytes.fileSize).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: Permissions

struct PermissionsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if let groups = model.permissions {
                List(groups) { group in
                    DisclosureGroup {
                        if group.allowed.isEmpty {
                            Text("No apps").foregroundStyle(.secondary)
                        }
                        ForEach(group.allowed, id: \.self) { Text(name(of: $0)).help($0) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: group.symbol).foregroundStyle(Theme.sea).frame(width: 24)
                            Text(group.title)
                            Text("\(group.allowed.count)").foregroundStyle(.secondary)
                            Spacer()
                            Button("Change") { model.openPrivacySettings(group.settingsPage) }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } else if model.permissionsLoaded {
                VStack(spacing: 14) {
                    Text("Unlagged needs Full Disk Access")
                        .font(.system(.title, design: .serif).weight(.semibold))
                    Text("macOS only shows this list to apps you trust with your whole disk. "
                         + "Turn on Unlagged in System Settings, then reopen it.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Open System Settings") { model.openPrivacySettings("Privacy_AllFiles") }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Permissions")
        .task { await model.loadPermissions() }
    }

    private func name(of client: String) -> String {
        if client.hasPrefix("/") { return (client as NSString).lastPathComponent }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: client)
        else { return client }
        return url.deletingPathExtension().lastPathComponent
    }
}

// MARK: Safety check

struct SafetyView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if let findings = model.safetyFindings {
                VStack(spacing: 0) {
                    HStack {
                        Text("These are worth a look. They aren't proof of malware.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let busy = model.busy {
                            ProgressView().controlSize(.small)
                            Text(busy)
                        }
                        Button("Check again") { Task { await model.scanSafety() } }
                            .disabled(model.busy != nil)
                    }
                    .padding(12)
                    Divider()
                    List {
                        virusRow
                        if findings.isEmpty {
                            Text("Nothing unusual in your apps or background items.")
                                .padding(.vertical, 8)
                        }
                        ForEach(findings) { row($0) }
                    }
                }
            } else {
                EmptyState(
                    title: "Check for anything unusual",
                    message: "Looks for apps without a confirmed developer and odd background "
                        + "items. It doesn't replace antivirus software.",
                    action: "Check") { Task { await model.scanSafety() } }
            }
        }
        .navigationTitle("Safety check")
        .task { await model.loadVirusDefinitions() }
    }

    private func row(_ finding: SafetyFinding) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "questionmark.circle").foregroundStyle(Theme.sea).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title)
                Text(finding.reason).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([finding.url])
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var virusRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Virus scan").font(.headline)
                Spacer()
                if VirusScanner.isInstalled {
                    Button("Scan Downloads") { Task { await model.scanForViruses() } }
                        .disabled(model.busy != nil)
                    Button("Choose Folder…") { model.chooseFolderForVirusScan() }
                        .disabled(model.busy != nil)
                }
            }
            if !VirusScanner.isInstalled {
                Text("Install the free ClamAV scanner to use this. With Homebrew: brew install clamav")
                    .foregroundStyle(.secondary).textSelection(.enabled)
            } else {
                definitionsRow
            }
            switch model.virusResult {
            case .none: EmptyView()
            case .clean:
                scannedFolder
                Text("ClamAV found nothing it recognizes.")
            case .failed:
                Text("The scan didn't finish. ClamAV may need its definitions: run freshclam.")
            case .found(let names):
                scannedFolder
                Text("ClamAV flagged \(names.count). Don't open these files.")
                ForEach(names, id: \.self) { Text($0).font(.callout).textSelection(.enabled) }
            }
        }
        .padding(.vertical, 8)
    }

    /// Only shown once a scan has finished, so it never claims a folder was
    /// scanned while ClamAV is still working or after it failed.
    @ViewBuilder private var scannedFolder: some View {
        if let folder = model.virusFolder {
            Text("Scanned \(folder.path)")
                .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }

    @ViewBuilder private var definitionsRow: some View {
        if let definitions = model.virusDefinitions {
            switch definitions {
            case .current(let age):
                Text(age == 0
                    ? "Virus definitions are up to date."
                    : "Virus definitions are up to date (last updated \(age) day\(age == 1 ? "" : "s") ago).")
                    .font(.callout).foregroundStyle(.secondary)
            case .stale(let age):
                Text("Virus definitions are \(age) days old. Update them with freshclam before trusting a clean result.")
                    .font(.callout).foregroundStyle(.orange)
            case .missing:
                Text("Virus definitions weren't found. Run freshclam to download them.")
                    .font(.callout).foregroundStyle(.orange)
            }
        }
    }
}
