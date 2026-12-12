import AppKit
import SwiftUI
import AVFoundation
import DictationCore

@main
struct Mellow {
    @MainActor static func main() {
        let app = NSApplication.shared
        let controller = Controller()
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(controller) { app.run() }
    }
}

@MainActor
final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    @Published var trigger = Shortcut.Trigger(rawValue: UserDefaults.standard.string(forKey: "trigger") ?? "") ?? .option {
        didSet {
            settings.set(trigger.rawValue, forKey: "trigger")
            keys.select(trigger)
            if status != nil { updateIcon() }
        }
    }
    @Published var policy = ModelPolicy(rawValue: UserDefaults.standard.string(forKey: "policy") ?? "") ?? .adaptive {
        didSet {
            settings.set(policy.rawValue, forKey: "policy")
            Task { await recognizer.configure(policy) }
        }
    }
    let draft = PracticeDraft()
    @Published var mic = false
    @Published var trusted = false
    @Published var installed = ModelStore.installed
    @Published var progress: Double?
    @Published var errorMessage: String?
    @Published var latest = ""
    @Published var page = Page.home
    @Published var phase = Session.Phase.idle
    var ready: Bool { mic && trusted && installed && progress == nil }
    private var status: NSStatusItem!
    private var window: NSWindow?
    private lazy var bar = BarController()
    private var session = Session()
    private let keys = HotKey()
    private let recorder = Microphone()
    private let recognizer = Recognizer()
    private var stream: DictationStream?
    private var pressure: DispatchSourceMemoryPressure?
    private var target: Destination?
    private var timeout: Task<Void, Never>?
    private var inference: Task<Void, Never>?
    private var download: Task<Void, Never>?
    private let settings = UserDefaults.standard
    private var diagnostics = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.register(defaults: ["traditional": true, "clean": true, "language": Language.mixed.rawValue])
        if let index = CommandLine.arguments.firstIndex(of: "--check"),
           CommandLine.arguments.indices.contains(index + 1) {
            diagnostics = true
            Task { await runCheck(output: CommandLine.arguments[index + 1]) }
            return
        }
        configureMenu()
        keys.select(trigger)
        keys.active = { [weak self] in self?.session.phase != .idle }
        keys.send = { [weak self] in self?.handle($0) }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in self?.shedMemory() }
        source.resume()
        pressure = source
        Task { await recognizer.configure(policy) }
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(powerChanged(_:)), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleeping(_:)),
            name: NSWorkspace.willSleepNotification, object: nil)
        if CommandLine.arguments.contains("--check-idle") {
            diagnostics = true
            Task { await checkIdle() }
            return
        }
        refresh()
        if !ready || !settings.bool(forKey: "shown") { openSettings() }
    }

    private func configureMenu() {
        let main = NSMenu()
        let item = main.addItem(withTitle: "Mellow", action: nil, keyEquivalent: "")
        let app = NSMenu()
        app.addItem(withTitle: "Quit Mellow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let preferences = NSMenuItem(title: "Settings…", action: #selector(openPreferences), keyEquivalent: ",")
        preferences.target = self
        app.insertItem(preferences, at: 0)
        main.setSubmenu(app, for: item)
        let edit = NSMenu(title: "Edit")
        for (name, action, shortcut) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),
                                          ("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: name, action: Selector(action), keyEquivalent: shortcut)
        }
        main.setSubmenu(edit, for: main.addItem(withTitle: "Edit", action: nil, keyEquivalent: ""))
        NSApp.mainMenu = main
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        for (name, action) in [("Open Mellow", #selector(openSettings)),
                                ("Copy Last Dictation", #selector(copyLatest)),
                                ("Clear Last Dictation", #selector(clearLatest))] {
            menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
        }
        let shortcut = menu.addItem(withTitle: "Double-tap Option", action: nil, keyEquivalent: "")
        shortcut.isEnabled = false
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openPreferences), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Mellow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.autoenablesItems = false
        status.menu = menu
        updateIcon()
    }

    private func updateIcon() {
        let name = phase == .idle ? "waveform" : (phase == .processing ? "ellipsis.circle" : "mic.fill")
        status.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Mellow")
        status.button?.toolTip = phase == .idle ? "Mellow" : (phase == .processing ? "Transcribing" : "Listening")
        status.menu?.item(at: 3)?.title = trigger.title
        for i in 1...2 { status.menu?.item(at: i)?.isEnabled = phase == .idle && !latest.isEmpty }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if !diagnostics && status != nil { refresh() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !diagnostics { openSettings() }
        return true
    }

    @objc func openPreferences() { page = .preferences; openSettings() }

    func windowWillClose(_ notification: Notification) {
        if let closed = notification.object as? NSWindow, closed === window {
            closed.contentView = nil
            window = nil
            page = .home
        }
    }

    @objc func openSettings() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 872, height: 610),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            w.delegate = self
            w.title = "Mellow"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: Dashboard(app: self))
            w.center()
            window = w
        }
        settings.set(true, forKey: "shown")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        refresh()
    }

    private func shedMemory() {
        Task { await recognizer.releaseMemory() }
    }

    @objc private func powerChanged(_ notification: Notification) {
        let process = ProcessInfo.processInfo
        if phase == .holding || phase == .locked, let active = bar.state.meter.sampler {
            bar.state.meter.start(active)
        }
        if process.isLowPowerModeEnabled || process.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
            shedMemory()
        }
    }

    @objc private func sleeping(_ notification: Notification) {
        handle(.cancel)
        shedMemory()
        keys.reset()
    }

    func refresh() {
        mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        if mic && installed && AXIsProcessTrusted() { keys.install() }
        else { keys.uninstall() }
        trusted = AXIsProcessTrusted() && (!(mic && installed) || keys.listening)
    }

    func permission(audio: Bool) {
        if audio && AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                refresh()
            }
            return
        }
        if !audio {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            if AXIsProcessTrustedWithOptions(options) { refresh(); if trusted { return } }
        }
        let anchor = audio ? "Microphone" : (AXIsProcessTrusted() ? "ListenEvent" : "Accessibility")
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + anchor)!)
    }

    func fetch() {
        if let download { download.cancel(); return }
        guard session.phase == .idle else { return }
        let firstInstall = !installed
        progress = 0
        errorMessage = nil
        download = Task {
            await recognizer.releaseMemory()
            defer { download = nil; progress = nil; refresh() }
            do {
                try await ModelStore.install { value in
                    Task { @MainActor in
                        guard let old = self.progress, value >= old + 0.002 else { return }
                        self.progress = value
                    }
                }
                installed = ModelStore.installed
                let system = ProcessInfo.processInfo
                if firstInstall && installed && mic && trusted && policy != .compact &&
                    !system.isLowPowerModeEnabled && system.thermalState == .nominal {
                    Task { await recognizer.prepare() }
                }
            } catch {
                if !Task.isCancelled {
                    installed = ModelStore.installed
                    errorMessage = AppMessage.installFailure(error)
                }
            }
        }
    }

    @objc func copyLatest() {
        guard phase == .idle, !latest.isEmpty else { return }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(latest, forType: .string) {
            bar.show(.notice("Copied"), duration: 0.85)
        }
    }

    @objc func clearLatest() { latest = ""; updateIcon(); if phase == .idle { bar.hide() } }

    private func handle(_ event: Session.Event) {
        let action = session.send(event)
        guard action != .none else { return }
        phase = session.phase
        updateIcon()
        let id = session.id
        switch action {
        case .start:
            guard ready else {
                handle(.cancel)
                openSettings()
                return
            }
            errorMessage = nil
            let language = Language(rawValue: settings.string(forKey: "language") ?? "") ?? .mixed
            let stream = DictationStream(recognizer: recognizer, language: language,
                                         clean: settings.bool(forKey: "clean"),
                                         traditional: settings.bool(forKey: "traditional"),
                                         dictionary: settings.string(forKey: "dictionary") ?? "")
            self.stream = stream
            recorder.start(stream: stream) { [weak self] input in
                guard let self, self.session.id == id, self.phase == .holding || self.phase == .locked else { return }
                self.bar.show(self.phase == .locked ? .locked : .listening)
                self.bar.state.meter.start(input)
            } failure: { [weak self] error in self?.fail(id, error) }
            bar.state.finish = { [weak self] in self?.handle(.finish) }
            bar.state.cancel = { [weak self] in self?.handle(.cancel) }
            bar.state.copy = { [weak self] in self?.copyLatest() }
            bar.show(.starting)
            target = Destination.current()
            timeout = Task {
                do { try await Task.sleep(for: .seconds(599)) } catch { return }
                if session.id == id { handle(.finish) }
            }
        case .lock:
            if bar.state.meter.sampler != nil { bar.show(.locked) }
        case .abort:
            timeout?.cancel()
            inference?.cancel()
            inference = nil
            stream?.cancel()
            stream = nil
            recorder.cancel()
            target = nil
            bar.hide()
        case .transcribe:
            timeout?.cancel()
            bar.show(.processing)
            guard let stream else { handle(.cancel); return }
            inference = Task {
                do {
                    try Task.checkCancellation()
                    let samples = try await recorder.finish()
                    try Task.checkCancellation()
                    let text = try await stream.finish(samples)
                    try Task.checkCancellation()
                    guard session.send(.resolved(id)) == .deliver else { return }
                    self.stream = nil
                    inference = nil
                    phase = .idle
                    latest = text
                    updateIcon()
                    if target?.insert(text) == true { bar.hide() }
                    else { bar.show(.recover, duration: 5) }
                    target = nil
                } catch { if !Task.isCancelled { fail(id, error) } }
            }
        case .none, .deliver: break
        }
    }

    private func fail(_ id: Int, _ error: Error) {
        guard session.id == id, session.phase != .idle else { return }
        handle(.cancel)
        if let failure = error as? Failure { bar.show(.notice(failure.messageText), duration: 2.5) }
        else {
            errorMessage = "Check microphone access and verify the speech model in Settings."
            bar.show(.notice("Dictation failed. Check Mellow settings."), duration: 3)
        }
        refresh()
    }
}
