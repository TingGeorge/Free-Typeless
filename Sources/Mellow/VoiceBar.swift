import SwiftUI
import AppKit
import DictationCore

enum Presentation: Equatable {
    case starting, listening, locked, processing, notice(String), recover
    var recording: Bool { self == .listening || self == .locked || self == .starting }
    var width: CGFloat {
        switch self {
        case .processing: return Waveform.compactWidth
        case .notice(let text): return min(360, max(134, CGFloat(text.count * 8 + 36)))
        case .recover: return 246
        default: return Waveform.width
        }
    }
}

final class Meter: ObservableObject {
    @Published var wave = Waveform()
    var sampler: Sampler?
    private var timer: Timer?

    func start(_ sampler: Sampler) {
        timer?.invalidate()
        self.sampler = sampler
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let slow = ProcessInfo.processInfo.isLowPowerModeEnabled ||
            ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        let timer = Timer(timeInterval: reduced ? 0.16 : 1.0 / (slow ? 15 : 30), repeats: true) { [weak self] _ in
            guard let self, let input = self.sampler else { return }
            let rms = input.meter()
            guard !self.wave.resting || rms > 0.00177 else { return }
            self.wave.tick(rms: rms, reduced: reduced)
        }
        timer.tolerance = 0.004
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        guard timer != nil || sampler != nil else { return }
        timer?.invalidate()
        timer = nil
        sampler = nil
        wave = Waveform()
    }
}

final class BarState: ObservableObject {
    @Published var mode: Presentation = .starting
    @Published var visible = false
    let meter = Meter()
    var finish: () -> Void = {}
    var cancel: () -> Void = {}
    var copy: () -> Void = {}
    // Only the check harness opts out of the hosted Mac's motion preference.
    var motionOverride: Bool?
}

struct Wave: View {
    @ObservedObject var meter: Meter
    let locked: Bool
    var body: some View {
        let heights = meter.wave.bars
        Canvas { context, size in
            for (i, h) in heights.enumerated() {
                let rect = CGRect(x: size.width / 2 + Double(i - heights.count / 2) * (locked ? 3.5 : 4.5) - 1.25,
                                  y: (size.height - h) / 2, width: 2.5, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.25), with: .color(.white))
            }
        }
        .frame(width: locked ? 61 : 79, height: 28)
        .accessibilityLabel("Listening")
    }
}

struct BarButtonStyle: ButtonStyle {
    let primary: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .frame(width: 32, height: 32)
            .foregroundStyle(primary ? .black : .white)
            .background(primary ? Color.white : Color.white.opacity(0.16), in: Circle())
            .opacity(configuration.isPressed ? 0.68 : 1)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .contentShape(Circle())
    }
}

private struct BusyRing: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 10)) { tick in
            let step = Int(tick.date.timeIntervalSinceReferenceDate * 10) % 10
            Canvas { context, _ in
                context.translateBy(x: 6, y: 6)
                for i in 0..<10 {
                    let shade = 0.2 + Double((i + 10 - step) % 10) * 0.086
                    context.fill(Path(roundedRect: CGRect(x: -0.7, y: -6, width: 1.4, height: 3), cornerRadius: 0.7),
                                 with: .color(.white.opacity(shade)))
                    context.rotate(by: .degrees(36))
                }
            }
        }.frame(width: 12, height: 12).accessibilityHidden(true)
    }
}

struct VoiceBar: View {
    @ObservedObject var state: BarState
    @Environment(\.accessibilityReduceMotion) private var reducedBySystem
    private var reduced: Bool {
        if let motion = state.motionOverride { return !motion }
        return reducedBySystem || ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    var body: some View {
        ZStack {
            if state.mode.recording {
                HStack(spacing: 3) {
                    Button(action: state.cancel) { Image(systemName: "xmark") }
                        .buttonStyle(BarButtonStyle(primary: false)).accessibilityLabel("Cancel dictation").help("Cancel (Esc)")
                    if state.mode == .starting {
                        Text("Starting…").frame(width: 79)
                    } else {
                        HStack(spacing: 4) {
                            if state.mode == .locked {
                                Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.76))
                            }
                            Wave(meter: state.meter, locked: state.mode == .locked)
                        }.frame(width: 79)
                    }
                    Button(action: state.finish) { Image(systemName: "checkmark") }
                        .buttonStyle(BarButtonStyle(primary: true)).accessibilityLabel("Finish dictation").help("Finish dictation")
                }
                // Never crossfade the controls over the text as the capsule contracts.
                .transition(.identity)
            } else {
                switch state.mode {
                case .processing:
                    HStack(spacing: 8) {
                        if !reduced {
                            if state.visible { BusyRing() }
                            else { Color.clear.frame(width: 12, height: 12) }
                        }
                        Text("Transcribing")
                    }.fixedSize().transition(.opacity)
                case .notice(let message): Text(message).lineLimit(1).minimumScaleFactor(0.85)
                case .recover:
                    HStack(spacing: 12) {
                        Text("Couldn’t insert text")
                        Button("Copy", action: state.copy).buttonStyle(.plain)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(.white.opacity(0.18), in: Capsule())
                    }.fixedSize()
                default: EmptyView()
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .frame(width: state.mode.width, height: Waveform.height)
        .clipShape(Capsule())
        .background(Color(white: 0.055).opacity(0.97), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.19), radius: 9, y: 4)
        .scaleEffect(state.visible || reduced ? 1 : 0.94)
        .offset(y: state.visible || reduced ? 0 : 6)
        .opacity(state.visible ? 1 : 0)
        .animation(reduced ? nil : .smooth(duration: 0.18), value: state.mode.width)
        .animation(reduced ? nil : .easeOut(duration: state.visible ? 0.16 : 0.14), value: state.visible)
        .frame(width: 402, height: 84)
        .accessibilityLabel(state.mode == .locked ? "Hands-free dictation" : "Mellow")
    }
}

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class BarController {
    let state = BarState()
    private let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 402, height: 84),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    var content: NSView? { panel.contentView }
    private var pending: Task<Void, Never>?

    init(motionOverride: Bool? = nil) {
        state.motionOverride = motionOverride
        panel.contentView = NSHostingView(rootView: VoiceBar(state: state))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.level = .statusBar
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
    }

    func show(_ mode: Presentation, duration: Double? = nil) {
        pending?.cancel()
        state.mode = mode
        if !mode.recording { state.meter.stop() }
        panel.ignoresMouseEvents = !mode.recording && mode != .recover
        if !state.visible {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let frame = screen?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: round(frame.midX - 201), y: frame.minY + 5))
            }
            panel.orderFrontRegardless()
            panel.contentView?.layoutSubtreeIfNeeded()
            state.visible = true
        }
        if let duration {
            pending = Task {
                do { try await Task.sleep(for: .seconds(duration)) } catch { return }
                hide()
            }
        }
    }

    func hide() {
        pending?.cancel()
        state.meter.stop()
        state.visible = false
        panel.ignoresMouseEvents = true
        pending = Task {
            do { try await Task.sleep(for: .milliseconds(170)) } catch { return }
            panel.orderOut(nil)
        }
    }
}
