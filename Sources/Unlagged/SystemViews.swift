import AppKit
import SwiftUI
import UnlaggedCore

// MARK: Updates

struct UpdatesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let report = model.updates {
            VStack(spacing: 0) {
                HStack {
                    Text(summary(report)).foregroundStyle(.secondary)
                    Spacer()
                    if model.busy != nil { ProgressView().controlSize(.small) }
                    Button("Check again") { Task { await model.checkUpdates() } }
                        .disabled(model.busy != nil)
                }
                .padding(12)
                Divider()
                List {
                    ForEach(report.updates) { row($0) }
                    names("Couldn't check", report.failed)
                    names("Don't publish updates that Unlagged can read", report.unsupported)
                }
            }
            .navigationTitle("Updates")
        } else {
            EmptyState(
                title: "Look for app updates",
                message: "Goes online to ask the App Store and each app's developer for the "
                    + "latest version. You install updates yourself.",
                action: "Check") { Task { await model.checkUpdates() } }
                .navigationTitle("Updates")
        }
    }

    private func summary(_ report: UpdateReport) -> String {
        let found = report.updates.isEmpty ? "No updates found" : "\(report.updates.count) to update"
        return "\(found), \(report.currentCount) up to date"
    }

    private func row(_ update: AppUpdate) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: AppIcon.of(update.app.url.path))
                .resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(update.app.name)
                Text("\(update.app.version) to \(update.latest)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(update.storePage == nil ? "Open app" : "Show in App Store") {
                NSWorkspace.shared.open(update.storePage ?? update.app.url)
            }
            .help(update.storePage == nil ? "Look for Check for Updates in the app's menu" : "")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func names(_ title: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            DisclosureGroup("\(title) (\(names.count))") {
                ForEach(names, id: \.self) { Text($0) }
            }
        }
    }
}

// MARK: Maintenance

struct MaintenanceView: View {
    @EnvironmentObject var model: AppModel
    @State private var asking: MaintenanceTask?
    @State private var emptying = false

    var body: some View {
        List {
            HStack(spacing: 14) {
                icon("trash")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Empty the Trash").font(.headline)
                    Text(model.trashSize.map { "Holds \($0.fileSize)." }
                         ?? "Frees the space used by everything you've thrown away.")
                        .foregroundStyle(.secondary)
                    result("trash")
                }
                Spacer()
                Button("Empty…") { emptying = true }.disabled(model.busy != nil)
            }
            .padding(.vertical, 8)

            HStack(spacing: 14) {
                icon("sparkles")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wipe-down mode").font(.headline)
                    Text("Blacks out the screen and ignores keys while you clean them. Press Esc to finish.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Start") { WipeDown.shared.start() }.disabled(model.busy != nil)
            }
            .padding(.vertical, 8)

            HStack(spacing: 14) {
                icon("envelope")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tidy Mail's index").font(.headline)
                    Text("Can help when Mail is slow to open or search. Your messages aren't touched.")
                        .foregroundStyle(.secondary)
                    if let result = model.mailIndexResult { Text(result).font(.caption) }
                }
                Spacer()
                Button("Run") { Task { await model.tidyMailIndex() } }.disabled(model.busy != nil)
            }
            .padding(.vertical, 8)

            ForEach(MaintenanceTask.all) { task in
                HStack(spacing: 14) {
                    icon(task.symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title).font(.headline)
                        Text(task.detail).foregroundStyle(.secondary)
                        if task.needsAdministrator {
                            Text("macOS will ask for your password.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        result(task.id)
                    }
                    Spacer()
                    Button(task.warning == nil ? "Run" : "Run…") {
                        if task.warning == nil {
                            Task { await model.run(task) }
                        } else {
                            asking = task
                        }
                    }
                    .disabled(model.busy != nil)
                }
                .padding(.vertical, 8)
            }
        }
        .navigationTitle("Maintenance")
        .task { await model.measureTrash() }
        .confirmationDialog(
            asking?.title ?? "",
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
            presenting: asking
        ) { task in
            Button("Run") { Task { await model.run(task) } }
            Button("Cancel", role: .cancel) {}
        } message: { task in
            Text(task.warning ?? "")
        }
        .confirmationDialog("Permanently delete everything in the Trash?", isPresented: $emptying) {
            Button("Empty Trash", role: .destructive) { Task { await model.emptyTrash() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This includes the Trash on any connected disks, and can't be undone.")
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.title3).foregroundStyle(Theme.sea).frame(width: 28)
    }

    @ViewBuilder private func result(_ id: String) -> some View {
        if model.runningTask == id {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Working…").font(.caption)
            }
        } else if let worked = model.taskResults[id] {
            Label(worked ? "Done" : "Didn't finish. It may have been cancelled or not allowed.",
                  systemImage: worked ? "checkmark" : "exclamationmark.triangle")
                .font(.caption)
        }
    }
}
