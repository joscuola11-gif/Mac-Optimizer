import AppKit

// MARK: - Modifiche alle preferenze di macOS (tutte reversibili)

struct Tweak: Identifiable {
    let id: String
    let title: String
    let detail: String
    let domain: String
    let key: String
    let type: String   // "-bool" oppure "-float" / "-string"
    let value: String
    let restart: String? // processo da riavviare

    static let all: [Tweak] = [
        Tweak(id: "launchanim", title: "Niente animazione di apertura app",
              detail: "Le icone del Dock non rimbalzano più.",
              domain: "com.apple.dock", key: "launchanim", type: "-bool", value: "false", restart: "Dock"),
        Tweak(id: "mineffect", title: "Riduci a icona con effetto Scala",
              detail: "Più leggero dell'effetto Lampada di Aladino.",
              domain: "com.apple.dock", key: "mineffect", type: "-string", value: "scale", restart: "Dock"),
        Tweak(id: "expose", title: "Mission Control veloce",
              detail: "Accorcia l'animazione quando passi tra le finestre.",
              domain: "com.apple.dock", key: "expose-animation-duration", type: "-float", value: "0.1", restart: "Dock"),
        Tweak(id: "autohidedelay", title: "Dock senza ritardo",
              detail: "Se il Dock è nascosto, compare subito.",
              domain: "com.apple.dock", key: "autohide-delay", type: "-float", value: "0", restart: "Dock"),
        Tweak(id: "windowanim", title: "Finestre senza animazioni",
              detail: "Vale per le app aperte da ora in poi.",
              domain: "-g", key: "NSAutomaticWindowAnimationsEnabled", type: "-bool", value: "false", restart: nil),
        Tweak(id: "resize", title: "Ridimensionamento istantaneo",
              detail: "Fogli e finestre si adattano senza transizione.",
              domain: "-g", key: "NSWindowResizeTime", type: "-float", value: "0.001", restart: nil),
        Tweak(id: "finder", title: "Finder senza animazioni",
              detail: "Il Finder si riavvia per applicare la modifica.",
              domain: "com.apple.finder", key: "DisableAllAnimations", type: "-bool", value: "true", restart: "Finder")
    ]

    private var backupKey: String { "backup." + id }

    var isApplied: Bool { UserDefaults.standard.string(forKey: backupKey) != nil }

    /// Salva il valore precedente prima di scrivere, così il ripristino è esatto.
    func apply() -> Bool {
        if isApplied { return true }
        let old = Shell.run("/usr/bin/defaults", ["read", domain, key])
        let backup = old.ok ? old.out.trimmingCharacters(in: .whitespacesAndNewlines) : "__assente__"
        guard Shell.run("/usr/bin/defaults", ["write", domain, key, type, value]).ok else { return false }
        UserDefaults.standard.set(backup, forKey: backupKey)
        restartTarget()
        return true
    }

    func revert() -> Bool {
        guard let backup = UserDefaults.standard.string(forKey: backupKey) else { return true }
        let ok: Bool
        if backup == "__assente__" {
            ok = Shell.run("/usr/bin/defaults", ["delete", domain, key]).ok
        } else {
            var old = backup
            if type == "-bool" { old = (backup == "1") ? "true" : "false" }
            ok = Shell.run("/usr/bin/defaults", ["write", domain, key, type, old]).ok
        }
        if ok {
            UserDefaults.standard.removeObject(forKey: backupKey)
            restartTarget()
        }
        return ok
    }

    private func restartTarget() {
        if let target = restart { Shell.run("/usr/bin/killall", [target]) }
    }
}

// MARK: - Pulizia disco

struct CleanCategory: Identifiable {
    let id: String
    let title: String
    let detail: String
    let folders: [String]
    let permanent: Bool // true solo per il Cestino
    var size: Double = 0
    var selected = false

    static func defaults() -> [CleanCategory] {
        [
            CleanCategory(id: "roblox", title: "Cache e log di Roblox",
                          detail: "Chiudi Roblox prima. Il primo avvio dopo sarà più lento.",
                          folders: ["Library/Caches/com.roblox.RobloxPlayer", "Library/Caches/com.roblox.Roblox", "Library/Logs/Roblox"],
                          permanent: false, selected: true),
            CleanCategory(id: "caches", title: "Cache delle app",
                          detail: "File temporanei ricreati quando servono. Le cache di Apple non si toccano.",
                          folders: ["Library/Caches"], permanent: false),
            CleanCategory(id: "logs", title: "Registri (log)",
                          detail: "Diari di diagnostica delle app.",
                          folders: ["Library/Logs"], permanent: false, selected: true),
            CleanCategory(id: "trash", title: "Svuota il Cestino",
                          detail: "Definitivo. Può richiedere Accesso completo al disco.",
                          folders: [".Trash"], permanent: true)
        ]
    }

    private var items: [URL] {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        var result: [URL] = []
        for folder in folders {
            let url = home.appendingPathComponent(folder)
            let children = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            result += children.filter { !$0.lastPathComponent.hasPrefix("com.apple.") }
        }
        return result
    }

    static func sizeOf(_ url: URL) -> Double {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        var total = Double((try? url.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
        if let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) {
            for case let file as URL in walker {
                total += Double((try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    func measure() -> Double { items.reduce(0) { $0 + CleanCategory.sizeOf($1) } }

    /// Restituisce il numero di elementi che non è stato possibile rimuovere.
    func clean() -> Int {
        var failed = 0
        for item in items {
            do {
                if permanent {
                    try FileManager.default.removeItem(at: item)
                } else {
                    try FileManager.default.trashItem(at: item, resultingItemURL: nil)
                }
            } catch { failed += 1 }
        }
        return failed
    }
}

// MARK: - Programmi in avvio automatico

struct LaunchAgent: Identifiable {
    let id: String // nome del file
    let enabled: Bool

    static var activeFolder: String { NSHomeDirectory() + "/Library/LaunchAgents" }
    static var disabledFolder: String { NSHomeDirectory() + "/Library/LaunchAgents.disabled" }

    static func load() -> [LaunchAgent] {
        func list(_ folder: String, _ enabled: Bool) -> [LaunchAgent] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            return names.filter { $0.hasSuffix(".plist") }.map { LaunchAgent(id: $0, enabled: enabled) }
        }
        return (list(activeFolder, true) + list(disabledFolder, false)).sorted { $0.id < $1.id }
    }

    func toggle() -> Bool {
        let from = (enabled ? LaunchAgent.activeFolder : LaunchAgent.disabledFolder) + "/" + id
        let toFolder = enabled ? LaunchAgent.disabledFolder : LaunchAgent.activeFolder
        let to = toFolder + "/" + id
        do {
            try FileManager.default.createDirectory(atPath: toFolder, withIntermediateDirectories: true)
            if enabled { Shell.run("/bin/launchctl", ["unload", "-w", from]) }
            try FileManager.default.moveItem(atPath: from, toPath: to)
            if !enabled { Shell.run("/bin/launchctl", ["load", "-w", to]) }
            return true
        } catch { return false }
    }
}

// MARK: - App aperte e Roblox

struct OpenApp: Identifiable {
    let id: Int32
    let name: String
    var selected: Bool
    let app: NSRunningApplication

    static let heavy = ["com.google.Chrome", "org.mozilla.firefox", "com.apple.Safari", "com.hnc.Discord",
                        "com.spotify.client", "com.microsoft.teams", "us.zoom.xos", "com.valvesoftware.steam",
                        "com.apple.Photos", "com.apple.mail", "com.microsoft.edgemac", "com.operasoftware.Opera"]

    static func load() -> [OpenApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
            let bundle = app.bundleIdentifier ?? ""
            if bundle == "com.apple.finder" || bundle.lowercased().contains("roblox") { return nil }
            return OpenApp(id: app.processIdentifier, name: app.localizedName ?? bundle,
                           selected: heavy.contains(bundle), app: app)
        }.sorted { $0.name < $1.name }
    }
}

enum Roblox {
    static var path: String? {
        let candidates = ["/Applications/Roblox.app", NSHomeDirectory() + "/Applications/Roblox.app"]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    static func launch() -> Bool {
        guard let found = path else { return false }
        return NSWorkspace.shared.open(URL(fileURLWithPath: found))
    }
}
