import Foundation

/// One file or folder the user can choose to move to the Trash.
public struct CleanItem: Identifiable, Hashable, Codable, Sendable {
    public let url: URL
    public let bytes: Int64
    public let modified: Date?
    public let note: String?

    public var id: String { url.path }
    public var name: String { url.lastPathComponent }

    public init(url: URL, bytes: Int64, modified: Date? = nil, note: String? = nil) {
        self.url = url
        self.bytes = bytes
        self.modified = modified
        self.note = note
    }
}

public struct ClutterGroup: Identifiable, Codable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let symbol: String
    /// Whether items start ticked. Costly-to-rebuild groups start unticked.
    public let selectedByDefault: Bool
    public let items: [CleanItem]

    public init(
        id: String, title: String, detail: String, symbol: String,
        selectedByDefault: Bool, items: [CleanItem]
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.selectedByDefault = selectedByDefault
        self.items = items
    }

    public var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

public struct InstalledApp: Identifiable, Hashable, Codable, Sendable {
    public let url: URL
    public let name: String
    public let bundleID: String
    public let version: String

    public var id: String { url.path }
}

public struct DiskSpace: Sendable {
    public let total: Int64
    /// What you can use, counting space macOS clears by itself when it's needed.
    public let free: Int64
    /// What is empty at this moment.
    public let empty: Int64
    public var used: Int64 { max(0, total - free) }
    public var clearable: Int64 { max(0, free - empty) }

    init(total: Int64, free: Int64, empty: Int64? = nil) {
        self.total = total
        self.free = free
        self.empty = empty ?? free
    }

    public static func current(home: URL) -> DiskSpace? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ]
        guard let values = try? home.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let free = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return DiskSpace(
            total: Int64(total), free: free, empty: values.volumeAvailableCapacity.map { Int64($0) })
    }
}
