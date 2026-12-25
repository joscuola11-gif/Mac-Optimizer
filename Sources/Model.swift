import AppKit
import Combine

final class AppModel: ObservableObject {
    @Published var memory = MemoryInfo()
    @Published var cpu: Double = 0
    @Published var diskFree: Double = 0
    @Published var diskTotal: Double = 1
    @Published var thermal = "Normale"
    @Published var diskKind = "Controllo…"
    @Published var processes: [ProcessRow] = []
    @Published var apps: [OpenApp] = []
    @Published var categories = CleanCategory.defaults()
    @Published var agents: [LaunchAgent] = []
    @Published var applied: Set<String> = []
    @Published var message = ""
    @Published var busy = false
    @Published var ping = ""
    @Published var keepAwake = false

    let cpuName = Metrics.sysctlString("machdep.cpu.brand_string")
    let macModel = Metrics.sysctlString("hw.model")
    let osVersion = ProcessInfo.processInfo.operatingSystemVersionString

    private var lastTicks = Metrics.cpuTicks()
    private var timer: Timer?
    private var activity: NSObjectProtocol?

    init() {
        refreshStats()
        refreshTweaks()
        refreshApps()
        refreshAgents()
        detectDisk()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refreshStats()
        }
    }

    func refreshStats() {
        memory = Metrics.memory()
        let ticks = Metrics.cpuTicks()
        let total = ticks.total - lastTicks.total
        if total > 0 { cpu = max(0, min(1, (ticks.busy - lastTicks.busy) / total)) }
        lastTicks = ticks
        let disk = Metrics.disk()
        diskFree = disk.free
        diskTotal = disk.total
        thermal = Metrics.thermal()
    }

    private func background<T>(_ work: @escaping () -> T, then: @escaping (T) -> Void) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            DispatchQueue.main.async {
                self.busy = false
                then(result)
            }
        }
    }

    private func detectDisk() {
        DispatchQueue.global().async {
            let out = Shell.run("/usr/sbin/diskutil", ["info", "/"]).out
            let line = out.split(separator: "\n").first { $0.contains("Solid State") }
            let kind: String
            if let found = line { kind = found.contains("Yes") ? "SSD" : "HDD (lento)" } else { kind = "Non rilevato" }
            DispatchQueue.main.async { self.diskKind = kind }
        }
    }

    func refreshProcesses() {
        DispatchQueue.global().async {
            let rows = Metrics.processes()
            DispatchQueue.main.async { self.processes = rows }
        }
    }

    func terminate(_ row: ProcessRow) {
        let ok = kill(row.id, SIGTERM) == 0
        message = ok ? "Chiusura richiesta a \(row.name)." : "Non riesco a chiudere \(row.name)."
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refreshProcesses() }
    }

    func refreshApps() { apps = OpenApp.load() }
    func refreshAgents() { agents = LaunchAgent.load() }
    func refreshTweaks() { applied = Set(Tweak.all.filter { $0.isApplied }.map { $0.id }) }

    func toggle(_ tweak: Tweak) {
        let wasApplied = tweak.isApplied
        background({ wasApplied ? tweak.revert() : tweak.apply() }) { ok in
            self.message = ok ? (wasApplied ? "Ripristinato: " : "Attivato: ") + tweak.title : "Modifica non riuscita."
            self.refreshTweaks()
        }
    }

    func setAllTweaks(_ on: Bool) {
        background({ Tweak.all.filter { on ? !$0.apply() : !$0.revert() }.count }) { failed in
            self.message = failed > 0 ? "\(failed) modifiche non riuscite."
                : (on ? "Tutte le ottimizzazioni sono attive." : "Impostazioni originali ripristinate.")
            self.refreshTweaks()
        }
    }

    /// Chiude con garbo le app scelte (chiedono di salvare) e poi avvia Roblox.
    func boost() {
        let chosen = apps.filter { $0.selected }
        chosen.forEach { _ = $0.app.terminate() }
        setKeepAwake(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.refreshApps()
            let started = Roblox.launch()
            self.message = "Chiusura richiesta a \(chosen.count) app. "
                + (started ? "Roblox è in avvio." : "Roblox non trovato in Applicazioni.")
        }
    }

    func setKeepAwake(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Modalità gioco")
        } else if !on, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
        keepAwake = activity != nil
    }

    func scan() {
        let list = categories
        background({ list.map { $0.measure() } }) { sizes in
            for (index, size) in sizes.enumerated() { self.categories[index].size = size }
            self.message = "Analisi completata."
        }
    }

    func clean() {
        let chosen = categories.filter { $0.selected }
        background({ chosen.reduce(0) { $0 + $1.clean() } }) { failed in
            self.message = failed == 0 ? "Pulizia completata. Lo spazio si libera svuotando il Cestino."
                : "Pulizia finita, \(failed) elementi in uso o protetti."
            self.scan()
        }
    }

    func toggle(_ agent: LaunchAgent) {
        message = agent.toggle() ? "Fatto. Vale dal prossimo accesso." : "Operazione non riuscita."
        refreshAgents()
    }

    func admin(_ command: StaticString, done: String) {
        message = Shell.admin(command) ? done : "Operazione annullata o non riuscita."
    }

    func testPing() {
        ping = "Test in corso…"
        DispatchQueue.global().async {
            let out = Shell.run("/sbin/ping", ["-c", "5", "-t", "8", "www.roblox.com"]).out
            var text = "Nessuna risposta dal server."
            if let line = out.split(separator: "\n").first(where: { $0.contains("min/avg/max") }),
               let values = line.split(separator: "=").last {
                let parts = values.split(separator: "/")
                if parts.count > 1, let average = Double(parts[1].trimmingCharacters(in: .whitespaces)) {
                    let grade = average < 60 ? "ottimo" : (average < 120 ? "accettabile" : "alto")
                    text = "Ping medio \(Int(average)) ms (\(grade))"
                }
            }
            DispatchQueue.main.async { self.ping = text }
        }
    }

    func openSettings(_ pane: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/PreferencePanes/\(pane).prefPane"))
    }
}
