import SwiftUI
import DictationCore

enum Page: String, CaseIterable {
    case home = "Dictation", words = "Dictionary", preferences = "Settings"
    var icon: String {
        switch self {
        case .home: return "waveform"
        case .words: return "book.closed"
        case .preferences: return "gearshape"
        }
    }
}

final class PracticeDraft: ObservableObject {
    @Published var value = ""
}

struct Dashboard: View {
    @ObservedObject var app: Controller
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @AppStorage("clean") private var clean = true
    @AppStorage("traditional") private var traditional = true
    @AppStorage("language") private var language = Language.mixed.rawValue
    private var dark: Bool { scheme == .dark }
    private var option: Bool { app.trigger == .option }
    private var status: String {
        if app.progress != nil { return app.installed ? "Verifying" : "Installing" }
        if !app.ready { return "Setup required" }
        if app.phase == .processing { return "Transcribing" }
        return app.phase == .idle ? "Ready" : "Listening"
    }

    private var tint: Color {
        if !app.ready { return app.progress == nil ? .orange : Palette.signal }
        return app.phase == .idle ? Color(red: 0.12, green: 0.72, blue: 0.5) : Palette.signal
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(.primary.opacity(0.07)).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(app.page.rawValue).font(.system(size: 26, weight: .semibold)).tracking(-0.65)
                    Spacer()
                    HStack(spacing: 8) {
                        Circle().fill(tint)
                            .frame(width: 7, height: 7)
                        Text(status).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary.opacity(0.78))
                    }
                    .padding(.horizontal, 11).frame(height: 26)
                    .background(tint.opacity(0.075), in: Capsule())
                    .overlay(Capsule().strokeBorder(tint.opacity(0.14)))
                }
                .frame(height: 36).padding(.bottom, 22)
                switch app.page {
                case .home:
                    DictationBanner(phase: app.phase, setup: !app.ready, option: option)
                    if app.mic && app.trusted && app.installed { home } else { setup }
                case .words: DictionaryPane()
                case .preferences: preferences
                }
                Spacer(minLength: 0)
                if let message = app.errorMessage {
                    Label(message, systemImage: "exclamationmark.circle").font(.callout)
                        .foregroundStyle(dark ? Color.orange : Color(red: 0.62, green: 0.27, blue: 0.02)).lineLimit(2)
                }
            }
            .padding(.horizontal, 38).padding(.top, 39).padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.paper(dark))
        }
        .frame(width: 872, height: 610).background(Palette.paper(dark)).ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Mark()
                Text("Mellow").font(.system(size: 19, weight: .semibold)).tracking(-0.55)
            }.padding(.leading, 9).padding(.bottom, 26)
            ForEach(Page.allCases, id: \.self) { page in
                PageButton(page: page, selected: app.page == page) {
                    guard app.page != page else { return }
                    withAnimation(reduced ? nil : .easeOut(duration: 0.14)) { app.page = page }
                }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 7) {
                Label("On this Mac", systemImage: "lock.shield")
                    .font(.system(size: 12.5, weight: .medium))
                Text("Audio stays on device.")
                    .foregroundStyle(.secondary).font(.system(size: 12))
            }.padding(.horizontal, 10).padding(.bottom, 2)
        }
        .padding(.horizontal, 14).padding(.top, 56).padding(.bottom, 24)
        .frame(width: 193).background(Palette.rail(dark))
    }

    @ViewBuilder private var home: some View {
        PracticeField(draft: app.draft, option: option)
        HStack(spacing: 7) {
            if option { Key("⌥"); Key("⌥"); Text("Start or finish") }
            else { Key("fn"); Text("Tap for hands-free") }
            Spacer()
            Key("esc")
            Text("Cancel")
        }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 14)
        Divider().opacity(0.7)
        HStack {
            SectionTitle("Last dictation")
            Spacer()
            if !app.latest.isEmpty {
                Button { app.copyLatest() } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(MinorAction()).disabled(app.phase != .idle)
                Button { app.clearLatest() } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(.leading, 7)
                    .accessibilityLabel("Clear last dictation").disabled(app.phase != .idle)
            }
        }.frame(height: 30).padding(.top, 14)
        if app.latest.isEmpty {
            Text("Your last transcript will appear here. It clears when you quit.")
                .font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 3)
        } else {
            ScrollView {
                Text(app.latest).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    .lineSpacing(3)
            }.frame(height: 46).padding(.top, 4)
        }
    }

    @ViewBuilder private var setup: some View {
        HStack {
            SectionTitle("Get started")
            Spacer()
            Text("\([app.mic, app.trusted, app.installed].filter { $0 }.count) of 3")
                .foregroundStyle(.secondary).font(.callout.monospacedDigit())
        }.padding(.top, 24).padding(.bottom, 5)
        permission("mic", "Microphone", "Capture audio only while you dictate.", app.mic, audio: true)
        Divider()
        permission("keyboard", "Accessibility", "Use your shortcut and type into other apps.", app.trusted, audio: false)
        Divider()
        model
        HStack {
            Button("Refresh access") { app.refresh() }.buttonStyle(MinorAction())
            Spacer()
            if app.trusted && app.mic && !app.installed {
                Text("Download once to work offline.").foregroundStyle(.secondary)
            }
        }.padding(.top, 15)
    }

    private func permission(_ icon: String, _ title: String, _ detail: String, _ done: Bool, audio: Bool) -> some View {
        HStack(spacing: 13) {
            tile(icon)
            caption(title, detail)
            Spacer()
            if done { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green) }
            else { Button("Allow") { app.permission(audio: audio) }.buttonStyle(MinorAction()) }
        }.frame(height: 69)
    }

    private func tile(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 16, weight: .medium))
            .frame(width: 36, height: 36)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }

    private func caption(_ title: String, _ description: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13.5, weight: .medium))
            Text(description).font(.system(size: 12.5)).foregroundStyle(.secondary)
        }
    }

    private var model: some View {
        HStack(spacing: 13) {
            tile("cpu")
            VStack(alignment: .leading, spacing: 4) {
                Text("Cohere Transcribe 2 Nano").font(.system(size: 13.5, weight: .medium))
                if let progress = app.progress {
                    HStack(spacing: 10) {
                        ProgressView(value: progress).frame(width: 170)
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                } else {
                    Text("0.45B  ·  Core ML  ·  530 MB").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(app.progress != nil ? "Cancel" : (app.installed ? "Verify files" : "Download")) { app.fetch() }
                .buttonStyle(MinorAction(prominent: !app.installed && app.progress == nil))
                .disabled(app.phase != .idle)
        }.frame(height: 69)
    }

    @ViewBuilder private var preferences: some View {
        SectionTitle("Input").padding(.bottom, 9)
        VStack(spacing: 0) {
            HStack {
                Text("Keyboard shortcut")
                Spacer()
                Picker("Keyboard shortcut", selection: $app.trigger) {
                    ForEach(Shortcut.Trigger.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().fixedSize().disabled(app.phase != .idle)
            }.frame(height: 48)
            Divider()
            HStack {
                caption("Spoken language", "Auto-detect supports mixed Mandarin and English.")
                Spacer()
                Picker("Spoken language", selection: $language) {
                    ForEach(Language.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }.labelsHidden().fixedSize()
            }.frame(height: 61)
            Divider()
            HStack {
                Text("Traditional Chinese output")
                Spacer()
                Toggle("Convert Chinese to Traditional", isOn: $traditional).labelsHidden()
            }.frame(height: 48)
            Divider()
            HStack {
                caption("Clean up speech", "Reduce fillers and space Mandarin and English text.")
                Spacer()
                Toggle("Clean up speech", isOn: $clean).labelsHidden()
            }.frame(height: 61)
        }.toggleStyle(.switch).padding(.horizontal, 18).modifier(Surface())
        SectionTitle("Speech model").padding(.top, 25).padding(.bottom, 9)
        VStack(spacing: 0) {
            model
            Divider()
            HStack {
                caption("Model memory", app.policy.detail)
                Spacer()
                Picker("Model memory", selection: $app.policy) {
                    ForEach(ModelPolicy.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().fixedSize()
            }.frame(height: 62)
        }.padding(.horizontal, 18).modifier(Surface())
        if !option {
            Button("Keyboard settings  ↗") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
            }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.top, 12)
        }
    }
}


private struct PracticeField: View {
    @ObservedObject var draft: PracticeDraft
    let option: Bool
    @FocusState private var editing: Bool
    var body: some View {
        HStack {
            SectionTitle("Try it here")
            Spacer()
            if !draft.value.isEmpty {
                Button("Clear") { draft.value = "" }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }.frame(height: 22).padding(.top, 26).padding(.bottom, 11)
        TextEditor(text: $draft.value)
            .font(.system(size: 15))
            .scrollContentBackground(.hidden).focused($editing)
            .overlay(alignment: .topLeading) {
                if draft.value.isEmpty {
                    Text(editing ? (option ? "Double-tap Option and start speaking…" : "Hold fn and start speaking…") :
                            "Click here, then use your shortcut…")
                        .font(.system(size: 15)).foregroundStyle(.secondary).padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 91).padding(14).modifier(Surface(focused: editing))
            .accessibilityLabel("Dictation practice area")
    }
}
