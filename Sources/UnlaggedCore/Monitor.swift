import Darwin
import Foundation
import IOKit.ps

public struct SystemReading: Sendable {
    /// Share of all processor time in use, from 0 to 1.
    public var processor = 0.0
    /// The part of `processor` used by macOS itself.
    public var system = 0.0
    public var memoryUsed: Int64 = 0
    public var memoryTotal: Int64 = 1
    public var memoryApps: Int64 = 0
    public var memoryWired: Int64 = 0
    public var memoryCompressed: Int64 = 0
    /// How large the compressed part was before macOS squeezed it.
    public var memoryBeforeCompression: Int64 = 0
    /// Copies of files kept for speed. macOS gives this up as soon as an app needs room.
    public var memoryCached: Int64 = 0
    public var memoryFree: Int64 { max(0, memoryTotal - memoryUsed - memoryCached) }
    public var swap: Int64 = 0
    /// Nil on Macs without a battery.
    public var battery: Int?
    public var charging = false
    /// Minutes of battery left, once macOS has worked it out.
    public var minutesLeft: Int?
    public var pressure = MemoryPressure.normal
    public var heat = ProcessInfo.ThermalState.nominal
    /// Bytes per second.
    public var downloading: Int64 = 0
    public var uploading: Int64 = 0

    public init() {}
}

public struct BusyProcess: Identifiable, Sendable {
    public let id: Int32
    public let name: String
    public let processor: Double
    public let memory: Int64
}

/// Processor use is measured between one reading and the next.
public final class SystemMonitor {
    private var lastTicks: (busy: UInt64, system: UInt64, all: UInt64)?
    private var lastNetwork: (counts: [String: NetworkCount], at: Date)?

    public init() {}

    public func read() -> SystemReading {
        var reading = SystemReading()
        if let ticks = Self.ticks() {
            if let last = lastTicks, ticks.all > last.all, ticks.busy >= last.busy {
                let all = Double(ticks.all - last.all)
                reading.processor = Double(ticks.busy - last.busy) / all
                if ticks.system >= last.system {
                    reading.system = Double(ticks.system - last.system) / all
                }
            }
            lastTicks = ticks
        }
        reading.memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)
        if let memory = Self.memory() {
            reading.memoryApps = memory.apps
            reading.memoryWired = memory.wired
            reading.memoryCompressed = memory.compressed
            reading.memoryUsed = memory.apps + memory.wired + memory.compressed
            reading.memoryBeforeCompression = memory.original
            reading.memoryCached = min(
                memory.cached, max(0, reading.memoryTotal - reading.memoryUsed))
        }
        reading.swap = MacInfo.swapUsed
        if let battery = Self.battery() {
            reading.battery = battery.percent
            reading.charging = battery.charging
            let seconds = IOPSGetTimeRemainingEstimate()
            if seconds > 0 { reading.minutesLeft = Int(seconds / 60) }
        }
        reading.pressure = MemoryPressure.current()
        reading.heat = ProcessInfo.processInfo.thermalState
        let counts = Self.networkCounts()
        let now = Date()
        if let last = lastNetwork {
            let rate = Self.rate(from: last.counts, to: counts, seconds: now.timeIntervalSince(last.at))
            reading.downloading = rate.down
            reading.uploading = rate.up
        }
        lastNetwork = (counts, now)
        return reading
    }

    struct NetworkCount { let down: UInt32, up: UInt32 }

    /// macOS counts in 32 bits and starts over at zero, so subtract with wraparound.
    static func rate(
        from old: [String: NetworkCount], to new: [String: NetworkCount], seconds: Double
    ) -> (down: Int64, up: Int64) {
        guard seconds > 0 else { return (0, 0) }
        var down = 0.0, up = 0.0
        for (name, count) in new {
            guard let before = old[name] else { continue }
            down += Double(count.down &- before.down)
            up += Double(count.up &- before.up)
        }
        return (Int64(down / seconds), Int64(up / seconds))
    }

    /// Wi-Fi and wired connections only, so VPN traffic isn't counted twice.
    private static func networkCounts() -> [String: NetworkCount] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [:] }
        defer { freeifaddrs(first) }
        var counts: [String: NetworkCount] = [:]
        var next = first
        while let current = next {
            let entry = current.pointee
            let name = String(cString: entry.ifa_name)
            if name.hasPrefix("en"), let address = entry.ifa_addr,
               address.pointee.sa_family == UInt8(AF_LINK), let data = entry.ifa_data {
                let info = data.assumingMemoryBound(to: if_data.self).pointee
                counts[name] = NetworkCount(down: info.ifi_ibytes, up: info.ifi_obytes)
            }
            next = entry.ifa_next
        }
        return counts
    }

    private static func ticks() -> (busy: UInt64, system: UInt64, all: UInt64)? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        // In order: programs, macOS, idle, low priority programs.
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        return (busy, UInt64(system), busy + UInt64(idle))
    }

    private static func memory() -> (
        apps: Int64, wired: Int64, compressed: Int64, original: Int64, cached: Int64
    )? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        // App memory, memory macOS can't move, and compressed memory.
        let page = Int64(getpagesize())
        let apps = Int64(info.internal_page_count) - Int64(info.purgeable_count)
        return (max(0, apps) * page, Int64(info.wire_count) * page,
                Int64(info.compressor_page_count) * page,
                Int64(info.total_uncompressed_pages_in_compressor) * page,
                (Int64(info.external_page_count) + Int64(info.purgeable_count)) * page)
    }

    private static func battery() -> (percent: Int, charging: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            guard let details = IOPSGetPowerSourceDescription(info, source)?
                    .takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = details[kIOPSCurrentCapacityKey] as? Int,
                  let full = details[kIOPSMaxCapacityKey] as? Int, full > 0
            else { continue }
            return (now * 100 / full, details[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }

    public static func busiest(limit: Int = 8) -> [BusyProcess] {
        guard let data = Tool.run("/bin/ps", ["-Aceo", "pid=,pcpu=,rss=,comm=", "-r"])
        else { return [] }
        return Array(parse(String(decoding: data, as: UTF8.self)).prefix(limit))
    }

    static func parse(_ text: String) -> [BusyProcess] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let id = Int32(parts[0]),
                  // Some regions print a decimal comma.
                  let processor = Double(parts[1].replacingOccurrences(of: ",", with: ".")),
                  let kilobytes = Int64(parts[2])
            else { return nil }
            return BusyProcess(
                id: id, name: parts[3].trimmingCharacters(in: .whitespaces),
                processor: processor, memory: kilobytes * 1024)
        }
    }
}

/// Files and folders the user never wants suggested.
public enum IgnoreList {
    /// Ignoring a folder also covers everything inside it.
    public static func covers(_ path: String, _ ignored: Set<String>) -> Bool {
        if ignored.isEmpty { return false }
        if ignored.contains(path) { return true }
        var parent = path
        while let slash = parent.lastIndex(of: "/"), slash != parent.startIndex {
            parent = String(parent[..<slash])
            if ignored.contains(parent) { return true }
        }
        return false
    }
}
