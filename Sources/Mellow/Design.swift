import SwiftUI
import DictationCore

enum Palette {
    static let signal = Color(red: 0.39, green: 0.47, blue: 0.97)
    static let graphite = Color(red: 0.095, green: 0.10, blue: 0.12)
    static func paper(_ dark: Bool) -> Color {
        dark ? Color(red: 0.092, green: 0.096, blue: 0.106) : .white
    }
    static func rail(_ dark: Bool) -> Color {
        dark ? Color(red: 0.069, green: 0.073, blue: 0.083) : Color(red: 0.964, green: 0.967, blue: 0.976)
    }
}

struct Mark: View {
    var body: some View {
        HStack(spacing: 2.1) {
            ForEach([6, 13, 19, 10, 15], id: \.self) { height in
                Capsule().fill(.white).frame(width: 2.45, height: CGFloat(height))
            }
        }
        .frame(width: 33, height: 33)
        .background(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.045)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.14)))
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
    }
}

struct PageButton: View {
    let page: Page
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        let dark = scheme == .dark
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: page.icon).font(.system(size: 15, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Palette.signal : Color.secondary)
                Text(page.rawValue).font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                Spacer()
            }
            .foregroundStyle(Color.primary.opacity(selected ? 0.96 : 0.72))
            .padding(.horizontal, 12).frame(height: 38)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(dark ? Color(white: 0.158) : Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.07)))
                        .shadow(color: .black.opacity(0.045), radius: 2, y: 1)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.045))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduced ? nil : .easeOut(duration: 0.12), value: hovering)
    }
}

struct Key: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View {
        Text(name).font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 7).frame(minWidth: 28, minHeight: 22)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.13)))
            .foregroundStyle(.primary.opacity(0.78))
    }
}

struct MinorAction: ButtonStyle {
    var prominent = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark
        return configuration.label.font(.system(size: 12.5, weight: .medium))
            .padding(.horizontal, 13).frame(height: 30)
            .foregroundStyle(prominent ? (dark ? Palette.graphite : Color.white) : Color.primary)
            .background(prominent ? (dark ? Color.white : Palette.graphite) : Color.primary.opacity(0.025),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(prominent ? 0 : 0.13)))
            .opacity(!enabled ? 0.45 : (configuration.isPressed ? 0.67 : 1))
    }
}

struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 15, weight: .semibold)).tracking(-0.25)
    }
}

struct Surface: ViewModifier {
    var focused = false
    func body(content: Content) -> some View {
        content
            .background(Color.primary.opacity(0.017), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(focused ? Palette.signal.opacity(0.68) : .primary.opacity(0.11),
                              lineWidth: focused ? 1.5 : 1))
    }
}

/// A static family of cubic curves. No clocks, textures or display links at rest.
struct SignalArt: View, Equatable {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            for i in 0..<27 {
                let t = CGFloat(i) / 26.0
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h * (0.61 + 0.14 * t)))
                p.addCurve(to: CGPoint(x: w * 0.53, y: h * (0.53 - 0.21 * t)),
                           control1: CGPoint(x: w * 0.23, y: h * (0.58 + 0.68 * t)),
                           control2: CGPoint(x: w * 0.32, y: h * (0.00 + 1.35 * t)))
                p.addCurve(to: CGPoint(x: w * 1.06, y: h * (0.24 + 0.65 * t)),
                           control1: CGPoint(x: w * 0.72, y: h * (1.06 - 1.58 * t)),
                           control2: CGPoint(x: w * 0.82, y: h * (0.24 + 0.72 * t)))
                let ink = Color(red: 0.64 + 0.19 * t, green: 0.76, blue: 1)
                context.stroke(p, with: .linearGradient(Gradient(colors: [
                    ink.opacity(0), ink.opacity(0.46), ink.opacity(0.86), ink.opacity(0.32)
                ]), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)), lineWidth: 0.7)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ShortcutKey: View {
    let option: Bool
    let down: Bool
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        ZStack {
            shape.fill(Color(white: 0.07)).offset(y: 6)
                .overlay(shape.stroke(.white.opacity(0.23), lineWidth: 0.8).offset(y: 6))
            ZStack {
                shape.fill(LinearGradient(colors: [Color(white: 0.33), Color(white: 0.125)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.65), .white.opacity(0.15)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
                Text(option ? "option" : "fn").font(.system(size: option ? 13 : 19, weight: .medium)).offset(x: option ? 5 : 14, y: -13)
                Image(systemName: option ? "option" : "globe").font(.system(size: 21)).offset(x: -13, y: 13)
            }
            .offset(y: down && !reduced ? 5 : 0)
            .animation(reduced ? nil : .easeOut(duration: 0.10), value: down)
        }.frame(width: 68, height: 64)
        .shadow(color: .black.opacity(0.55), radius: 11, y: 9)
        .accessibilityHidden(true)
    }
}

struct DictationBanner: View {
    let phase: Session.Phase
    let setup: Bool
    let option: Bool
    private var title: String {
        if setup { return "Welcome to Mellow" }
        switch phase {
        case .idle: return option ? "Double-tap Option" : "Hold fn to speak"
        case .processing: return "Transcribing…"
        case .holding: return "Listening"
        case .locked: return "Hands-free"
        }
    }
    private var detail: String {
        if setup { return "Set up private dictation on this Mac." }
        switch phase {
        case .idle: return option ? "Speak, then double-tap again to insert." : "Release to type at your cursor."
        case .processing: return "Processing audio on this Mac."
        case .holding: return "Release fn to finish."
        case .locked: return option ? "Double-tap Option to finish." : "Press fn again to finish."
        }
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                LinearGradient(colors: [Color(red: 0.095, green: 0.099, blue: 0.118),
                                        Color(red: 0.125, green: 0.135, blue: 0.168)],
                               startPoint: .leading, endPoint: .trailing)
                RadialGradient(colors: [Palette.signal.opacity(0.32), .clear],
                               center: UnitPoint(x: 0.774, y: 0.8), startRadius: 4, endRadius: 150)
                SignalArt().equatable().frame(width: geo.size.width * 0.53)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                VStack(alignment: .leading, spacing: 9) {
                    Text(title).font(.system(size: 22, weight: .semibold)).tracking(-0.45)
                    Text(detail).font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.74))
                }.padding(.leading, 28)
                ShortcutKey(option: option, down: phase == .holding || phase == .locked).position(x: geo.size.width * 0.816, y: geo.size.height / 2 - 3)
            }
        }
        .foregroundStyle(.white)
        .frame(height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.11)))
    }
}
