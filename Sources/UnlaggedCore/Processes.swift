import Darwin
import Foundation

/// One running program, as macOS reports it.
struct ProcessSample: Sendable {
    let id: Int32
    let parent: Int32
    let path: String
    /// Everything it's responsible for, including parts compressed or moved to disk.
    let memory: Int64
    /// Only what sits in physical memory now.
    let resident: Int64
    /// 100 is one processor core.
    let processor: Double
}

/// Everything one app is using, with its helpers and the programs it started added in.
public struct AppUsage: Identifiable, Sendable, Equatable {
    public let path: String
    public let name: String
    /// 100 is one processor core.
    public let processor: Double
    /// The figure Activity Monitor calls Memory: it includes compressed and swapped parts.
    public let memory: Int64
    /// Approximate: memory shared between programs is counted more than once.
    public let resident: Int64
    public let processes: Int
    public var id: String { path }

    init(
        path: String, name: String, processor: Double, memory: Int64,
        resident: Int64 = 0, processes: Int = 1
    ) {
        self.path = path
        self.name = name
        self.processor = processor
        self.memory = memory
        self.resident = resident
        self.processes = processes
    }

    /// Background programs that belong to no app are listed by themselves above this size.
    static let notable: Int64 = 200_000_000

    static func group(_ samples: [ProcessSample]) -> [AppUsage] {
        let byID = Dictionary(samples.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var members: [String: [ProcessSample]] = [:]
        for sample in samples {
            if let app = owner(of: sample, in: byID) {
                members[app, default: []].append(sample)
            } else if sample.memory >= notable {
                members[sample.path, default: []].append(sample)
            }
        }
        return members.map { path, group in
            AppUsage(
                path: path, name: name(path),
                processor: group.reduce(0) { $0 + $1.processor },
                memory: group.reduce(0) { $0 + $1.memory },
                resident: group.reduce(0) { $0 + $1.resident }, processes: group.count)
        }
        .sorted { ($0.memory, $1.path) > ($1.memory, $0.path) }
    }

    /// Browsers and editors run many helpers inside one app, so go by the outermost app.
    /// A tool an app started, such as a server run from Terminal, counts toward that app.
    private static func owner(of sample: ProcessSample, in all: [Int32: ProcessSample]) -> String? {
        var current: ProcessSample? = sample
        var seen: Set<Int32> = []
        while let process = current, seen.insert(process.id).inserted {
            if let end = process.path.range(of: ".app/") {
                return String(process.path[..<end.lowerBound]) + ".app"
            }
            current = process.parent > 1 ? all[process.parent] : nil
        }
        return nil
    }

    private static func name(_ path: String) -> String {
        let file = (path as NSString).lastPathComponent
        if file.hasPrefix("com.apple.Virtualization.VirtualMachine") {
            return "Virtual machine"
        }
        return file.hasSuffix(".app") ? (file as NSString).deletingPathExtension : file
    }
}

/// Measures every program. Processor use covers the time since the previous reading.
public final class ProcessMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var last: (seconds: [Int32: Double], at: TimeInterval)?

    public init() {}

    public func read() -> [AppUsage] { AppUsage.group(samples()) }

    func samples() -> [ProcessSample] {
        guard let data = Tool.run("/bin/ps", ["-Axo", "pid=,ppid=,pcpu=,rss=,comm="])
        else { return [] }
        lock.lock()
        defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        let before = last
        var seconds: [Int32: Double] = [:]
        let found = Self.parse(String(decoding: data, as: UTF8.self)).map { row -> ProcessSample in
            // macOS keeps the details of other users' programs private, so those use ps's figures.
            guard let detail = Self.detail(row.id) else { return row }
            seconds[row.id] = detail.seconds
            var processor = row.processor
            if let before, let old = before.seconds[row.id], now > before.at, detail.seconds >= old {
                processor = (detail.seconds - old) / (now - before.at) * 100
            }
            return ProcessSample(
                id: row.id, parent: row.parent, path: row.path, memory: detail.memory,
                resident: row.resident, processor: processor)
        }
        last = (seconds, now)
        return found
    }

    static func parse(_ text: String) -> [ProcessSample] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard parts.count == 5, let id = Int32(parts[0]), let parent = Int32(parts[1]),
                  // Some regions print a decimal comma.
                  let processor = Double(parts[2].replacingOccurrences(of: ",", with: ".")),
                  let kilobytes = Int64(parts[3])
            else { return nil }
            return ProcessSample(
                id: id, parent: parent, path: parts[4].trimmingCharacters(in: .whitespaces),
                memory: kilobytes * 1024, resident: kilobytes * 1024, processor: processor)
        }
    }

    /// Memory it's responsible for, and processor time used since it started.
    static func detail(_ id: Int32) -> (memory: Int64, seconds: Double)? {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(id, RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { return nil }
        // Times come in clock ticks, whose length depends on the chip.
        var clock = mach_timebase_info_data_t()
        guard mach_timebase_info(&clock) == KERN_SUCCESS, clock.denom > 0 else { return nil }
        let ticks = Double(info.ri_user_time) + Double(info.ri_system_time)
        return (Int64(clamping: info.ri_phys_footprint),
                ticks * Double(clock.numer) / Double(clock.denom) / 1_000_000_000)
    }
}
