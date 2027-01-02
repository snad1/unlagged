import AppKit
import SwiftUI
import UnlaggedCore

/// Shows a small pop-up when something needs a decision: an app has frozen,
/// or memory has run out. It never closes anything by itself.
@MainActor
final class Attention: ObservableObject {
    struct HeavyApp: Identifiable {
        let app: NSRunningApplication
        let usage: AppUsage
        var id: pid_t { app.processIdentifier }
    }

    @Published private(set) var frozen: [NSRunningApplication] = []
    @Published private(set) var heavy: [HeavyApp] = []
    /// Set when macOS refuses to close an app.
    @Published private(set) var problem: String?

    private var gate = AttentionGate()
    private var pressure: DispatchSourceMemoryPressure?
    private var checkingMemory = false
    private let panel = AttentionPanel()

    /// macOS reports memory trouble the moment it starts, so nothing has to keep checking.
    func startWatchingMemory() {
        guard pressure == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .critical, queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in await self?.memoryRanOut() }
        }
        source.activate()
        pressure = source
    }

    func frozenChanged(_ apps: [NSRunningApplication]) {
        let ids = gate.visible(frozen: Set(apps.map(\.processIdentifier)))
        let shown = apps.filter { ids.contains($0.processIdentifier) }
        let isNew = shown.contains { !frozen.contains($0) }
        if shown != frozen { frozen = shown }
        update(announce: isNew ? "An app isn't responding" : nil)
    }

    private func memoryRanOut() async {
        guard UserDefaults.standard.bool(forKey: "memoryPopup"),
              gate.allowsMemory(), heavy.isEmpty, !checkingMemory
        else { return }
        checkingMemory = true
        defer { checkingMemory = false }
        let usage = await Task.detached { ProcessMeter().read() }.value
        var running: [String: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app != .current
            && app.bundleIdentifier != "com.apple.finder" {
            if let path = app.bundleURL?.path { running[path] = app }
        }
        heavy = AppUsage.heaviest(usage, among: Set(running.keys)).compactMap { item in
            running[item.path].map { HeavyApp(app: $0, usage: item) }
        }
        update(announce: "Memory has nearly run out")
    }

    // MARK: Choices

    func wait(for app: NSRunningApplication) {
        gate.wait(for: [app.processIdentifier])
        frozen.removeAll { $0 == app }
        update()
    }

    /// Unsaved work is lost, so the view always asks first.
    func forceQuit(_ app: NSRunningApplication) {
        problem = app.isTerminated || app.forceTerminate()
            ? nil : "macOS didn't let Unlagged close \(app.localizedName ?? "that app")."
        if problem == nil { frozen.removeAll { $0 == app } }
        update()
    }

    /// An ordinary quit, so the app can still ask about unsaved work.
    func quit(_ item: HeavyApp) {
        problem = item.app.isTerminated || item.app.terminate()
            ? nil : "\(item.usage.name) didn't accept the request to quit."
        if problem == nil { heavy.removeAll { $0.id == item.id } }
        if heavy.isEmpty { gate.quietMemory() }
        update()
    }

    func dismissMemory() {
        gate.quietMemory()
        heavy = []
        update()
    }

    private func update(announce message: String? = nil) {
        if frozen.isEmpty && heavy.isEmpty {
            problem = nil
            panel.close()
        } else {
            panel.show(self, announcing: message)
        }
    }
}

/// Floats near the menu bar without taking the keyboard from the app in use.
@MainActor
private final class AttentionPanel {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    /// Buttons work on the first click, even while another app is in front.
    private final class Host: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private var window: NSPanel?
    private var size = CGSize(width: 360, height: 160)

    func show(_ attention: Attention, announcing message: String?) {
        if window == nil {
            let made = Panel(
                contentRect: CGRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            made.isReleasedWhenClosed = false
            made.isOpaque = false
            made.backgroundColor = .clear
            made.hasShadow = true
            made.level = .floating
            made.hidesOnDeactivate = false
            made.becomesKeyOnlyIfNeeded = true
            made.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            made.contentView = Host(rootView: AnyView(
                AttentionView(attention: attention) { [weak self] in self?.resize($0) }
                    .tint(Theme.button)))
            window = made
            place()
        }
        window?.orderFrontRegardless()
        if let message {
            NSAccessibility.post(
                element: NSApp as Any, notification: .announcementRequested,
                userInfo: [
                    .announcement: message,
                    .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
        }
    }

    func close() {
        window?.close()
        window = nil
    }

    private func resize(_ new: CGSize) {
        guard new.height > 0, new != size else { return }
        size = new
        place()
    }

    /// Top right of the screen the pointer is on, just below the menu bar.
    private func place() {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let window, let area = screen?.visibleFrame else { return }
        window.setFrame(
            CGRect(x: area.maxX - size.width - 12, y: area.maxY - size.height - 12,
                   width: size.width, height: size.height),
            display: true)
        window.invalidateShadow()
    }
}

private struct AttentionView: View {
    @ObservedObject var attention: Attention
    let resized: (CGSize) -> Void
    @State private var forcing: pid_t?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !attention.frozen.isEmpty { frozenApps }
            if !attention.frozen.isEmpty && !attention.heavy.isEmpty { Divider() }
            if !attention.heavy.isEmpty { heavyApps }
            if let problem = attention.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 360, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .background(GeometryReader { space in
            Color.clear
                .onAppear { resized(space.size) }
                .onChange(of: space.size) { resized($0) }
        })
    }

    private var frozenApps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(attention.frozen.count == 1 ? "An app is stuck" : "\(attention.frozen.count) apps are stuck")
                .font(.headline)
            Text(attention.frozen.count > 2
                 ? "When several stop at once, the whole Mac is often just busy. Waiting a minute may fix it."
                 : "It may recover if you give it a minute.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(attention.frozen.prefix(5), id: \.processIdentifier) { frozenRow($0) }
            if attention.frozen.count > 5 {
                Text("\(attention.frozen.count - 5) more in the menu bar panel")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func frozenRow(_ app: NSRunningApplication) -> some View {
        let name = app.localizedName ?? "An app"
        let asking = forcing == app.processIdentifier
        HStack(spacing: 10) {
            icon(app)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(1)
                if asking {
                    Text("Unsaved work will be lost.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if asking {
                Button("Keep open") { forcing = nil }
                Button("Force quit", role: .destructive) {
                    forcing = nil
                    attention.forceQuit(app)
                }
                .accessibilityLabel("Force quit \(name). Unsaved work will be lost.")
            } else {
                Button("Wait") { attention.wait(for: app) }
                    .accessibilityLabel("Wait for \(name)")
                Button("Force quit…") { forcing = app.processIdentifier }
                    .accessibilityLabel("Force quit \(name)")
            }
        }
    }

    private var heavyApps: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Memory has nearly run out").font(.headline)
                Spacer()
                Button("Not now") { attention.dismissMemory() }
            }
            Text("Quitting one of these will help most. Each can still ask you to save.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(attention.heavy) { item in
                HStack(spacing: 10) {
                    icon(item.app)
                    Text(item.usage.name).lineLimit(1)
                    Spacer()
                    Text(item.usage.memory.memorySize).monospacedDigit().foregroundStyle(.secondary)
                    Button("Quit") { attention.quit(item) }
                        .accessibilityLabel("Quit \(item.usage.name)")
                }
            }
        }
    }

    private func icon(_ app: NSRunningApplication) -> some View {
        Image(nsImage: app.icon ?? NSImage())
            .resizable().frame(width: 28, height: 28).accessibilityHidden(true)
    }
}
