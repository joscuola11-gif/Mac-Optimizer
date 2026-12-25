import AppKit
import IOKit
import SwiftUI

/// Lettura dei sensori Apple SMC (Mac Intel). Sola lettura, non serve la password.
final class SMC {
    private var connection: io_connect_t = 0

    init?() {
        let service = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }

    deinit { IOServiceClose(connection) }

    private func call(_ input: [UInt8]) -> [UInt8]? {
        var output = [UInt8](repeating: 0, count: 80)
        var size = 80
        let result = IOConnectCallStructMethod(connection, 2, input, 80, &output, &size)
        return result == KERN_SUCCESS && output[40] == 0 ? output : nil
    }

    private func word(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
    }

    private func put(_ value: UInt32, _ bytes: inout [UInt8], _ offset: Int) {
        for i in 0..<4 { bytes[offset + i] = UInt8((value >> (8 * UInt32(i))) & 255) }
    }

    func read(_ key: String) -> Double? {
        let code = key.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        var input = [UInt8](repeating: 0, count: 80)
        put(code, &input, 0)
        input[42] = 9 // informazioni sulla chiave
        guard let info = call(input) else { return nil }
        let length = word(info, 28)
        let type = word(info, 32)
        put(length, &input, 28)
        input[42] = 5 // lettura
        guard let data = call(input) else { return nil }
        switch type {
        case 0x73703738: // "sp78"
            return Double(Int16(bitPattern: UInt16(data[48]) << 8 | UInt16(data[49]))) / 256
        case 0x666c7420: // "flt "
            return Double(Float(bitPattern: word(data, 48)))
        case 0x66706532: // "fpe2"
            return Double(UInt16(data[48]) << 8 | UInt16(data[49])) / 4
        default:
            return nil
        }
    }

    func cpuTemperature() -> Double? {
        for key in ["TC0P", "TC0D", "TC0E", "TC0F", "TCXC"] {
            if let value = read(key), value > 1, value < 125 { return value }
        }
        return nil
    }
}

struct Sample {
    var cpu: Double = 0
    var ram: Double = 0
    var temperature: Double? = nil
    var fan: Double? = nil
    var speedLimit: Int? = nil // percentuale: sotto 100 il Mac sta rallentando per il calore
}

final class MonitorModel: ObservableObject {
    @Published var samples: [Sample] = []
    var latest: Sample { samples.last ?? Sample() }

    private let smc = SMC()
    private var lastTicks = Metrics.cpuTicks()
    private var timer: Timer?
    private var panel: NSPanel?

    init() {
        sample()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.sample() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        var next = Sample()
        let ticks = Metrics.cpuTicks()
        let total = ticks.total - lastTicks.total
        next.cpu = total > 0 ? max(0, min(1, (ticks.busy - lastTicks.busy) / total)) : 0
        lastTicks = ticks
        let memory = Metrics.memory()
        next.ram = memory.used / memory.total
        next.temperature = smc?.cpuTemperature()
        next.fan = smc?.read("F0Ac")
        DispatchQueue.global(qos: .utility).async {
            let out = Shell.run("/usr/bin/pmset", ["-g", "therm"]).out
            if let line = out.split(separator: "\n").first(where: { $0.contains("CPU_Speed_Limit") }),
               let value = line.split(separator: "=").last {
                next.speedLimit = Int(value.trimmingCharacters(in: .whitespaces))
            }
            DispatchQueue.main.async {
                self.samples.append(next)
                if self.samples.count > 60 { self.samples.removeFirst(self.samples.count - 60) }
            }
        }
    }

    /// Finestrella sempre in primo piano da tenere sopra il gioco.
    func togglePanel() {
        if let open = panel, open.isVisible {
            open.close()
            return
        }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 250, height: 54),
                             styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                             backing: .buffered, defer: false)
        window.title = "Monitor"
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: MiniMonitor(monitor: self))
        if let screen = NSScreen.main?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: screen.maxX - 270, y: screen.maxY - 10))
        }
        window.orderFrontRegardless()
        panel = window
    }
}

func temperatureText(_ value: Double?) -> String {
    guard let degrees = value else { return "n.d." }
    return "\(Int(degrees))°C"
}

struct MiniMonitor: View {
    @ObservedObject var monitor: MonitorModel

    var body: some View {
        HStack(spacing: 18) {
            item("CPU", "\(Int(monitor.latest.cpu * 100))%")
            item("RAM", "\(Int(monitor.latest.ram * 100))%")
            item("TEMP", temperatureText(monitor.latest.temperature))
        }
        .padding(10)
        .frame(width: 250, height: 54)
        .background(Color.appBackground)
    }

    private func item(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 9, weight: .bold)).foregroundColor(.textDim)
            Text(value).font(.system(size: 16, weight: .bold)).foregroundColor(.textMain)
        }.frame(width: 62)
    }
}

struct Chart: View {
    let values: [Double] // 0...1
    let color: Color

    var body: some View {
        GeometryReader { area in
            Path { path in
                let step = area.size.width / 59
                let start = 60 - self.values.count
                for (i, value) in self.values.enumerated() {
                    let point = CGPoint(x: CGFloat(start + i) * step,
                                        y: area.size.height * CGFloat(1 - max(0, min(1, value))))
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }.stroke(self.color, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
        .frame(height: 70)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.appBackground))
    }
}

struct MonitorPage: View {
    @ObservedObject var monitor: MonitorModel

    private var verdict: (String, Color) {
        let now = monitor.latest
        if let limit = now.speedLimit, limit < 100 {
            return ("Il processore è rallentato al \(limit)% per il calore: raffredda il Mac.", .bad)
        }
        if now.ram > 0.9 { return ("La RAM è quasi piena: chiudi altre app.", .warn) }
        if now.cpu > 0.9 { return ("Il processore è al limite: abbassa la grafica.", .warn) }
        return ("Nessun collo di bottiglia evidente.", .good)
    }

    var body: some View {
        VStack(spacing: 16) {
            Card("Diagnosi") {
                HStack {
                    Circle().fill(verdict.1).frame(width: 9, height: 9)
                    Text(verdict.0).font(.system(size: 13)).foregroundColor(.textMain)
                }
                Button("Mostra / nascondi mini monitor") { self.monitor.togglePanel() }
                    .buttonStyle(PrimaryButtonStyle())
                Note("Il mini monitor resta sopra le altre finestre mentre giochi. Grafici: ultimi 2 minuti.")
            }
            Card("CPU — \(Int(monitor.latest.cpu * 100))%") {
                Chart(values: monitor.samples.map { $0.cpu }, color: .accent)
            }
            Card("RAM — \(Int(monitor.latest.ram * 100))%") {
                Chart(values: monitor.samples.map { $0.ram }, color: .accent2)
            }
            Card("Temperatura CPU — \(temperatureText(monitor.latest.temperature))") {
                Chart(values: monitor.samples.compactMap { $0.temperature.map { $0 / 105 } }, color: .warn)
                if monitor.latest.temperature == nil { Note("Sensore non disponibile su questo Mac.") }
                if monitor.latest.fan != nil { Note("Ventola: \(Int(monitor.latest.fan ?? 0)) giri/min") }
            }
        }
    }
}
