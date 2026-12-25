import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let model = AppModel()
    let android = AndroidModel()
    let monitor = MonitorModel()
    let remote = RemoteHost()

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 660),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Mac Optimizer"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: RootView(model: model, android: android, monitor: monitor, remote: remote))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

func buildMenu() -> NSMenu {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Esci da Mac Optimizer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    return main
}

/// Usato solo in CI: salva un'immagine di ogni pagina per controllare la grafica.
func renderSnapshots(to folder: String) {
    let model = AppModel()
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for page in Page.allCases {
        let frame = NSRect(x: 0, y: 0, width: 960, height: 660)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        let view = NSHostingView(rootView: RootView(model: model, android: AndroidModel(), monitor: MonitorModel(), remote: RemoteHost(), page: page))
        window.contentView = view
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 2.5))
        if let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: image)
            let png = image.representation(using: .png, properties: [:])
            try? png?.write(to: URL(fileURLWithPath: "\(folder)/\(page.rawValue)-\(page).png"))
        }
        window.orderOut(nil)
    }
}

let application = NSApplication.shared
let arguments = CommandLine.arguments
if arguments.count > 2, arguments[1] == "--snapshot" {
    application.setActivationPolicy(.accessory)
    renderSnapshots(to: arguments[2])
    exit(0)
}
if arguments.count > 1, arguments[1] == "--android-test" {
    exit(runAndroidTest())
}
if arguments.count > 1, arguments[1] == "--remote-test" {
    runRemoteTest()
    exit(0)
}
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.mainMenu = buildMenu()
application.run()
