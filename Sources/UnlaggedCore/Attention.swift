import Foundation

/// Decides when a pop-up may interrupt, so "Wait" and "Not now" are respected.
public struct AttentionGate: Sendable, Equatable {
    private var waiting: Set<Int32> = []
    private var memoryQuietUntil = Date.distantPast

    public init() {}

    /// Frozen apps worth showing. An app you chose to wait for stays hidden
    /// until it has recovered, so a later freeze is reported again.
    public mutating func visible(frozen: Set<Int32>) -> Set<Int32> {
        waiting.formIntersection(frozen)
        return frozen.subtracting(waiting)
    }

    public mutating func wait(for ids: Set<Int32>) {
        waiting.formUnion(ids)
    }

    public func allowsMemory(now: Date = Date()) -> Bool {
        now >= memoryQuietUntil
    }

    /// Half an hour by default.
    public mutating func quietMemory(now: Date = Date(), for seconds: TimeInterval = 1_800) {
        memoryQuietUntil = now.addingTimeInterval(seconds)
    }
}

extension AppUsage {
    /// The apps whose closing would help most. Small ones are left out,
    /// because quitting them wouldn't make a difference.
    public static func heaviest(
        _ all: [AppUsage], among paths: Set<String>, limit: Int = 3,
        atLeast minimum: Int64 = 300_000_000
    ) -> [AppUsage] {
        Array(all.filter { paths.contains($0.path) && $0.memory >= minimum }
            .sorted { $0.memory > $1.memory }
            .prefix(limit))
    }
}
