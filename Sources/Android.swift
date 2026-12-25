import AppKit
import SwiftUI

/// Un solo dispositivo Android 10, con l'emulatore ufficiale di Google.
/// I file si scaricano da dl.google.com sul Mac dell'utente, non sono inclusi nell'app.
enum AndroidSDK {
    struct Profile {
        let title: String
        let detail: String
        let width: Int
        let height: Int
        let density: Int
    }

    /// Meno pixel è il guadagno più grande: 480p disegna meno della metà dei pixel di 720p.
    static let profiles = [
        Profile(title: "Turbo (480p)", detail: "Massima fluidità, immagine meno nitida.", width: 854, height: 480, density: 160),
        Profile(title: "Bilanciato (576p)", detail: "Buon compromesso.", width: 1024, height: 576, density: 192),
        Profile(title: "Nitido (720p)", detail: "Solo per Mac potenti.", width: 1280, height: 720, density: 240)
    ]

    static let port = "5580"
    static let serial = "emulator-5580"
    static var adb: String { sdk + "/platform-tools/adb" }

    static var cores: Int {
        let logical = ProcessInfo.processInfo.activeProcessorCount
        return logical <= 4 ? 2 : min(6, logical - 2)
    }

    static var ram: Int {
        let gigabytes = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        if gigabytes >= 15 { return 4096 }
        if gigabytes >= 12 { return 3072 }
        return gigabytes >= 7.5 ? 2560 : 1536
    }

    @discardableResult
    static func shell(_ args: [String]) -> (ok: Bool, out: String) {
        Shell.run(adb, ["-s", serial, "shell"] + args)
    }

    static var booted: Bool {
        shell(["getprop", "sys.boot_completed"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "1"
    }

    /// App di Google non necessarie per giocare. Si disattivano soltanto: Play Store e servizi restano.
    static let bloat = [
        "com.google.android.youtube", "com.google.android.apps.maps", "com.google.android.apps.photos",
        "com.google.android.gm", "com.google.android.music", "com.google.android.videos",
        "com.google.android.apps.docs", "com.google.android.apps.messaging", "com.google.android.calendar",
        "com.google.android.apps.wellbeing"
    ]

    /// Animazioni spente, app superflue disattivate, Roblox precompilato.
    static func tune() {
        for scale in ["window_animation_scale", "transition_animation_scale", "animator_duration_scale"] {
            shell(["settings", "put", "global", scale, "0"])
        }
        for package in bloat { shell(["pm", "disable-user", "--user", "0", package]) }
        if shell(["pm", "path", "com.roblox.client"]).ok {
            shell(["cmd", "package", "compile", "-m", "speed", "-f", "com.roblox.client"])
        }
    }

    struct Package {
        let name: String
        let url: String
        let sha1: String
        let bytes: Double
        let folder: String // cartella in cui estrarre lo zip, relativa all'SDK
        let marker: String // file che esiste a installazione completata
    }

    /// Versioni fisse: la 32.1.15 è verificata per macOS 10.11+, dalla 33.1.24 serve macOS 11.
    static let packages = [
        Package(name: "Emulatore 32.1.15",
                url: "https://dl.google.com/android/repository/emulator-darwin_x64-10696886.zip",
                sha1: "5e53ac67e346cc9b575e2d8cbeac836456218f96", bytes: 309_355_067,
                folder: "", marker: "emulator/emulator"),
        Package(name: "Strumenti adb 34.0.5",
                url: "https://dl.google.com/android/repository/platform-tools_r34.0.5-darwin.zip",
                sha1: "2650ee512964f189f6a4838cf50a62f398349bbf", bytes: 11_194_858,
                folder: "", marker: "platform-tools/adb"),
        Package(name: "Android 10 con Play Store",
                url: "https://dl.google.com/android/repository/sys-img/google_apis_playstore/x86_64-29_r09.zip",
                sha1: "96569c901288b5c29f3699c481ac491eadf368d1", bytes: 1_328_071_660,
                folder: "system-images/android-29/google_apis_playstore",
                marker: "system-images/android-29/google_apis_playstore/x86_64/system.img")
    ]

    static let root = NSHomeDirectory() + "/Library/Application Support/MacOptimizer"
    static var sdk: String { root + "/sdk" }
    static var avdHome: String { root + "/avd" }
    static var logFile: String { root + "/emulatore.log" }
    static let avdName = "Android10"

    static var isInstalled: Bool {
        packages.allSatisfy { FileManager.default.fileExists(atPath: sdk + "/" + $0.marker) }
            && FileManager.default.fileExists(atPath: avdHome + "/\(avdName).ini")
    }

    static var hasVirtualization: Bool { Metrics.sysctlString("kern.ostype") == "Darwin" && hvSupport() }

    private static func hvSupport() -> Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.hv_support", &value, &size, nil, 0) == 0 && value == 1
    }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["ANDROID_SDK_ROOT"] = sdk
        env["ANDROID_HOME"] = sdk
        env["ANDROID_AVD_HOME"] = avdHome
        return env
    }

    static var profile: Profile {
        let stored = UserDefaults.standard.object(forKey: "android.profile") as? Int ?? 0
        return profiles[max(0, min(profiles.count - 1, stored))]
    }

    static func writeDevice() throws {
        let screen = profile
        let folder = avdHome + "/\(avdName).avd"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: sdk + "/platforms", withIntermediateDirectories: true)
        let config = [
            "AvdId=\(avdName)", "PlayStore.enabled=true", "abi.type=x86_64", "avd.ini.encoding=UTF-8",
            "hw.cpu.arch=x86_64", "hw.cpu.ncore=\(cores)", "hw.ramSize=\(ram)", "vm.heapSize=384",
            "hw.gps=no", "hw.accelerometer=no", "hw.sensors.proximity=no", "hw.sdCard=no", "fastboot.forceColdBoot=no",
            "disk.dataPartition.size=6G", "tag.id=google_apis_playstore", "tag.display=Google Play",
            "image.sysdir.1=system-images/android-29/google_apis_playstore/x86_64/",
            "hw.lcd.width=\(screen.width)", "hw.lcd.height=\(screen.height)", "hw.lcd.density=\(screen.density)", "hw.initialOrientation=landscape",
            "hw.gpu.enabled=yes", "hw.gpu.mode=host", "hw.keyboard=yes", "hw.audioInput=no",
            "hw.camera.back=none", "hw.camera.front=none", "showDeviceFrame=no"
        ].joined(separator: "\n") + "\n"
        try config.write(toFile: folder + "/config.ini", atomically: true, encoding: .utf8)
        let pointer = "avd.ini.encoding=UTF-8\npath=\(folder)\ntarget=android-29\n"
        try pointer.write(toFile: avdHome + "/\(avdName).ini", atomically: true, encoding: .utf8)
    }

    static func emulator(_ extra: [String]) throws -> Process {
        FileManager.default.createFile(atPath: logFile, contents: nil)
        let log = FileHandle(forWritingAtPath: logFile)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: sdk + "/emulator/emulator")
        p.arguments = ["-avd", avdName, "-port", port, "-no-boot-anim",
                       "-cores", String(cores), "-memory", String(ram), "-accel", "on"] + extra
        p.environment = environment
        if let handle = log {
            p.standardOutput = handle
            p.standardError = handle
        }
        try p.run()
        return p
    }
}

final class AndroidModel: ObservableObject {
    @Published var installed = AndroidSDK.isInstalled
    @Published var working = false
    @Published var running = false
    @Published var status = ""
    @Published var progress: Double = 0
    @Published var softwareGraphics = false
    @Published var noAudio = false
    @Published var profile = UserDefaults.standard.object(forKey: "android.profile") as? Int ?? 0 {
        didSet { UserDefaults.standard.set(profile, forKey: "android.profile") }
    }

    private var download: Process?
    private var emulator: Process?
    private var cancelled = false

    func install() {
        guard !working else { return }
        guard AndroidSDK.hasVirtualization else {
            status = "Questo Mac non supporta la virtualizzazione: Android non può funzionare."
            return
        }
        guard Metrics.disk().free > 12_000_000_000 else {
            status = "Servono almeno 12 GB liberi."
            return
        }
        working = true
        cancelled = false
        DispatchQueue.global(qos: .userInitiated).async {
            let error = self.performInstall()
            DispatchQueue.main.async {
                self.working = false
                self.installed = AndroidSDK.isInstalled
                self.status = error ?? "Installazione completata. Premi Avvia."
            }
        }
    }

    /// Restituisce nil se è andato tutto bene, altrimenti il messaggio di errore.
    func performInstall() -> String? {
        let files = FileManager.default
        let total = AndroidSDK.packages.reduce(0) { $0 + $1.bytes }
        var done = 0.0
        for package in AndroidSDK.packages {
            if !files.fileExists(atPath: AndroidSDK.sdk + "/" + package.marker) {
                let zip = AndroidSDK.root + "/" + (package.url as NSString).lastPathComponent
                let destination = AndroidSDK.sdk + "/" + package.folder
                do {
                    try files.createDirectory(atPath: destination, withIntermediateDirectories: true)
                } catch { return error.localizedDescription }
                if cancelled { return "Annullato." }
                if let problem = fetch(package, to: zip, done: done, total: total) { return problem }
                show("Controllo \(package.name)…")
                let hash = Shell.run("/usr/bin/shasum", ["-a", "1", zip]).out.prefix(40)
                if String(hash) != package.sha1 {
                    try? files.removeItem(atPath: zip)
                    return "File danneggiato: \(package.name). Riprova."
                }
                show("Estraggo \(package.name)…")
                // Si estrae a parte e si sposta solo alla fine: niente installazioni a metà.
                let temp = AndroidSDK.root + "/estrazione"
                try? files.removeItem(atPath: temp)
                let unzip = Shell.run("/usr/bin/ditto", ["-x", "-k", zip, temp])
                if !unzip.ok { return "Estrazione fallita: " + unzip.out }
                do {
                    for child in try files.contentsOfDirectory(atPath: temp) {
                        try? files.removeItem(atPath: destination + "/" + child)
                        try files.moveItem(atPath: temp + "/" + child, toPath: destination + "/" + child)
                    }
                } catch { return error.localizedDescription }
                try? files.removeItem(atPath: temp)
                try? files.removeItem(atPath: zip)
            }
            done += package.bytes
        }
        do { try AndroidSDK.writeDevice() } catch { return error.localizedDescription }
        return nil
    }

    private func fetch(_ package: AndroidSDK.Package, to zip: String, done: Double, total: Double) -> String? {
        let size: () -> Double = {
            ((try? FileManager.default.attributesOfItem(atPath: zip))?[.size] as? NSNumber)?.doubleValue ?? 0
        }
        if size() >= package.bytes { return nil }
        let curl = Process()
        curl.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        curl.arguments = ["-f", "-L", "-s", "--retry", "3", "-C", "-", "-o", zip, package.url]
        do { try curl.run() } catch { return error.localizedDescription }
        DispatchQueue.main.async { self.download = curl }
        while curl.isRunning {
            let fraction = (done + size()) / total
            DispatchQueue.main.async {
                self.progress = fraction
                self.status = "Scarico \(package.name)… \(Int(fraction * 100))%"
            }
            Thread.sleep(forTimeInterval: 1)
        }
        if cancelled { return "Annullato. Ripartirà da dove si era fermato." }
        return curl.terminationStatus == 0 ? nil : "Download interrotto. Controlla la connessione e riprova."
    }

    private func show(_ text: String) {
        DispatchQueue.main.async { self.status = text }
    }

    func cancel() {
        cancelled = true
        download?.terminate()
    }

    func start() {
        guard !running else { return }
        do {
            try AndroidSDK.writeDevice()
            let gpu = softwareGraphics ? "swiftshader_indirect" : "host"
            let process = try AndroidSDK.emulator(["-gpu", gpu] + (noAudio ? ["-no-audio"] : []))
            emulator = process
            running = true
            status = "Android si sta avviando. La prima volta può richiedere diversi minuti."
            tuneAfterBoot(process)
            DispatchQueue.global().async {
                process.waitUntilExit()
                DispatchQueue.main.async {
                    self.running = false
                    self.status = process.terminationStatus == 0 ? "Android chiuso."
                        : "L'emulatore si è fermato. Prova la grafica compatibile, o guarda il registro."
                }
            }
        } catch { status = error.localizedDescription }
    }

    private func tuneAfterBoot(_ process: Process) {
        DispatchQueue.global(qos: .utility).async {
            while process.isRunning && !AndroidSDK.booted { Thread.sleep(forTimeInterval: 5) }
            guard process.isRunning else { return }
            self.show("Ottimizzo Android…")
            AndroidSDK.tune()
            self.show("Android è pronto e ottimizzato.")
        }
    }

    func optimizeNow() {
        status = "Ottimizzo Android…"
        DispatchQueue.global(qos: .utility).async {
            AndroidSDK.tune()
            self.show("Ottimizzazione completata.")
        }
    }

    func stop() { emulator?.terminate() }

    func remove() {
        stop()
        do {
            try FileManager.default.removeItem(atPath: AndroidSDK.root)
            status = "Android rimosso."
        } catch { status = error.localizedDescription }
        installed = AndroidSDK.isInstalled
    }
}

struct AndroidPage: View {
    @ObservedObject var android: AndroidModel
    @State private var confirmInstall = false
    @State private var confirmRemove = false

    private var lowMemory: Bool { ProcessInfo.processInfo.physicalMemory < 8_000_000_000 }

    var body: some View {
        VStack(spacing: 16) {
            Card("Prima di usarlo") {
                Note("Android emulato consuma 2–4 GB di RAM: Roblox qui andrà peggio che nella versione per Mac. Usalo solo se ti serve Android.")
                Note("Roblox potrebbe rifiutare di funzionare sugli emulatori.")
                if lowMemory {
                    Text("Il tuo Mac ha meno di 8 GB di RAM: aspettati forti rallentamenti.")
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(.warn)
                }
            }
            Card("Dispositivo Android 10") {
                Note("Uno solo, orizzontale, con Play Store. Download di circa 1,6 GB; servono 12 GB liberi.")
                if !android.status.isEmpty { Note(android.status) }
                if android.working {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.line).frame(width: 320, height: 8)
                        Capsule().fill(Color.accent).frame(width: CGFloat(320 * min(1, android.progress)), height: 8)
                    }
                    Button("Annulla") { self.android.cancel() }.buttonStyle(PrimaryButtonStyle(filled: false))
                } else if !android.installed {
                    Button("Installa Android 10") { self.confirmInstall = true }.buttonStyle(PrimaryButtonStyle())
                } else {
                    ForEach(0..<AndroidSDK.profiles.count, id: \.self) { index in
                        Row(AndroidSDK.profiles[index].title, AndroidSDK.profiles[index].detail) {
                            Switch(on: self.android.profile == index) { self.android.profile = index }
                        }
                    }
                    Note("Su questo Mac: \(AndroidSDK.cores) core e \(AndroidSDK.ram) MB per Android. Il profilo vale dal prossimo avvio.")
                    Row("Senza audio", "Libera un po' di processore.") {
                        Switch(on: android.noAudio) { self.android.noAudio.toggle() }
                    }
                    Row("Grafica compatibile", "Più lenta. Solo se la finestra resta nera o si chiude.") {
                        Switch(on: android.softwareGraphics) { self.android.softwareGraphics.toggle() }
                    }
                    HStack {
                        if android.running {
                            Button("Spegni") { self.android.stop() }.buttonStyle(PrimaryButtonStyle())
                            Button("Riottimizza") { self.android.optimizeNow() }
                                .buttonStyle(PrimaryButtonStyle(filled: false))
                        } else {
                            Button("Avvia") { self.android.start() }.buttonStyle(PrimaryButtonStyle())
                            Button("Rimuovi") { self.confirmRemove = true }
                                .buttonStyle(PrimaryButtonStyle(filled: false))
                        }
                        Button("Apri registro") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: AndroidSDK.logFile))
                        }.buttonStyle(PrimaryButtonStyle(filled: false))
                    }
                }
            }
            Card("Per mettere Roblox") {
                Note("1. Avvia Android e apri Play Store.")
                Note("2. Accedi con il tuo account Google.")
                Note("3. Cerca Roblox e installalo. Poi abbassa la grafica nelle impostazioni del gioco.")
                Button("Licenza Android SDK") {
                    if let url = URL(string: "https://developer.android.com/studio/terms") { NSWorkspace.shared.open(url) }
                }.buttonStyle(PrimaryButtonStyle(filled: false))
            }
        }
        .alert(isPresented: $confirmInstall) {
            Alert(title: Text("Installare Android 10?"),
                  message: Text("Scarico circa 1,6 GB da Google. Continuando accetti la licenza Android SDK (developer.android.com/studio/terms)."),
                  primaryButton: .default(Text("Accetto e installo")) { self.android.install() },
                  secondaryButton: .cancel(Text("Annulla")))
        }
        .background(EmptyView().alert(isPresented: $confirmRemove) {
            Alert(title: Text("Rimuovere Android?"), message: Text("App, account e dati del dispositivo saranno cancellati."),
                  primaryButton: .destructive(Text("Rimuovi")) { self.android.remove() },
                  secondaryButton: .cancel(Text("Annulla")))
        })
    }
}

/// Usato solo in CI: installa, avvia senza finestra e controlla che Android si accenda.
func runAndroidTest() -> Int32 {
    print("virtualizzazione:", AndroidSDK.hasVirtualization)
    if let problem = AndroidModel().performInstall() {
        print("installazione fallita:", problem)
        return 1
    }
    guard let process = try? AndroidSDK.emulator(
        ["-no-window", "-no-audio", "-no-snapshot", "-gpu", "swiftshader_indirect"]) else { return 1 }
    var booted = false
    let deadline = Date(timeIntervalSinceNow: 900)
    while !booted && process.isRunning && Date() < deadline {
        Thread.sleep(forTimeInterval: 10)
        booted = AndroidSDK.booted
    }
    if booted {
        print("Android avviato, versione", AndroidSDK.shell(["getprop", "ro.build.version.release"]).out)
        AndroidSDK.tune()
        print("core:", AndroidSDK.shell(["nproc"]).out)
        print("schermo:", AndroidSDK.shell(["wm", "size"]).out)
        print("animazioni:", AndroidSDK.shell(["settings", "get", "global", "window_animation_scale"]).out)
        print("disattivate:", AndroidSDK.shell(["pm", "list", "packages", "-d"]).out)
    } else {
        print("Android non si è avviato")
    }
    print((try? String(contentsOfFile: AndroidSDK.logFile, encoding: .utf8)) ?? "")
    Shell.run(AndroidSDK.adb, ["-s", AndroidSDK.serial, "emu", "kill"])
    process.terminate()
    return booted ? 0 : 1
}
