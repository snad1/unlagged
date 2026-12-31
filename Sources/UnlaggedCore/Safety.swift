import Foundation
import Security

public struct SafetyFinding: Identifiable, Codable, Sendable {
    public let url: URL
    public let title: String
    public let reason: String
    public var id: String { "\(url.path) \(reason)" }
}

/// Points out things worth a second look. A finding is a question, not proof
/// of malware, and an empty list is not proof that there is none.
extension DiskScanner {
    public func scanSafety(
        apps: [InstalledApp]? = nil, background: [BackgroundItem]? = nil
    ) -> [SafetyFinding] {
        var findings: [SafetyFinding] = []

        for app in apps ?? installedApps() {
            switch Signature.check(app.url) {
            case .identified, .unreadable: break
            case .local:
                findings.append(SafetyFinding(
                    url: app.url, title: app.name,
                    reason: "Has no identified developer. Expected for apps you built yourself."))
            case .missing:
                findings.append(SafetyFinding(
                    url: app.url, title: app.name,
                    reason: "Isn't signed, so its developer can't be confirmed."))
            case .broken:
                findings.append(SafetyFinding(
                    url: app.url, title: app.name,
                    reason: "Has changed since its developer signed it."))
            }
        }

        for item in background ?? backgroundItems() where item.program.hasPrefix("/") {
            let program = URL(fileURLWithPath: item.program)
            func add(_ reason: String) {
                findings.append(SafetyFinding(url: item.url, title: item.label, reason: reason))
            }
            if item.label.hasPrefix("com.apple."), !item.programMissing,
               !Signature.isApple(program) {
                add("Uses Apple's name, but its program isn't from Apple.")
            }
            if Self.isUnusualPlace(item.program) {
                add("Starts a program from a temporary or hidden folder: \(item.program)")
            } else if !item.programMissing, Signature.check(program) == .broken {
                add("Its program has changed since it was signed.")
            }
        }
        return findings
    }

    static func isUnusualPlace(_ path: String) -> Bool {
        let temporary = ["/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/", "/Users/Shared/"]
        if temporary.contains(where: path.hasPrefix) { return true }
        return path.split(separator: "/").contains { $0.hasPrefix(".") }
    }
}

enum Signature {
    case identified, local, missing, broken, unreadable

    static func check(_ url: URL) -> Signature {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code
        else { return .unreadable }
        // Checks the program itself. Hashing every resource would take minutes.
        let flags = SecCSFlags(rawValue: kSecCSDoNotValidateResources)
        switch SecStaticCodeCheckValidity(code, flags, nil) {
        case errSecSuccess: break
        case errSecCSUnsigned: return .missing
        case errSecCSSignatureFailed, errSecCSSignatureInvalid: return .broken
        default: return .unreadable
        }
        return meets("anchor apple generic", code) ? .identified : .local
    }

    static func isApple(_ url: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code
        else { return false }
        return meets("anchor apple", code)
    }

    private static func meets(_ rule: String, _ code: SecStaticCode) -> Bool {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSDoNotValidateResources)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}

/// Uses the free ClamAV scanner when it's already installed.
public enum VirusScanner {
    public enum Outcome: Sendable {
        case clean
        case found([String])
        case failed

        /// Exit code for the command line: 0 clean, 1 flagged files, 2 scan failed.
        public var exitCode: Int32 {
            switch self {
            case .clean: return 0
            case .found: return 1
            case .failed: return 2
            }
        }
    }

    static let program = ["/opt/homebrew/bin/clamscan", "/usr/local/bin/clamscan"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    public static var isInstalled: Bool { program != nil }

    /// Where Homebrew and ClamAV keep the virus databases.
    static let databaseFolders = [
        "/opt/homebrew/var/lib/clamav",
        "/usr/local/var/lib/clamav",
        "/var/lib/clamav",
        "/usr/local/share/clamav",
    ]

    /// The files freshclam writes. The daily one is updated most often.
    static let databaseFiles = [
        "daily.cvd", "daily.cld", "main.cvd", "main.cld", "bytecode.cvd", "bytecode.cld",
    ]

    public enum Definitions: Sendable, Equatable {
        /// Days since the newest database file was written.
        case current(age: Int)
        case stale(age: Int)
        case missing
    }

    /// How old the newest virus database file is. A clean result means little
    /// when the definitions haven't been updated for weeks.
    public static func definitions(
        in folders: [URL]? = nil, now: Date = Date(), maxAgeDays: Int = 7
    ) -> Definitions {
        let roots = folders ?? databaseFolders.map { URL(fileURLWithPath: $0) }
        var newest: Date?
        for folder in roots {
            for name in databaseFiles {
                let values = try? folder.appendingPathComponent(name)
                    .resourceValues(forKeys: [.contentModificationDateKey])
                guard let date = values?.contentModificationDate else { continue }
                newest = max(newest ?? .distantPast, date)
            }
        }
        guard let newestDate = newest else { return .missing }
        let age = max(0, Calendar.current.dateComponents([.day], from: newestDate, to: now).day ?? 0)
        return age <= maxAgeDays ? .current(age: age) : .stale(age: age)
    }

    /// Reports only. ClamAV isn't asked to move or delete anything.
    public static func scan(_ folder: URL) -> Outcome {
        guard let program, let result = Tool.execute(program, [
            "--recursive", "--infected", "--no-summary", "--stdout", folder.path,
        ]) else { return .failed }
        return outcome(status: result.status, output: result.output)
    }

    static func outcome(status: Int32, output: Data) -> Outcome {
        switch status {
        case 0: return .clean
        case 1:
            let lines = String(decoding: output, as: UTF8.self).split(separator: "\n")
            return .found(lines.filter { $0.hasSuffix(" FOUND") }.map { String($0.dropLast(6)) })
        default: return .failed
        }
    }
}
