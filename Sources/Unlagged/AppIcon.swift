import AppKit

/// Reading an icon from disk is slow, and live lists redraw every few seconds.
@MainActor
enum AppIcon {
    private static var known: [String: NSImage] = [:]

    static func of(_ path: String) -> NSImage {
        if let icon = known[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        known[path] = icon
        return icon
    }
}
