import SwiftUI

struct DashboardPage: View {
    @ObservedObject var model: AppModel

    private var pressure: (String, Color) {
        switch model.memory.pressure {
        case 4: return ("Critica: chiudi qualcosa prima di giocare", .bad)
        case 2: return ("Alta: conviene usare la Modalità gioco", .warn)
        default: return ("Normale", .good)
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                Gauge(title: "Memoria RAM", value: model.memory.used / model.memory.total,
                      caption: "\(formatBytes(model.memory.used)) di \(formatBytes(model.memory.total))")
                Gauge(title: "Processore", value: model.cpu, caption: "Carico attuale")
                Gauge(title: "Disco", value: 1 - model.diskFree / model.diskTotal,
                      caption: "\(formatBytes(model.diskFree)) liberi")
            }
            Card("Stato del Mac") {
                HStack {
                    Circle().fill(pressure.1).frame(width: 9, height: 9)
                    Text("Pressione memoria: \(pressure.0)").font(.system(size: 13)).foregroundColor(.textMain)
                }
                info("Swap usato", formatBytes(model.memory.swapUsed))
                info("RAM compressa", formatBytes(model.memory.compressed))
                info("Temperatura", model.thermal)
                info("Tipo di disco", model.diskKind)
                info("Modello", model.macModel)
                info("CPU", model.cpuName)
                info("Sistema", "macOS " + model.osVersion)
            }
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.textDim)
            Spacer()
            Text(value).foregroundColor(.textMain).lineLimit(1)
        }.font(.system(size: 12))
    }
}

struct GamePage: View {
    @ObservedObject var model: AppModel
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 16) {
            Card("Modalità gioco") {
                Note("Chiude le app selezionate (ti chiederanno di salvare), impedisce lo stop dello schermo e avvia Roblox.")
                ForEach(model.apps) { app in
                    Row(app.name, "") {
                        Switch(on: app.selected) {
                            if let i = self.model.apps.firstIndex(where: { $0.id == app.id }) {
                                self.model.apps[i].selected.toggle()
                            }
                        }
                    }
                }
                if model.apps.isEmpty { Note("Nessun'altra app aperta: ottimo.") }
                HStack {
                    Button("Avvia Modalità gioco") { self.confirm = true }.buttonStyle(PrimaryButtonStyle())
                    Button("Aggiorna elenco") { self.model.refreshApps() }.buttonStyle(PrimaryButtonStyle(filled: false))
                    Spacer()
                    Text("Schermo sempre acceso").font(.system(size: 12)).foregroundColor(.textDim)
                    Switch(on: model.keepAwake) { self.model.setKeepAwake(!self.model.keepAwake) }
                }
            }
            Card("Impostazioni consigliate dentro Roblox") {
                Note("1. Esc → Impostazioni → Modalità grafica: Manuale.")
                Note("2. Qualità grafica a 1–3. È la modifica che conta di più.")
                Note("3. Gioca in finestra non troppo grande: meno pixel, più FPS.")
                Note("4. Se c'è il limite FPS, mettilo a 60 (o 30 se scatta o scalda).")
                Note("5. Schermo Retina: in Preferenze → Monitor scegli “Testo più grande”.")
                Button("Apri Preferenze Monitor") { self.model.openSettings("Displays") }
                    .buttonStyle(PrimaryButtonStyle(filled: false))
            }
            Card("Connessione") {
                Row("Test del ping", model.ping.isEmpty ? "Il lag di rete non dipende dalla RAM." : model.ping) {
                    Button("Prova") { self.model.testPing() }.buttonStyle(PrimaryButtonStyle(filled: false))
                }
            }
        }
        .alert(isPresented: $confirm) {
            Alert(title: Text("Avviare la Modalità gioco?"),
                  message: Text("Chiuderò \(model.apps.filter { $0.selected }.count) app. Salva il lavoro aperto."),
                  primaryButton: .default(Text("Avvia")) { self.model.boost() },
                  secondaryButton: .cancel(Text("Annulla")))
        }
    }
}

struct ProcessPage: View {
    @ObservedObject var model: AppModel
    @State private var target: ProcessRow?

    var body: some View {
        Card("Chi sta usando la RAM") {
            Note("I tuoi 25 processi più pesanti. Chiudi solo quelli che riconosci.")
            Button("Aggiorna") { self.model.refreshProcesses() }.buttonStyle(PrimaryButtonStyle(filled: false))
            ForEach(model.processes) { row in
                Row(row.name, "\(formatBytes(row.memory)) • CPU \(Int(row.cpu))%") {
                    Button("Chiudi") { self.target = row }.buttonStyle(PrimaryButtonStyle(filled: false))
                }
            }
        }
        .onAppear { self.model.refreshProcesses() }
        .alert(item: $target) { row in
            Alert(title: Text("Chiudere \(row.name)?"), message: Text("I dati non salvati andranno persi."),
                  primaryButton: .destructive(Text("Chiudi")) { self.model.terminate(row) },
                  secondaryButton: .cancel(Text("Annulla")))
        }
    }
}

struct TweaksPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Card("Animazioni ed effetti") {
                Note("Rendono il Mac più scattante. Non aumentano gli FPS di Roblox. Ogni modifica si può annullare.")
                HStack {
                    Button("Attiva tutte") { self.model.setAllTweaks(true) }.buttonStyle(PrimaryButtonStyle())
                    Button("Ripristina tutto") { self.model.setAllTweaks(false) }
                        .buttonStyle(PrimaryButtonStyle(filled: false))
                }
                ForEach(Tweak.all) { tweak in
                    Row(tweak.title, tweak.detail) {
                        Switch(on: self.model.applied.contains(tweak.id)) { self.model.toggle(tweak) }
                    }
                }
            }
            Card("Trasparenze e movimento") {
                Note("macOS protegge queste opzioni: in Accessibilità → Monitor attiva “Riduci movimento” e “Riduci trasparenza”.")
                Button("Apri Accessibilità") { self.model.openSettings("UniversalAccessPref") }
                    .buttonStyle(PrimaryButtonStyle(filled: false))
            }
        }
    }
}

struct CleanPage: View {
    @ObservedObject var model: AppModel
    @State private var confirm = false

    var body: some View {
        Card("Pulizia disco") {
            Note("Serve spazio libero (almeno 10–15 GB) perché lo swap funzioni bene. I file vanno nel Cestino.")
            ForEach(model.categories) { item in
                Row(item.title, item.detail) {
                    Text(item.size > 0 ? formatBytes(item.size) : "—")
                        .font(.system(size: 12)).foregroundColor(.textDim)
                    Switch(on: item.selected) {
                        if let i = self.model.categories.firstIndex(where: { $0.id == item.id }) {
                            self.model.categories[i].selected.toggle()
                        }
                    }
                }
            }
            HStack {
                Button("Analizza") { self.model.scan() }.buttonStyle(PrimaryButtonStyle(filled: false))
                Button("Pulisci selezionati") { self.confirm = true }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .onAppear { self.model.scan() }
        .alert(isPresented: $confirm) {
            Alert(title: Text("Procedere con la pulizia?"),
                  message: Text(model.categories.contains { $0.selected && $0.permanent }
                    ? "Il contenuto del Cestino sarà cancellato per sempre."
                    : "Chiudi prima le app aperte. I file finiscono nel Cestino."),
                  primaryButton: .destructive(Text("Pulisci")) { self.model.clean() },
                  secondaryButton: .cancel(Text("Annulla")))
        }
    }
}

struct StartupPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Card("Elementi login") {
                Note("Le app che si aprono all'accesso si tolgono da Utenti e Gruppi → Elementi login.")
                Button("Apri Utenti e Gruppi") { self.model.openSettings("Accounts") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            Card("Servizi in background") {
                Note("LaunchAgents del tuo utente. Spento = spostato in una cartella a parte, riattivabile.")
                ForEach(model.agents) { agent in
                    Row(agent.id.replacingOccurrences(of: ".plist", with: ""), "") {
                        Switch(on: agent.enabled) { self.model.toggle(agent) }
                    }
                }
                if model.agents.isEmpty { Note("Nessun servizio trovato.") }
            }
        }
        .onAppear { self.model.refreshAgents() }
    }
}

struct AdvancedPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Card("Attività in background (richiede password)") {
                action("Spotlight", "L'indicizzazione usa CPU e disco. Spento, la ricerca non si aggiorna.",
                       off: { self.model.admin("/usr/bin/mdutil -a -i off", done: "Spotlight in pausa. Ricordati di riattivarlo.") },
                       on: { self.model.admin("/usr/bin/mdutil -a -i on", done: "Spotlight riattivato.") })
                action("Backup Time Machine", "Evita che un backup parta mentre giochi.",
                       off: { self.model.admin("/usr/bin/tmutil disable", done: "Backup automatici sospesi. Riattivali dopo.") },
                       on: { self.model.admin("/usr/bin/tmutil enable", done: "Backup automatici riattivati.") })
            }
            Card("Memoria") {
                Row("Svuota la cache dei file", "Comando purge: effetto temporaneo, spesso minimo.") {
                    Button("Esegui") { self.model.admin("/usr/sbin/purge", done: "Cache svuotata.") }
                        .buttonStyle(PrimaryButtonStyle(filled: false))
                }
            }
            Card("Scheda grafica (solo MacBook Pro con due GPU)") {
                Note("Forza la GPU dedicata: più FPS, più calore. Usalo con l'alimentatore. Sugli altri Mac non fa nulla.")
                HStack {
                    Button("GPU dedicata") { self.model.admin("/usr/bin/pmset -a gpuswitch 1", done: "GPU dedicata richiesta.") }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Automatica") { self.model.admin("/usr/bin/pmset -a gpuswitch 2", done: "Scelta GPU automatica.") }
                        .buttonStyle(PrimaryButtonStyle(filled: false))
                }
            }
            Card("I miglioramenti veri per un Mac con DDR3") {
                Note("• SSD al posto dell'HDD: la differenza più grande se il Dashboard dice HDD.")
                Note("• 8 GB o più di RAM, se il tuo modello permette di aggiungerla.")
                Note("• Ventole e prese d'aria pulite, Mac su una superficie rigida.")
                Note("• Riavvia prima di una sessione lunga.")
            }
        }
    }

    private func action(_ title: String, _ detail: String,
                        off: @escaping () -> Void, on: @escaping () -> Void) -> some View {
        Row(title, detail) {
            Button("Sospendi", action: off).buttonStyle(PrimaryButtonStyle())
            Button("Riattiva", action: on).buttonStyle(PrimaryButtonStyle(filled: false))
        }
    }
}
