import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let appBackground = Color(hex: 0x0F1117)
    static let sidebar = Color(hex: 0x151823)
    static let card = Color(hex: 0x1B1F2C)
    static let line = Color(hex: 0x2A2F40)
    static let textMain = Color(hex: 0xF2F4FA)
    static let textDim = Color(hex: 0x939AB0)
    static let accent = Color(hex: 0x6C7CFF)
    static let accent2 = Color(hex: 0xA855F7)
    static let good = Color(hex: 0x34D399)
    static let warn = Color(hex: 0xFBBF24)
    static let bad = Color(hex: 0xF87171)
}

let brandGradient = LinearGradient(gradient: Gradient(colors: [.accent, .accent2]),
                                   startPoint: .topLeading, endPoint: .bottomTrailing)

struct Card<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(.textMain)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line, lineWidth: 1))
    }
}

struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundColor(.textDim)
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var filled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.textMain)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(ZStack {
                if filled {
                    RoundedRectangle(cornerRadius: 8).fill(brandGradient)
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(Color.line)
                }
            })
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Switch: View {
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? Color.accent : Color.line).frame(width: 40, height: 22)
                Circle().fill(Color.white).frame(width: 18, height: 18).padding(.horizontal, 2)
            }
        }.buttonStyle(PlainButtonStyle())
    }
}

struct Row<Trailing: View>: View {
    let title: String
    let detail: String
    let trailing: Trailing

    init(_ title: String, _ detail: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundColor(.textMain).lineLimit(1)
                if !detail.isEmpty { Note(detail) }
            }
            Spacer()
            trailing
        }
    }
}

struct Gauge: View {
    let title: String
    let value: Double // 0...1
    let caption: String

    private var color: Color { value < 0.65 ? .good : (value < 0.85 ? .warn : .bad) }

    var body: some View {
        Card(title) {
            HStack {
                Spacer()
                ZStack {
                    Circle().stroke(Color.line, lineWidth: 10)
                    Circle().trim(from: 0, to: CGFloat(max(0.005, min(1, value))))
                        .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(value * 100))%").font(.system(size: 22, weight: .bold)).foregroundColor(.textMain)
                }.frame(width: 100, height: 100)
                Spacer()
            }
            HStack { Spacer(); Note(caption); Spacer() }
        }
    }
}
