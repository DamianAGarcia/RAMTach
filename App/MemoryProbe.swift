import Foundation
import Darwin

struct SystemMemory {
    var total: UInt64 = 0
    var used: UInt64 = 0        // matches Activity Monitor's "Memory Used"
    var appMemory: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var swapUsed: UInt64 = 0
    var pressure: PressureLevel = .normal

    var usedFraction: Double { total == 0 ? 0 : min(1, Double(used) / Double(total)) }
    static let zero = SystemMemory()
}

/// One row in the app list. Helper processes are grouped under their parent .app
/// (so all "Google Chrome Helper" processes count toward "Google Chrome").
struct ProcessGroup: Identifiable {
    let name: String
    var bytes: UInt64
    var pids: [pid_t]
    /// Executable path of each pid when it was seen, so a quit can check the pid
    /// still belongs to the same program (pids get reused).
    var paths: [pid_t: String] = [:]
    let isAI: Bool
    let bundlePath: String?
    /// True if any process in the group lives in a system location.
    var isSystem: Bool
    var id: String { name }

    private static let protectedNames: Set<String> = [
        "Finder", "Dock", "WindowServer", "WindowServer (display)", "loginwindow",
        "SystemUIServer", "ControlCenter", "RAMTach", "RAM Watch",
    ]

    /// Whether RAMTach will quit this group at all. Enforced in AppState.quit too,
    /// not just by hiding buttons.
    var canQuit: Bool { !isSystem && !Self.protectedNames.contains(name) }
}

enum AIKeywords {
    static let defaultList =
        "ollama, llama, lm studio, lmstudio, mlx, koboldcpp, gpt4all, msty, llamafile, whisper, comfyui, localai, vllm, anythingllm, jan"

    static func parse(_ text: String) -> [String] {
        text.lowercased()
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// Turns cryptic process names into something a person recognizes.
enum FriendlyNames {
    static let claudeCode = "Claude Code"

    private static let known: [String: String] = [
        "com.apple.WebKit.WebContent": "Web content (Safari, Mail…)",
        "com.apple.WebKit.GPU": "Web graphics (Safari, Mail…)",
        "com.apple.WebKit.Networking": "Web networking (Safari, Mail…)",
        "MTLCompilerService": "Graphics shader compiler",
        "WindowServer": "WindowServer (display)",
        "NotificationCenter": "Notification Center",
        "chronod": "Widgets (chronod)",
        "mds_stores": "Spotlight indexing",
        "mds": "Spotlight indexing",
        "mdworker_shared": "Spotlight indexing",
        "photoanalysisd": "Photos analysis",
        "mediaanalysisd": "Media analysis",
        "backupd": "Time Machine",
        "softwareupdated": "Software Update",
        "com.apple.appkit.xpc.openAndSavePanelService": "Open & Save dialog",
    ]

    static func display(_ raw: String, path: String) -> String {
        // Claude Code's CLI: bundled by the Claude app (…/claude-code/<version>/…/claude.app)
        // or installed on its own (~/.local/bin/claude, ~/.local/share/claude/versions/…).
        if raw.lowercased() == "claude",
           path.contains("/claude-code/") || path.contains("/.local/") || !path.contains(".app/") {
            return claudeCode
        }
        return known[raw] ?? raw
    }
}

enum MemoryProbe {
    private static let host = mach_host_self()

    static func system() -> SystemMemory {
        var result = SystemMemory()
        result.total = ProcessInfo.processInfo.physicalMemory

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let page = UInt64(vm_kernel_page_size)
            let internalPages = UInt64(stats.internal_page_count)
            let purgeable = UInt64(stats.purgeable_count)
            result.appMemory = (internalPages > purgeable ? internalPages - purgeable : 0) * page
            result.wired = UInt64(stats.wire_count) * page
            result.compressed = UInt64(stats.compressor_page_count) * page
            result.cached = (UInt64(stats.external_page_count) + purgeable) * page
            result.used = result.appMemory + result.wired + result.compressed
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            result.swapUsed = swap.xsu_used
        }

        var level: Int32 = 1
        var levelSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelSize, nil, 0) == 0 {
            // macOS reports 1 (normal), 2 (warning) and 4 (critical). Treat anything
            // in between as a warning rather than silently calling it normal.
            result.pressure = level >= 4 ? .critical : (level >= 2 ? .warning : .normal)
        }
        return result
    }

    static func processGroups(aiKeywords: [String]) -> [ProcessGroup] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let found = pids.withUnsafeMutableBufferPointer {
            proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size))
        }

        var groups: [String: ProcessGroup] = [:]
        for pid in pids.prefix(Int(max(found, 0))) where pid > 0 {
            guard let footprint = physFootprint(pid), footprint > 0 else { continue }
            let path = executablePath(pid)
            let (rawName, bundle) = groupName(for: path)
            let name = FriendlyNames.display(rawName, path: path)
            guard !name.isEmpty else { continue }

            if groups[name] == nil {
                let lower = name.lowercased()
                let isAI = aiKeywords.contains { keyword in
                    keyword.count <= 3 ? lower == keyword : lower.contains(keyword)
                }
                groups[name] = ProcessGroup(name: name, bytes: 0, pids: [], isAI: isAI,
                                            bundlePath: bundle, isSystem: false)
            }
            groups[name]!.bytes += footprint
            groups[name]!.pids.append(pid)
            groups[name]!.paths[pid] = path
            if isSystemPath(path) { groups[name]!.isSystem = true }
        }
        return groups.values.sorted { $0.bytes > $1.bytes }
    }

    /// "Physical footprint" is the same number Activity Monitor shows in its Memory column.
    /// On Apple Silicon it includes GPU (Metal) memory a model has allocated.
    private static func physFootprint(_ pid: pid_t) -> UInt64? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

    static func isSystemPath(_ path: String) -> Bool {
        path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/")
            || path.hasPrefix("/usr/sbin/") || path.hasPrefix("/sbin/")
    }

    static func executablePath(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(cString: buffer) : ""
    }

    private static func groupName(for path: String) -> (String, String?) {
        guard !path.isEmpty else { return ("", nil) }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        if let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) {
            let bundle = parts[...index].joined(separator: "/")
            return (String(parts[index].dropLast(4)), bundle)
        }
        return (String(parts.last ?? ""), nil)
    }
}
