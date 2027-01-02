import AppKit
import SwiftUI
import UnlaggedCore

@main
struct UnlaggedApp: App {
    init() { EarlierVersion.bringSettingsOver() }

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @AppStorage("showMenuBar") private var showMenuBar = true

    var body: some Scene {
        Window("Unlagged", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 860, minHeight: 600)
                .tint(Theme.button)
        }
        .commands {
            CommandGroup(replacing: .help) {
                Link("Unlagged on GitHub", destination: ProjectLinks.home)
                Link("Report a problem", destination: ProjectLinks.issues)
                Link("Roadmap", destination: ProjectLinks.roadmap)
            }
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarPanel().environmentObject(model).tint(Theme.button)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environmentObject(model).tint(Theme.button)
        }
    }
}

enum Theme {
    /// Lighter in dark mode so icons stay easy to see.
    static let sea = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0.36, green: 0.72, blue: 0.73, alpha: 1)
            : NSColor(red: 0.10, green: 0.45, blue: 0.47, alpha: 1)
    })
    /// Behind white button text, where the lighter shade would be hard to read.
    static let button = Color(red: 0.10, green: 0.45, blue: 0.47)
    static let sand = Color(red: 0.87, green: 0.70, blue: 0.45)
}

enum Section: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case activity = "Activity"
    case clutter = "Clutter"
    case largeFiles = "Large files"
    case duplicates = "Duplicates"
    case photos = "Similar photos"
    case downloads = "Downloads"
    case cloud = "Cloud files"
    case space = "Space map"
    case developer = "Developer"
    case email = "Email"
    case apps = "Apps"
    case leftovers = "Leftovers"
    case background = "Background items"
    case privacy = "Privacy"
    case permissions = "Permissions"
    case safety = "Safety check"
    case tabs = "Browser tabs"
    case wifi = "Wi-Fi networks"
    case updates = "Updates"
    case maintenance = "Maintenance"
    case monitor = "Monitor"

    var id: String { rawValue }

    /// How the sidebar is arranged.
    static let groups: [(title: String, items: [Section])] = [
        ("", [.overview, .activity]),
        ("Clean", [.clutter, .downloads, .email, .developer, .leftovers]),
        ("Files", [.space, .largeFiles, .duplicates, .photos, .cloud]),
        ("Apps", [.apps, .updates, .tabs, .background]),
        ("Protect", [.safety, .privacy, .wifi, .permissions]),
        ("System", [.monitor, .maintenance]),
    ]

    /// Other words people might search for.
    var keywords: String {
        switch self {
        case .overview: return "health check-up scan suggestions"
        case .activity: return "history cleaned total"
        case .clutter: return "junk cache logs temporary backup"
        case .downloads: return "installer dmg mail attachments"
        case .email: return "mail gmail outlook icloud newsletter spam drafts"
        case .developer: return "node_modules flutter gradle xcode simulator pods"
        case .leftovers: return "removed uninstalled data"
        case .space: return "disk storage folders size"
        case .largeFiles: return "big old movies"
        case .duplicates: return "copies same identical"
        case .photos: return "images pictures screenshots"
        case .cloud: return "icloud google drive onedrive dropbox"
        case .apps: return "uninstall remove unused"
        case .tabs: return "safari chrome brave duplicate close"
        case .wifi: return "wireless saved forget internet"
        case .updates: return "version app store"
        case .background: return "login startup launch agents"
        case .safety: return "malware virus security clamav"
        case .privacy: return "browser history cookies recent items"
        case .permissions: return "camera microphone access"
        case .monitor: return "cpu memory battery network speed bluetooth temperature"
        case .maintenance: return "dns spotlight trash time machine snapshots clean screen keyboard"
        }
    }

    func matches(_ search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespaces)
        return search.isEmpty || rawValue.localizedCaseInsensitiveContains(search)
            || keywords.localizedCaseInsensitiveContains(search)
    }

    var symbol: String {
        switch self {
        case .overview: return "water.waves"
        case .activity: return "chart.line.uptrend.xyaxis"
        case .clutter: return "wind"
        case .largeFiles: return "doc.zipper"
        case .duplicates: return "square.on.square"
        case .photos: return "photo.on.rectangle"
        case .downloads: return "arrow.down.circle"
        case .cloud: return "icloud"
        case .monitor: return "gauge.with.dots.needle.33percent"
        case .space: return "chart.bar.xaxis"
        case .developer: return "hammer"
        case .email: return "envelope"
        case .apps: return "square.grid.2x2"
        case .leftovers: return "puzzlepiece"
        case .background: return "moon"
        case .privacy: return "hand.raised"
        case .permissions: return "lock"
        case .safety: return "checkmark.shield"
        case .tabs: return "rectangle.stack"
        case .wifi: return "wifi"
        case .updates: return "arrow.triangle.2.circlepath"
        case .maintenance: return "wrench.adjustable"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var section: Section? = .overview
    @State private var search = ""
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(
                get: { section },
                // Stay on the tool that's working, but let the list scroll.
                set: { if model.busy == nil { section = $0 } }
            )) {
                ForEach(Section.groups, id: \.title) { group in
                    let items = group.items.filter { $0.matches(search) }
                    if !items.isEmpty {
                        SwiftUI.Section(group.title) {
                            ForEach(items, id: \.self) { item in
                                Label(item.rawValue, systemImage: item.symbol).tag(item)
                                    .opacity(model.busy == nil || item == section ? 1 : 0.5)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, placement: .sidebar, prompt: "Find a tool")
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            Group {
                switch section ?? .overview {
                case .overview: OverviewView(open: { section = $0 })
                case .activity: ActivityView()
                case .clutter: ClutterView()
                case .largeFiles: LargeFilesView()
                case .duplicates: DuplicatesView()
                case .photos: PhotosView()
                case .downloads: DownloadsView()
                case .cloud: CloudView()
                case .monitor: MonitorView()
                case .space: SpaceView()
                case .developer: DeveloperView()
                case .email: MailView()
                case .apps: AppsView()
                case .leftovers: LeftoversView()
                case .background: BackgroundView()
                case .privacy: PrivacyView()
                case .permissions: PermissionsView()
                case .safety: SafetyView()
                case .tabs: TabsView()
                case .wifi: WiFiView()
                case .updates: UpdatesView()
                case .maintenance: MaintenanceView()
                }
            }
            .environment(\.screen, section ?? .overview)
        }
        .onAppear {
            AppDelegate.openMain = { openWindow(id: "main") }
            model.refreshDisk()
            openRequested()
        }
        .onChange(of: model.requestedSection) { _ in openRequested() }
        .onChange(of: section) { newSection in
            if newSection == .clutter { model.selectClutterDefaults() } else { model.selection = [] }
        }
        .sheet(isPresented: Binding(
            get: { model.report != nil },
            set: { if !$0 { model.report = nil } }
        )) {
            if let report = model.report { ReportView(report: report) }
        }
    }

    private func openRequested() {
        guard model.busy == nil, let requested = model.requestedSection else { return }
        section = requested
        model.requestedSection = nil
    }
}
