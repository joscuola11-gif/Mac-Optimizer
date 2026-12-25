import AppKit
import Darwin

/// Wrapper sui comandi di sistema e sulle metriche del Mac.
enum Shell {
    @discardableResult
    static func run(_ path: String, _ args: [String]) -> (ok: Bool, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (false, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(data: data, encoding: .utf8) ?? "")
    }

    /// Chiede la password di amministratore con la finestra standard di macOS.
    /// `command` deve essere una stringa fissa scritta nel codice, mai input esterno.
    static func admin(_ command: StaticString) -> Bool {
        let source = "do shell script \"\(command)\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil
    }
}

struct MemoryInfo {
    var total: Double = 1
    var used: Double = 0
    var compressed: Double = 0
    var swapUsed: Double = 0
    var pressure: Int = 1 // 1 normale, 2 attenzione, 4 critica
}

struct ProcessRow: Identifiable {
    let id: Int32
    let name: String
    let cpu: Double
    let memory: Double
}

enum Metrics {
    static func sysctlString(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
        return String(cString: buffer)
    }

    static func memory() -> MemoryInfo {
        var info = MemoryInfo()
        info.total = Double(ProcessInfo.processInfo.physicalMemory)

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let page = Double(sysconf(_SC_PAGESIZE))
            info.compressed = Double(stats.compressor_page_count) * page
            let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
            info.used = max(0, app + Double(stats.wire_count)) * page + info.compressed
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            info.swapUsed = Double(swap.xsu_used)
        }

        var level: Int32 = 1
        var levelSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelSize, nil, 0) == 0 {
            info.pressure = Int(level)
        }
        return info
    }

    static func cpuTicks() -> (busy: Double, total: Double) {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        let user = Double(info.cpu_ticks.0)
        let system = Double(info.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3)
        return (user + system + nice, user + system + idle + nice)
    }

    static func disk() -> (free: Double, total: Double) {
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        let free = (attributes?[.systemFreeSize] as? NSNumber)?.doubleValue ?? 0
        let total = (attributes?[.systemSize] as? NSNumber)?.doubleValue ?? 1
        return (free, total)
    }

    static func thermal() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Normale"
        case .fair: return "Tiepido"
        case .serious: return "Caldo"
        case .critical: return "Surriscaldato"
        @unknown default: return "Sconosciuto"
        }
    }

    /// Chiuderli disconnette l'utente o blocca l'interfaccia: non vengono mai elencati.
    static let protected: Set<String> = [
        "loginwindow", "Dock", "Finder", "SystemUIServer", "launchd", "cfprefsd", "distnoted",
        "lsd", "pboard", "talagent", "universalaccessd", "hidd", "coreaudiod", "WindowServer"
    ]

    /// Processi dell'utente corrente, ordinati per RAM occupata.
    static func processes() -> [ProcessRow] {
        let output = Shell.run("/bin/ps", ["-axo", "pid=,uid=,%cpu=,rss=,comm="]).out
        let me = getuid()
        let ownPid = ProcessInfo.processInfo.processIdentifier
        var rows: [ProcessRow] = []
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard parts.count == 5,
                  let pid = Int32(parts[0]), let uid = UInt32(parts[1]),
                  uid == me, pid != ownPid else { continue }
            let cpu = Double(parts[2].replacingOccurrences(of: ",", with: ".")) ?? 0
            let rss = (Double(parts[3]) ?? 0) * 1024
            let name = (String(parts[4]) as NSString).lastPathComponent
            if protected.contains(name) { continue }
            rows.append(ProcessRow(id: pid, name: name, cpu: cpu, memory: rss))
        }
        return Array(rows.sorted { $0.memory > $1.memory }.prefix(25))
    }
}

func formatBytes(_ value: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
}
