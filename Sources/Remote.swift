import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CommonCrypto
import SwiftUI

// Controllo remoto: questo Mac si fa comandare dall'app Windows.
// Spento all'avvio, codice nuovo a ogni accensione, tutto cifrato, avviso sempre visibile.
// Il protocollo è lo stesso di windows/RemoteClient.cs.

enum Crypto {
    static func random(_ count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, count) }
        return data
    }

    static func hmac(_ key: Data, _ parts: [Data]) -> Data {
        let message = parts.reduce(Data(), +)
        var out = Data(count: 32)
        out.withUnsafeMutableBytes { o in
            key.withUnsafeBytes { k in
                message.withUnsafeBytes { m in
                    CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256), k.baseAddress, key.count,
                           m.baseAddress, message.count, o.baseAddress)
                }
            }
        }
        return out
    }

    /// Deriva la chiave dal codice. Volutamente lento, per rendere inutile provarli tutti.
    static func derive(_ code: String, salt: Data) -> Data {
        var out = [UInt8](repeating: 0, count: 32)
        let saltBytes = [UInt8](salt)
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), code, code.utf8.count, saltBytes, saltBytes.count,
                             CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000, &out, 32)
        return Data(out)
    }

    static func aes(_ operation: Int, key: Data, iv: Data, input: Data) -> Data? {
        var out = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128)
        let capacity = out.count
        var moved = 0
        let status = key.withUnsafeBytes { k in
            iv.withUnsafeBytes { v in
                input.withUnsafeBytes { i in
                    CCCrypt(CCOperation(operation), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                            k.baseAddress, key.count, v.baseAddress, i.baseAddress, input.count,
                            &out, capacity, &moved)
                }
            }
        }
        return status == Int32(kCCSuccess) ? Data(out[0..<moved]) : nil
    }

    static func equal(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// Canale cifrato su un socket: [lunghezza][IV][dati AES][HMAC con numero di sequenza].
final class SecureChannel {
    let socket: Int32
    private var sendKey = Data(), sendMac = Data(), receiveKey = Data(), receiveMac = Data()
    private var sent: UInt64 = 0
    private var received: UInt64 = 0

    init(socket: Int32) { self.socket = socket }

    func readExactly(_ count: Int) -> Data? {
        var buffer = [UInt8](repeating: 0, count: count)
        var done = 0
        while done < count {
            let n = buffer.withUnsafeMutableBytes { recv(socket, $0.baseAddress! + done, count - done, 0) }
            if n <= 0 { return nil }
            done += n
        }
        return Data(buffer)
    }

    func writeAll(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        var done = 0
        while done < bytes.count {
            let n = bytes.withUnsafeBytes { Darwin.send(socket, $0.baseAddress! + done, bytes.count - done, 0) }
            if n <= 0 { return false }
            done += n
        }
        return true
    }

    /// Autentica entrambe le parti senza mai trasmettere il codice.
    func handshake(code: String) -> Bool {
        let serverNonce = Crypto.random(16)
        guard writeAll(Data("MOR1".utf8) + serverNonce),
              let answer = readExactly(48) else { return false }
        let clientNonce = Data(answer.prefix(16))
        let proof = Data(answer.suffix(32))
        let master = Crypto.derive(code, salt: serverNonce)
        let expected = Crypto.hmac(master, [Data("client".utf8), serverNonce, clientNonce])
        guard Crypto.equal(proof, expected) else { return false }
        guard writeAll(Crypto.hmac(master, [Data("server".utf8), clientNonce, serverNonce])) else { return false }
        receiveKey = Crypto.hmac(master, [Data("c2s-enc".utf8), clientNonce])
        receiveMac = Crypto.hmac(master, [Data("c2s-mac".utf8), clientNonce])
        sendKey = Crypto.hmac(master, [Data("s2c-enc".utf8), clientNonce])
        sendMac = Crypto.hmac(master, [Data("s2c-mac".utf8), clientNonce])
        return true
    }

    private func sequence(_ value: UInt64) -> Data {
        var big = value.bigEndian
        return Data(bytes: &big, count: 8)
    }

    func send(_ message: Data) -> Bool {
        let iv = Crypto.random(16)
        guard let encrypted = Crypto.aes(kCCEncrypt, key: sendKey, iv: iv, input: message) else { return false }
        let mac = Crypto.hmac(sendMac, [sequence(sent), iv, encrypted])
        sent += 1
        var length = UInt32(16 + encrypted.count + 32).bigEndian
        return writeAll(Data(bytes: &length, count: 4) + iv + encrypted + mac)
    }

    func receive(limit: Int = 4096) -> Data? {
        guard let header = readExactly(4) else { return nil }
        let length = header.reduce(0) { $0 << 8 | Int($1) }
        guard length >= 64, length <= limit, let body = readExactly(length) else { return nil }
        let iv = Data(body.prefix(16))
        let encrypted = Data(body.dropFirst(16).dropLast(32))
        let mac = Data(body.suffix(32))
        guard Crypto.equal(mac, Crypto.hmac(receiveMac, [sequence(received), iv, encrypted])) else { return nil }
        received += 1
        return Crypto.aes(kCCDecrypt, key: receiveKey, iv: iv, input: encrypted)
    }
}

/// Cattura lo schermo e restituisce solo il rettangolo cambiato dall'ultima volta.
final class ScreenGrabber {
    private typealias CaptureFunction = @convention(c) (UInt32) -> Unmanaged<CGImage>?
    // Cercata a runtime: gli SDK recenti la nascondono, ma su Catalina è l'unica disponibile.
    private static let capture: CaptureFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGDisplayCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: CaptureFunction.self)
    }()

    private var previous: [UInt8] = []
    private var lastWidth = 0
    private var lastQuality = 0

    private func be(_ values: [Int]) -> Data {
        var data = Data()
        for value in values { data.append(UInt8((value >> 8) & 255)); data.append(UInt8(value & 255)) }
        return data
    }

    /// 'F' riquadro + JPEG, 'S' niente di nuovo, 'E' cattura non riuscita.
    func grab(maxWidth: Int, quality: Int) -> Data {
        guard let source = ScreenGrabber.capture?(CGMainDisplayID())?.takeRetainedValue() else {
            return Data("E".utf8)
        }
        let width = min(source.width, max(320, maxWidth))
        let height = max(1, source.height * width / source.width)
        let row = width * 4
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: row, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let pointer = context.data else { return Data("E".utf8) }
        context.interpolationQuality = .medium
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = pointer.bindMemory(to: UInt8.self, capacity: row * height)

        let full = previous.count != row * height || width != lastWidth || quality != lastQuality
        var top = 0, bottom = height - 1, left = 0, right = width - 1
        if !full {
            top = -1
            left = width
            right = -1
            previous.withUnsafeBytes { old in
                let oldBase = old.baseAddress!
                for y in 0..<height where memcmp(oldBase + y * row, pointer + y * row, row) != 0 {
                    if top < 0 { top = y }
                    bottom = y
                    let a = (oldBase + y * row).assumingMemoryBound(to: UInt32.self)
                    let b = UnsafeRawPointer(pointer + y * row).assumingMemoryBound(to: UInt32.self)
                    var x = 0
                    while x < left && a[x] == b[x] { x += 1 }
                    left = min(left, x)
                    x = width - 1
                    while x > right && a[x] == b[x] { x -= 1 }
                    right = max(right, x)
                }
            }
            if top < 0 { return Data("S".utf8) }
        }
        previous = Array(UnsafeBufferPointer(start: pixels, count: row * height))
        lastWidth = width
        lastQuality = quality

        let area = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        guard let image = context.makeImage()?.cropping(to: area),
              let jpeg = NSBitmapImageRep(cgImage: image).representation(
                using: .jpeg, properties: [.compressionFactor: Double(quality) / 100]) else {
            return Data("E".utf8)
        }
        return Data("F".utf8) + be([left, top, Int(area.width), Int(area.height), width, height]) + jpeg
    }
}

/// Trasforma i messaggi ricevuti in mouse e tastiera (serve il permesso di Accessibilità).
final class InputInjector {
    private var flags = CGEventFlags()
    private var keys = Set<CGKeyCode>()
    private var buttons = Set<Int>()
    private var position = CGPoint.zero
    private var lastClick = (time: Date.distantPast, point: CGPoint.zero, button: -1)
    private var clickCount: Int64 = 1

    /// Scan code PC (posizione fisica del tasto) → codice tasto Mac.
    private static let plain: [Int: CGKeyCode] = [
        0x01: 53, 0x02: 18, 0x03: 19, 0x04: 20, 0x05: 21, 0x06: 23, 0x07: 22, 0x08: 26, 0x09: 28, 0x0A: 25,
        0x0B: 29, 0x0C: 27, 0x0D: 24, 0x0E: 51, 0x0F: 48, 0x10: 12, 0x11: 13, 0x12: 14, 0x13: 15, 0x14: 17,
        0x15: 16, 0x16: 32, 0x17: 34, 0x18: 31, 0x19: 35, 0x1A: 33, 0x1B: 30, 0x1C: 36, 0x1D: 59, 0x1E: 0,
        0x1F: 1, 0x20: 2, 0x21: 3, 0x22: 5, 0x23: 4, 0x24: 38, 0x25: 40, 0x26: 37, 0x27: 41, 0x28: 39,
        0x29: 50, 0x2A: 56, 0x2B: 42, 0x2C: 6, 0x2D: 7, 0x2E: 8, 0x2F: 9, 0x30: 11, 0x31: 45, 0x32: 46,
        0x33: 43, 0x34: 47, 0x35: 44, 0x36: 60, 0x37: 67, 0x38: 58, 0x39: 49, 0x3A: 57, 0x3B: 122,
        0x3C: 120, 0x3D: 99, 0x3E: 118, 0x3F: 96, 0x40: 97, 0x41: 98, 0x42: 100, 0x43: 101, 0x44: 109,
        0x47: 89, 0x48: 91, 0x49: 92, 0x4A: 78, 0x4B: 86, 0x4C: 87, 0x4D: 88, 0x4E: 69, 0x4F: 83,
        0x50: 84, 0x51: 85, 0x52: 82, 0x53: 65, 0x56: 10, 0x57: 103, 0x58: 111
    ]
    private static let extended: [Int: CGKeyCode] = [
        0x1C: 76, 0x1D: 62, 0x35: 75, 0x38: 61, 0x47: 115, 0x48: 126, 0x49: 116, 0x4B: 123, 0x4D: 124,
        0x4F: 119, 0x50: 125, 0x51: 121, 0x52: 114, 0x53: 117, 0x5B: 55, 0x5C: 54
    ]
    private static let modifiers: [CGKeyCode: CGEventFlags] = [
        55: .maskCommand, 54: .maskCommand, 56: .maskShift, 60: .maskShift,
        58: .maskAlternate, 61: .maskAlternate, 59: .maskControl, 62: .maskControl
    ]

    func key(scan: Int, isExtended: Bool, down: Bool) {
        var found = isExtended ? InputInjector.extended[scan] : InputInjector.plain[scan]
        // Sulle tastiere ISO (italiana) questi due tasti sono scambiati.
        if KBGetLayoutType(Int16(LMGetKbdType())) == PhysicalKeyboardLayoutType(kKeyboardISO) {
            if found == 50 { found = 10 } else if found == 10 { found = 50 }
        }
        guard let code = found else { return }
        post(code, down: down)
    }

    private func post(_ code: CGKeyCode, down: Bool) {
        if down { keys.insert(code) } else { keys.remove(code) }
        if let flag = InputInjector.modifiers[code] {
            if down { flags.insert(flag) } else { flags.remove(flag) }
        }
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    private func point(_ x: Int, _ y: Int) -> CGPoint {
        let screen = CGDisplayBounds(CGMainDisplayID())
        return CGPoint(x: screen.minX + CGFloat(x) / 65535 * (screen.width - 1),
                       y: screen.minY + CGFloat(y) / 65535 * (screen.height - 1))
    }

    private func mouse(_ type: CGEventType, _ button: Int, clicks: Int64 = 0) {
        let which: CGMouseButton = button == 0 ? .left : (button == 1 ? .right : .center)
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: position, mouseButton: which)
        if clicks > 0 { event?.setIntegerValueField(.mouseEventClickState, value: clicks) }
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    func move(_ x: Int, _ y: Int) {
        position = point(x, y)
        if buttons.contains(0) {
            mouse(.leftMouseDragged, 0, clicks: clickCount)
        } else if buttons.contains(1) {
            mouse(.rightMouseDragged, 1)
        } else if buttons.contains(2) {
            mouse(.otherMouseDragged, 2)
        } else {
            mouse(.mouseMoved, 0)
        }
    }

    func button(_ button: Int, _ x: Int, _ y: Int, down: Bool) {
        position = point(x, y)
        if down {
            buttons.insert(button)
            let near = abs(position.x - lastClick.point.x) < 5 && abs(position.y - lastClick.point.y) < 5
            let quick = Date().timeIntervalSince(lastClick.time) < NSEvent.doubleClickInterval
            clickCount = near && quick && lastClick.button == button ? clickCount + 1 : 1
            lastClick = (Date(), position, button)
        } else {
            buttons.remove(button)
        }
        let types: [CGEventType] = down ? [.leftMouseDown, .rightMouseDown, .otherMouseDown]
                                        : [.leftMouseUp, .rightMouseUp, .otherMouseUp]
        mouse(types[max(0, min(2, button))], button, clicks: clickCount)
    }

    func scroll(_ delta: Int) {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                            wheel1: Int32(delta / 3), wheel2: 0, wheel3: 0)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    /// Alla disconnessione niente tasti o pulsanti devono restare premuti.
    func releaseAll() {
        for code in keys { post(code, down: false) }
        for held in buttons {
            let types: [CGEventType] = [.leftMouseUp, .rightMouseUp, .otherMouseUp]
            mouse(types[max(0, min(2, held))], held)
        }
        buttons.removeAll()
        flags = CGEventFlags()
    }
}

final class RemoteHost: ObservableObject {
    static let port: UInt16 = 5959

    @Published var active = false
    @Published var code = ""
    @Published var peer: String?
    @Published var status = ""

    private let lock = NSLock()
    private var listener: Int32 = -1
    private var client: Int32 = -1
    private var failures = 0
    private var activity: NSObjectProtocol?
    private var panel: NSPanel?

    /// 8 caratteri senza lettere ambigue, circa mille miliardi di combinazioni.
    static func newCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<8).map { _ in alphabet[Int(arc4random_uniform(UInt32(alphabet.count)))] })
    }

    static func addresses() -> [String] {
        var result: [String] = []
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return result }
        defer { freeifaddrs(first) }
        var cursor = first
        while let item = cursor {
            let entry = item.pointee
            if let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
               entry.ifa_flags & UInt32(IFF_UP) != 0, entry.ifa_flags & UInt32(IFF_LOOPBACK) == 0 {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                            nil, 0, NI_NUMERICHOST)
                let text = String(cString: host)
                if isPrivate(text) { result.append(text) }
            }
            cursor = entry.ifa_next
        }
        return result
    }

    /// Solo rete di casa (o VPN tipo Tailscale): mai connessioni da internet.
    static func isPrivate(_ ip: String) -> Bool {
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31), (100, 64...127): return true
        default: return false
        }
    }

    func start(fixedCode: String? = nil) {
        guard !active else { return }
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = RemoteHost.port.bigEndian
        address.sin_addr.s_addr = 0
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, Darwin.listen(descriptor, 4) == 0 else {
            Darwin.close(descriptor)
            status = "Porta \(RemoteHost.port) occupata."
            return
        }
        listener = descriptor
        failures = 0
        code = fixedCode ?? RemoteHost.newCode()
        active = true
        status = "In attesa dell'app Windows."
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Controllo remoto")
        let secret = code
        Thread.detachNewThread { self.acceptLoop(descriptor, secret) }
    }

    func stop() {
        guard active else { return }
        active = false
        lock.lock()
        Darwin.shutdown(listener, SHUT_RDWR)
        Darwin.close(listener)
        listener = -1
        if client >= 0 { Darwin.shutdown(client, SHUT_RDWR) }
        lock.unlock()
        code = ""
        status = "Controllo remoto spento."
        if let current = activity { ProcessInfo.processInfo.endActivity(current) }
        activity = nil
    }

    /// Chiude la connessione in corso e spegne: per collegarsi di nuovo serve un codice nuovo.
    func disconnect() { stop() }

    private func acceptLoop(_ descriptor: Int32, _ secret: String) {
        while true {
            var address = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let connection = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(descriptor, $0, &length) }
            }
            if connection < 0 { return }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &address.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
            let ip = String(cString: text)
            lock.lock()
            let free = client < 0 && RemoteHost.isPrivate(ip)
            if free { client = connection }
            lock.unlock()
            if free {
                Thread.detachNewThread { self.serve(connection, ip, secret) }
            } else {
                Darwin.close(connection)
            }
        }
    }

    private func setTimeout(_ descriptor: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &time, size)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &time, size)
    }

    private func serve(_ connection: Int32, _ ip: String, _ secret: String) {
        var yes: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(connection, IPPROTO_TCP, TCP_NODELAY, &yes, size)
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &yes, size)
        setTimeout(connection, seconds: 10)
        let channel = SecureChannel(socket: connection)
        let injector = InputInjector()
        defer {
            injector.releaseAll()
            lock.lock()
            Darwin.close(connection)
            client = -1
            lock.unlock()
            DispatchQueue.main.async { self.connected(nil) }
        }
        guard channel.handshake(code: secret) else {
            DispatchQueue.main.async { self.wrongCode(ip) }
            return
        }
        setTimeout(connection, seconds: 30)
        DispatchQueue.main.async { self.connected(ip) }
        let grabber = ScreenGrabber()
        var lastFrame = Date.distantPast
        while true {
            let keepGoing: Bool = autoreleasepool {
                guard let message = channel.receive(), let type = message.first else { return false }
                let body = [UInt8](message.dropFirst())
                func u16(_ i: Int) -> Int { i + 1 < body.count ? Int(body[i]) << 8 | Int(body[i + 1]) : 0 }
                switch type {
                case UInt8(ascii: "N") where body.count >= 3:
                    // Al massimo circa 30 immagini al secondo, per non scaldare il Mac.
                    let wait = 0.033 - Date().timeIntervalSince(lastFrame)
                    if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                    lastFrame = Date()
                    let reply = grabber.grab(maxWidth: u16(1), quality: max(20, min(90, Int(body[0]))))
                    if reply.first == UInt8(ascii: "S") { Thread.sleep(forTimeInterval: 0.03) }
                    return channel.send(reply)
                case UInt8(ascii: "M") where body.count >= 4: injector.move(u16(0), u16(2))
                case UInt8(ascii: "D") where body.count >= 5: injector.button(Int(body[0]), u16(1), u16(3), down: true)
                case UInt8(ascii: "U") where body.count >= 5: injector.button(Int(body[0]), u16(1), u16(3), down: false)
                case UInt8(ascii: "W") where body.count >= 2: injector.scroll(Int(Int16(bitPattern: UInt16(u16(0)))))
                case UInt8(ascii: "K") where body.count >= 4:
                    injector.key(scan: u16(2), isExtended: body[1] != 0, down: body[0] != 0)
                default: break
                }
                return true
            }
            if !keepGoing { return }
        }
    }

    private func wrongCode(_ ip: String) {
        guard active else { return }
        failures += 1
        status = "Codice sbagliato da \(ip)."
        if failures >= 5 {
            stop()
            status = "Troppi codici sbagliati: controllo remoto spento."
        }
    }

    private func connected(_ ip: String?) {
        peer = ip
        if let address = ip {
            status = "Collegato: \(address)"
            showIndicator()
        } else {
            panel?.orderOut(nil)
            if active { status = "In attesa dell'app Windows." }
        }
    }

    private func showIndicator() {
        let window = panel ?? NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 32),
                                      styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        if panel == nil {
            window.level = .statusBar
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.contentView = NSHostingView(rootView: RemoteIndicator(host: self))
            panel = window
        }
        if let screen = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: screen.midX - 170, y: screen.maxY - 66))
        }
        window.orderFrontRegardless()
    }

    /// Chiede a macOS i due permessi necessari.
    static func requestPermissions() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        typealias Request = @convention(c) () -> Bool
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGRequestScreenCaptureAccess") {
            _ = unsafeBitCast(symbol, to: Request.self)()
        }
    }
}

struct RemoteIndicator: View {
    @ObservedObject var host: RemoteHost

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(Color.white).frame(width: 8, height: 8)
            Text("Controllo remoto attivo \(host.peer ?? "")")
                .font(.system(size: 12, weight: .bold)).foregroundColor(.white).lineLimit(1)
            Button(action: { self.host.disconnect() }) {
                Text("Interrompi").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: 0xB91C1C))
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(Color.white))
            }.buttonStyle(PlainButtonStyle())
        }
        .frame(width: 340, height: 32)
        .background(Capsule().fill(Color(hex: 0xDC2626)))
    }
}

struct RemotePage: View {
    @ObservedObject var host: RemoteHost

    private var prettyCode: String { "\(host.code.prefix(4))-\(host.code.suffix(4))" }

    var body: some View {
        VStack(spacing: 16) {
            Card("Fatti controllare dal tuo PC Windows") {
                Row("Controllo remoto", "Chi ha il codice vede lo schermo e usa mouse e tastiera.") {
                    Switch(on: host.active) { if self.host.active { self.host.stop() } else { self.host.start() } }
                }
                if !host.status.isEmpty { Note(host.status) }
                if host.active {
                    info("Codice", prettyCode)
                    info("Indirizzo del Mac", RemoteHost.addresses().joined(separator: "  o  "))
                    Note("Scrivi indirizzo e codice nella pagina “Controllo remoto” dell'app Windows.")
                }
            }
            Card("La prima volta") {
                Note("macOS chiede due permessi: Registrazione schermo e Accessibilità (Sicurezza e Privacy → Privacy). Dopo averli dati, chiudi e riapri l'app.")
                Note("Dopo un aggiornamento dell'app potresti doverli togliere e rimettere.")
                Button("Richiedi i permessi") { RemoteHost.requestPermissions() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            Card("Sicurezza") {
                Note("Funziona solo sulla rete di casa (o una VPN come Tailscale). La connessione è cifrata.")
                Note("Dai il codice solo a chi vuoi far entrare: può fare tutto quello che fai tu.")
            }
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundColor(.textDim)
            Spacer()
            Text(value).font(.system(size: 20, weight: .bold, design: .monospaced)).foregroundColor(.textMain)
        }
    }
}

/// Usato solo in CI: accende il controllo remoto con un codice noto per due minuti.
func runRemoteTest() {
    let host = RemoteHost()
    host.start(fixedCode: "TESTTEST")
    print("in ascolto:", host.active, host.status)
    fflush(stdout)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 150))
}
