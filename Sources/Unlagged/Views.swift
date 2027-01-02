import SwiftUI
import UnlaggedCore

// MARK: Overview

struct OverviewView: View {
    @EnvironmentObject var model: AppModel
    let open: (Section) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let disk = model.disk {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(disk.free.fileSize) free")
                            .font(.system(size: 40, weight: .semibold, design: .serif))
                        Text("\(disk.used.fileSize) of \(disk.total.fileSize) in use")
                            .foregroundStyle(.secondary)
                        if model.totalMoved > 0 {
                            Text("\(model.totalMoved.fileSize) moved to the Trash with Unlagged so far")
                                .foregroundStyle(.secondary)
                        }
                    }
                    TideGauge(fraction: disk.total > 0 ? Double(disk.used) / Double(disk.total) : 0)
                        .frame(height: 120)
                        .accessibilityHidden(true)
                } else {
                    Text("Disk information isn't available.")
                }
                if let health = model.health { HealthLine(report: health) }
                GlanceRow(open: open)
                HStack(spacing: 12) {
                    Button(model.checkupDone ? "Check again" : "Run a check-up") {
                        Task { await model.runCheckup() }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(model.busy != nil)
                    if let busy = model.busy {
                        ProgressView().controlSize(.small)
                        Text(busy).foregroundStyle(.secondary)
                    } else if !model.checkupDone {
                        Text("Looks around without changing anything.").foregroundStyle(.secondary)
                    }
                }
                if model.checkupDone {
                    Card {
                        Text("What the check-up found").font(.headline)
                        ForEach(findings) { finding in
                            Button { open(finding.section) } label: { row(finding) }
                                .buttonStyle(.plain)
                        }
                    }
                    .disabled(model.busy != nil)
                }
                // The check-up button is already on this screen.
                let suggestions = model.suggestions.filter { $0.section != .overview }
                if !suggestions.isEmpty {
                    SuggestionList(suggestions: suggestions, open: open)
                        .disabled(model.busy != nil)
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .task { await model.refreshHealth() }
        .navigationTitle("Overview")
    }

    private struct Finding: Identifiable {
        let section: Section
        let text: String
        let value: String
        /// Set for findings measured in space, so they can be compared.
        let bytes: Int64?
        var id: String { section.rawValue }
    }

    private var findings: [Finding] {
        func space(_ section: Section, _ text: String, _ bytes: Int64) -> Finding {
            Finding(section: section, text: text, value: bytes.fileSize, bytes: bytes)
        }
        func total(_ groups: [ClutterGroup]) -> Int64 { groups.reduce(Int64(0)) { $0 + $1.bytes } }
        let missing = model.background.filter(\.programMissing).count
        let notes = model.safetyFindings?.count ?? 0
        return [
            space(.clutter, "Caches, logs and build data", total(model.clutter)),
            space(.downloads, "Installers and old downloads", total(model.downloads)),
            space(.leftovers, "Data from apps you removed",
                  model.leftovers.reduce(Int64(0)) { $0 + $1.bytes }),
            Finding(section: .background, text: "Background items with a missing program",
                    value: missing == 0 ? "None" : "\(missing)", bytes: nil),
            Finding(section: .safety, text: "Apps and programs worth a look",
                    value: notes == 0 ? "None" : "\(notes)", bytes: nil),
        ]
    }

    private func row(_ finding: Finding) -> some View {
        let largest = findings.compactMap(\.bytes).max() ?? 1
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: finding.section.symbol).foregroundStyle(Theme.sea).frame(width: 22)
                Text(finding.text)
                Spacer()
                Text(finding.value).monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            if let bytes = finding.bytes {
                GaugeLine(share: Double(bytes) / Double(max(largest, 1))).padding(.leading, 32)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// Disk use drawn as water rising across a beach, left to right.
struct TideGauge: View {
    let fraction: Double

    var body: some View {
        Canvas { context, size in
            let frame = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10)
            context.clip(to: frame)
            context.fill(frame, with: .color(Theme.sand.opacity(0.35)))
            let edge = size.width * CGFloat(min(max(fraction, 0), 1))
            for layer in 0..<3 {
                let offset = CGFloat(layer) * 12
                var water = Path()
                water.move(to: .zero)
                water.addLine(to: CGPoint(x: edge - offset, y: 0))
                for step in 1...24 {
                    let y = size.height * CGFloat(step) / 24
                    let sway = sin(Double(step) / 3.2 + Double(layer)) * 6
                    water.addLine(to: CGPoint(x: edge - offset + CGFloat(sway), y: y))
                }
                water.addLine(to: CGPoint(x: 0, y: size.height))
                water.closeSubpath()
                context.fill(water, with: .color(Theme.sea.opacity(0.45)))
            }
        }
    }
}

// MARK: Clutter

struct ClutterView: View {
    @EnvironmentObject var model: AppModel

    private var chosen: [CleanItem] {
        model.clutter.flatMap(\.items).filter { model.selection.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.clutter.isEmpty {
                EmptyState(
                    title: model.clutterScanned ? "Nothing to clear" : "Clear out clutter",
                    message: model.clutterScanned
                        ? "No caches or logs were found."
                        : "Unlagged measures caches, logs and build data, then lets you choose.",
                    action: "Scan") { Task { await model.scanClutter() } }
            } else {
                List {
                    ForEach(model.clutter) { group in
                        DisclosureGroup {
                            ForEach(group.items) { ItemRow(item: $0) }
                        } label: {
                            GroupHeader(group: group)
                        }
                    }
                }
                RemovalBar(items: chosen, scope: .clutter,
                           warning: "Quit open apps first so they don't lose their place.") {
                    Button("Scan again") { Task { await model.scanClutter() } }
                }
            }
        }
        .navigationTitle("Clutter")
    }
}

struct GroupHeader: View {
    @EnvironmentObject var model: AppModel
    let group: ClutterGroup

    private var allChosen: Binding<Bool> {
        let ids = Set(group.items.map(\.id))
        return Binding(
            get: { ids.isSubset(of: model.selection) },
            set: { on in
                if on { model.selection.formUnion(ids) } else { model.selection.subtract(ids) }
            })
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("Select all in \(group.title)", isOn: allChosen).labelsHidden()
            Image(systemName: group.symbol).foregroundStyle(Theme.sea).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title).font(.headline)
                Text(group.detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text(group.bytes.fileSize).monospacedDigit()
        }
        .padding(.vertical, 6)
    }
}

// MARK: Large files

struct LargeFilesView: View {
    @EnvironmentObject var model: AppModel
    @State private var minimumMB = 250
    @State private var oldestFirst = false

    private var files: [CleanItem] {
        guard oldestFirst else { return model.largeFiles }
        return model.largeFiles.sorted {
            ($0.modified ?? .distantPast) < ($1.modified ?? .distantPast)
        }
    }

    private func scan() {
        let bytes = Int64(minimumMB) * 1_000_000
        Task { await model.scanLargeFiles(minimumBytes: bytes) }
    }

    var body: some View {
        VStack(spacing: 0) {
            FolderBar()
            HStack {
                Picker("Larger than", selection: $minimumMB) {
                    Text("100 MB").tag(100)
                    Text("250 MB").tag(250)
                    Text("1 GB").tag(1000)
                }
                .fixedSize()
                Toggle("Oldest first", isOn: $oldestFirst)
                Spacer()
                if model.largeFilesScanned {
                    Button("Scan again", action: scan).disabled(model.busy != nil)
                }
            }
            .padding(12)
            Divider()
            if model.largeFiles.isEmpty {
                EmptyState(
                    title: model.largeFilesScanned ? "No files that big" : "Find large files",
                    message: model.largeFilesScanned
                        ? "Try a smaller size."
                        : "macOS will ask before Unlagged can look in Documents, Desktop and Downloads.",
                    action: "Scan", perform: scan)
            } else {
                List(files) { ItemRow(item: $0, showsFolder: true) }
                RemovalBar(
                    items: model.largeFiles.filter { model.selection.contains($0.id) },
                    scope: .largeFiles,
                    warning: "These are your own files. Check you don't need them.") { EmptyView() }
            }
        }
        .navigationTitle("Large files")
    }
}

// MARK: Apps

struct AppsView: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    @State private var chosenID: String?
    @State private var unusedFirst = false

    private var matches: [InstalledApp] {
        let found = search.isEmpty
            ? model.apps
            : model.apps.filter { $0.name.localizedCaseInsensitiveContains(search) }
        guard unusedFirst else { return found }
        return found.sorted {
            (model.lastOpened[$0.id] ?? .distantPast) < (model.lastOpened[$1.id] ?? .distantPast)
        }
    }

    private var chosenApp: InstalledApp? { model.apps.first { $0.id == chosenID } }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                TextField("Search apps", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .padding([.horizontal, .top], 10)
                Toggle("Least recently opened first", isOn: $unusedFirst)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                List(matches, selection: $chosenID) { app in
                    HStack {
                        Image(nsImage: AppIcon.of(app.url.path))
                            .resizable().frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.name)
                            Text(model.lastOpened[app.id].map {
                                "Opened \($0.formatted(date: .abbreviated, time: .omitted))"
                            } ?? "No record of opening")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tag(app.id)
                }
            }
            .frame(minWidth: 220, idealWidth: 250, maxWidth: 340)
            .disabled(model.busy != nil)

            detail.frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Apps")
        .task { await model.loadApps() }
        .task(id: chosenID) {
            if let app = chosenApp { await model.inspect(app) }
        }
    }

    @ViewBuilder private var detail: some View {
        if let app = chosenApp {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name).font(.title2.weight(.semibold))
                    Text([app.version, app.bundleID].filter { !$0.isEmpty }.joined(separator: "  "))
                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                if model.pieces.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(model.pieces) { ItemRow(item: $0, canIgnore: false) }
                    if model.isRunning(app) {
                        Text("Quit \(app.name) before removing it.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    } else {
                        RemovalBar(
                            items: model.pieces.filter { model.selection.contains($0.id) },
                            scope: .uninstall(bundleID: app.bundleID, appName: app.name),
                            warning: "Settings and data stored by \(app.name) go too.") { EmptyView() }
                    }
                }
            }
        } else {
            Text("Choose an app to see what it stores.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: Shared pieces

struct ItemRow: View {
    @EnvironmentObject var model: AppModel
    let item: CleanItem
    var showsFolder = false
    var title: String?
    var canIgnore = true

    private var chosen: Binding<Bool> {
        Binding(
            get: { model.selection.contains(item.id) },
            set: { on in
                if on { model.selection.insert(item.id) } else { model.selection.remove(item.id) }
            })
    }

    private var subtitle: String? {
        guard showsFolder else { return item.note }
        let folder = (item.url.deletingLastPathComponent().path as NSString)
            .abbreviatingWithTildeInPath
        guard let date = item.modified else { return folder }
        return "\(folder), changed \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("Select \(title ?? item.name)", isOn: chosen).labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? item.name).lineLimit(1).truncationMode(.middle)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            Text(item.bytes.fileSize).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Show in Finder") { model.reveal(item) }
            if canIgnore { Button("Always ignore") { model.ignore(item) } }
        }
    }
}

struct RemovalBar<Extra: View>: View {
    @EnvironmentObject var model: AppModel
    let items: [CleanItem]
    let scope: SafetyGuard.Scope
    let warning: String
    @ViewBuilder let extra: () -> Extra
    @State private var confirming = false

    private var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                if let busy = model.busy {
                    ProgressView().controlSize(.small)
                    Text(busy)
                } else {
                    Text("\(items.count) selected, \(bytes.fileSize)").monospacedDigit()
                }
                Spacer()
                extra().disabled(model.busy != nil)
                Button("Move to Trash") { confirming = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(items.isEmpty || model.busy != nil)
            }
            .padding(14)
        }
        .confirmationDialog(
            "Move \(counted(items.count, "item")) (\(bytes.fileSize)) to the Trash?",
            isPresented: $confirming
        ) {
            Button("Move to Trash", role: .destructive) {
                Task { await model.remove(items, scope: scope) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(warning) You can put items back until you empty the Trash.")
        }
    }
}

struct ReportView: View {
    @EnvironmentObject var model: AppModel
    let report: RemovalReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(report.movedPaths.isEmpty
                 ? "Nothing was moved"
                 : "\(report.movedBytes.fileSize) moved to the Trash")
                .font(.system(.title2, design: .serif).weight(.semibold))
            if !report.movedPaths.isEmpty {
                Text("Empty the Trash to get the space back.").foregroundStyle(.secondary)
            }
            if !report.failures.isEmpty {
                Text("\(report.failures.count) couldn't be moved")
                    .font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(report.failures) { failure in
                            VStack(alignment: .leading, spacing: 2) {
                                Text((failure.id as NSString).lastPathComponent)
                                Text(failure.reason).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
            }
            HStack {
                Button("Open Trash") { model.openTrash() }
                Spacer()
                Button("Done") { model.report = nil }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}

/// "1 item" or "3 items".
func counted(_ number: Int, _ noun: String, _ plural: String? = nil) -> String {
    "\(number) \(number == 1 ? noun : plural ?? noun + "s")"
}
