import CoreWLAN
import Foundation

public enum MacInfo {
    public static var chip: String { text("machdep.cpu.brand_string") ?? "Processor" }

    public static var cores: Int { ProcessInfo.processInfo.activeProcessorCount }

    /// Fast and efficient cores, on chips that have both.
    public static var coreKinds: (fast: Int, efficient: Int)? {
        guard let fast = number("hw.perflevel0.physicalcpu"),
              let efficient = number("hw.perflevel1.physicalcpu"), fast > 0, efficient > 0
        else { return nil }
        return (fast, efficient)
    }

    /// Programs running or waiting to run, averaged over 1, 5 and 15 minutes.
    public static var load: [Double] {
        var values = [Double](repeating: 0, count: 3)
        return getloadavg(&values, 3) == 3 ? values : []
    }

    private static func number(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    /// When the Mac last started, counting time asleep.
    public static var started: Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0
        else { return nil }
        return Date(timeIntervalSince1970: Double(time.tv_sec))
    }

    /// Disk space standing in for memory.
    public static var swapUsed: Int64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return Int64(usage.xsu_used)
    }

    private static func text(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }
}

public enum WiFiSafety: Sendable, Equatable {
    case open, outdated, good, unknown

    /// Nil when Wi-Fi is off or not connected.
    public static func current() -> WiFiSafety? {
        guard let link = CWWiFiClient.shared().interface(), link.powerOn(),
              link.wlanChannel() != nil
        else { return nil }
        return rate(link.security().rawValue)
    }

    /// Numbers are Apple's own codes for each kind of Wi-Fi security.
    static func rate(_ code: Int) -> WiFiSafety {
        switch code {
        case 0: return .open
        case 1, 2, 3, 6, 7, 8: return .outdated
        case 4, 5, 9, 10, 11, 12, 13, 14, 15: return .good
        default: return .unknown
        }
    }
}

public struct DiskShare: Identifiable, Sendable, Equatable {
    public let name: String
    public let bytes: Int64
    public var id: String { name }
}

extension DiskScanner {
    /// Splits used space into familiar folders. Reading them can take a minute.
    public func diskShares(used: Int64) -> [DiskShare] {
        let folders = ["Documents", "Desktop", "Downloads", "Movies", "Music", "Pictures", "Library"]
        var shares = folders.map {
            DiskShare(name: $0, bytes: Self.size(of: home.appendingPathComponent($0)))
        }
        shares.append(DiskShare(name: "Applications", bytes: applications.reduce(Int64(0)) {
            $0 + Self.size(of: $1)
        }))
        let counted = shares.reduce(Int64(0)) { $0 + $1.bytes }
        shares = shares.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
        if used > counted {
            shares.append(DiskShare(name: "macOS and everything else", bytes: used - counted))
        }
        return shares
    }
}
