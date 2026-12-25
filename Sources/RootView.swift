import SwiftUI

enum Page: Int, CaseIterable {
    case dashboard, monitor, game, remote, android, processes, tweaks, clean, startup, advanced

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .monitor: return "Monitor"
        case .remote: return "Controllo remoto"
        case .game: return "Gioco e Roblox"
        case .android: return "Android 10"
        case .processes: return "Processi"
        case .tweaks: return "Fluidità"
        case .clean: return "Pulizia"
        case .startup: return "Avvio"
        case .advanced: return "Avanzate"
        }
    }
}

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var android: AndroidModel
    let monitor: MonitorModel
    let remote: RemoteHost
    @State var page: Page = .dashboard

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(page.title).font(.system(size: 24, weight: .bold)).foregroundColor(.textMain)
                    Spacer()
                    if model.busy { Text("Attendi…").font(.system(size: 12)).foregroundColor(.warn) }
                }.padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 14)
                ScrollView {
                    content.padding(.horizontal, 24).padding(.bottom, 24)
                }
                if !model.message.isEmpty {
                    Text(model.message).font(.system(size: 12)).foregroundColor(.textMain)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.sidebar)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 860, minHeight: 600)
        .background(Color.appBackground)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Mac Optimizer").font(.system(size: 17, weight: .heavy)).foregroundColor(.textMain)
                .padding(.horizontal, 12).padding(.top, 38).padding(.bottom, 18)
            ForEach(Page.allCases, id: \.self) { item in
                Button(action: { self.page = item }) {
                    Text(item.title)
                        .font(.system(size: 13, weight: self.page == item ? .semibold : .regular))
                        .foregroundColor(self.page == item ? .white : .textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(ZStack {
                            if self.page == item { RoundedRectangle(cornerRadius: 8).fill(brandGradient) }
                        })
                        .contentShape(Rectangle())
                }.buttonStyle(PlainButtonStyle())
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(width: 190)
        .background(Color.sidebar)
    }

    private var content: some View {
        VStack {
            if page == .dashboard { DashboardPage(model: model) }
            if page == .monitor { MonitorPage(monitor: monitor) }
            if page == .remote { RemotePage(host: remote) }
            if page == .game { GamePage(model: model) }
            if page == .android { AndroidPage(android: android) }
            if page == .processes { ProcessPage(model: model) }
            if page == .tweaks { TweaksPage(model: model) }
            if page == .clean { CleanPage(model: model) }
            if page == .startup { StartupPage(model: model) }
            if page == .advanced { AdvancedPage(model: model) }
        }
    }
}
