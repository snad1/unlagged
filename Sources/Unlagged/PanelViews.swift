import AppKit
import SwiftUI
import UnlaggedCore

/// The menu bar helper. Pick a reading along the top to see it in full below.
struct MenuBarPanel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @StateObject private var monitor = MonitorModel()
    @AppStorage("helperTopic") private var chosen = Topic.memory.rawValue
    @State private var forcing: pid_t?
    @AppStorage("frozenAlerts") private var frozenAlerts = false
    @AppStorage("memoryPopup") private var memoryPopup = false

    /// One height for every reading. macOS doesn't keep the panel under the menu bar when it shrinks.
    private var height: CGFloat { min(640, (NSScreen.main?.visibleFrame.height ?? 700) - 24) }

    private var topics: [Topic] { Topic.available(monitor.reading) }
    private var topic: Topic { topics.first { $0.rawValue == chosen } ?? .memory }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let health = model.health { HealthLine(report: health) }
            ForEach(model.frozen, id: \.processIdentifier) { frozenRow($0) }
            picker
            ScrollView {
                Card { TopicDetail(monitor: monitor, topic: topic) { show($0) } }
                    .redacted(reason: monitor.ready ? [] : .placeholder)
            }
            .id(topic)
            .frame(maxHeight: .infinity)
            if !frozenAlerts || !FrozenApps.isAllowed {
                popupsOff
            } else if let suggestion = model.suggestions.first {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(suggestion.title)
                        Text(suggestion.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Show") { show(suggestion.section) }
                }
            }
            Divider()
            HStack {
                Button("Open Unlagged") { show(nil) }
                if #available(macOS 14, *) { SettingsLink { Text("Settings") } }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 400, height: height, alignment: .top)
        .task { await monitor.watch() }
        .task { await model.refreshHealth() }
    }

    private var popupsOff: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(frozenAlerts ? "Pop-ups need your permission" : "Pop-ups are off")
                Text(frozenAlerts
                     ? "Allow Unlagged in System Settings, under Accessibility."
                     : "Turn them on to hear when an app freezes or memory runs out.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(frozenAlerts ? "Allow…" : "Turn on") {
                if !frozenAlerts { memoryPopup = true }
                frozenAlerts = true
                if !FrozenApps.isAllowed { FrozenApps.askForAccess() }
            }
        }
    }

    private var picker: some View {
        HStack(spacing: 4) {
            ForEach(topics) { item in
                Button { chosen = item.rawValue } label: {
                    VStack(spacing: 5) {
                        Image(systemName: item.symbol).font(.title3)
                            .foregroundStyle(item == topic ? Theme.sea : Color.secondary)
                            .frame(height: 20)
                        Text(item.rawValue).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                        GaugeLine(share: item.share(monitor.reading, model.disk))
                            .padding(.horizontal, 8)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(item == topic ? Color.primary.opacity(0.08) : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.glance(monitor.reading, model.disk,
                                  devices: model.devices.count + monitor.disks.count))
                .accessibilityAddTraits(item == topic ? .isSelected : [])
            }
        }
    }

    /// Asks once more in place, since unsaved work is lost.
    private func frozenRow(_ app: NSRunningApplication) -> some View {
        let name = app.localizedName ?? "An app"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(name) isn't responding")
                Spacer()
                if forcing != app.processIdentifier {
                    Button("Force quit…") { forcing = app.processIdentifier }
                }
            }
            if forcing == app.processIdentifier {
                Text("Unsaved work in \(name) will be lost.").foregroundStyle(.secondary)
                HStack {
                    Button("Force quit", role: .destructive) {
                        forcing = nil
                        model.forceQuit(app)
                    }
                    Button("Wait") { forcing = nil }
                }
            }
        }
    }

    private func show(_ section: Section?) {
        NSApp.setActivationPolicy(.regular)
        model.requestedSection = section
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
