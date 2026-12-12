import AppKit
import SwiftUI
import AVFoundation
import DictationCore

extension Controller {
    /// Render the same SwiftUI content used by the app. No accessibility or microphone access required.
    func runCheck(output: String) async {
        let root = URL(fileURLWithPath: output, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            print(ProcessInfo.processInfo.operatingSystemVersionString)
            func snapshot<V: View>(_ view: V, _ name: String, _ size: NSSize, dark: Bool = false) throws {
                let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
                host.frame = NSRect(origin: .zero, size: size)
                host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                try capture(host, name)
            }
            func capture(_ host: NSView, _ name: String) throws {
                host.layoutSubtreeIfNeeded()
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                    throw Failure.message("無法擷取畫面")
                }
                host.cacheDisplay(in: host.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]) else {
                    throw Failure.message("PNG 輸出失敗")
                }
                try png.write(to: root.appending(path: name + ".png"))
            }
            let dashboardSize = NSSize(width: 872, height: 610)
            mic = false
            trusted = false
            installed = false
            try snapshot(Dashboard(app: self), "setup", dashboardSize)
            let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet,
                                  userInfo: [NSLocalizedDescriptionKey: "無法連接到網際網路"])
            errorMessage = AppMessage.installFailure(offline)
            guard errorMessage?.contains("offline") == true else {
                throw Failure.message("The system error was not translated to the English app message.")
            }
            try snapshot(Dashboard(app: self), "setup-offline", dashboardSize)
            errorMessage = nil
            mic = true
            trusted = true
            installed = true
            try snapshot(Dashboard(app: self), "home", dashboardSize)
            try snapshot(Dashboard(app: self), "home-dark", dashboardSize, dark: true)
            phase = .locked
            try snapshot(Dashboard(app: self), "hands-free", dashboardSize, dark: true)
            phase = .processing
            try snapshot(Dashboard(app: self), "transcribing", dashboardSize, dark: true)
            phase = .idle
            page = .words
            try snapshot(Dashboard(app: self), "words", dashboardSize)
            page = .preferences
            try snapshot(Dashboard(app: self), "settings", dashboardSize)
            for (i, mode) in [Presentation.listening, .locked, .processing, .recover].enumerated() {
                let state = BarState()
                state.motionOverride = false
                state.visible = true
                state.mode = mode
                for _ in 0..<8 { state.meter.wave.tick(rms: 0.09) }
                try snapshot(VoiceBar(state: state), "bar-\(i)", NSSize(width: 402, height: 84))
            }
            let starting = BarState()
            starting.visible = true
            try snapshot(VoiceBar(state: starting), "starting", NSSize(width: 402, height: 84))
            let moving = BarState()
            moving.motionOverride = true
            moving.mode = .processing
            moving.visible = true
            try snapshot(VoiceBar(state: moving), "motion-processing", NSSize(width: 402, height: 84))
            print("已輸出 SwiftUI 畫面。正在驗證模型檔案…")
            reportMemory("before_download")
            try await ModelStore.install { _ in }
            reportMemory("after_verification")
            func readAudio(_ name: String) throws -> [Float] {
                let audio = try AVAudioFile(forReading: root.appending(path: name))
                let input = try Sampler(format: audio.processingFormat)
                let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4096)!
                while audio.framePosition < audio.length {
                    try audio.read(into: buffer)
                    if buffer.frameLength == 0 { break }
                    input.append(buffer)
                }
                let samples = try input.take()
                let peak = samples.reduce(Float.zero) { max($0, abs($1)) }
                print(name, samples.count, "samples, peak", peak)
                guard peak > 0.001 else { throw Failure.message("測試音檔沒有聲音") }
                return samples
            }
            let data = try readAudio("sample.aiff")
            let recognizer = Recognizer()
            reportMemory("before_model")
            for pass in ["cold","warm"] {
                let start = ProcessInfo.processInfo.systemUptime
                let result = try await recognizer.recognize(data, language: .mixed, clean: true)
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                print(pass, String(format: "%.3f s", elapsed), result)
                guard result.lowercased().contains("meeting") else {
                    throw Failure.message("預期辨識出 meeting，請檢查測試音訊與輸出。")
                }
            }
            reportMemory("after_warm")
            // Feed the shipping event decoder in memory. Nothing is posted to the system.
            // The generated English sample stands in for microphone input on a hosted Mac.
            let hotkey = HotKey()
            var session = Session()
            func doubleOption(_ key: Int64, at time: UInt64) throws -> Session.Action {
                var actions = [Session.Action]()
                for (index, offset) in [0, 70, 165, 235].enumerated() {
                    guard let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key),
                                          keyDown: index.isMultiple(of: 2)) else {
                        throw Failure.message("Could not create key event.")
                    }
                    e.type = .flagsChanged
                    e.setIntegerValueField(.keyboardEventKeycode, value: key)
                    e.flags = index.isMultiple(of: 2) ? .maskAlternate : []
                    e.timestamp = (time + UInt64(offset)) * 1_000_000
                    let response = hotkey.route(e.type, e)
                    guard !response.consume else { throw Failure.message("Option key was swallowed.") }
                    if let event = response.event { actions.append(session.send(event)) }
                }
                guard actions.count == 1 else { throw Failure.message("Expected one action per double-tap.") }
                return actions[0]
            }
            guard try doubleOption(58, at: 1000) == .start, session.phase == .locked else {
                throw Failure.message("Double-tapping left Option did not start hands-free dictation.")
            }
            let captureMotion = ProcessInfo.processInfo.environment["MELLOW_CAPTURE"] == "1"
            let stream = captureMotion ? DictationStream(recognizer: recognizer, language: .mixed,
                clean: true, traditional: true, dictionary: "") : nil
            let bar = BarController(motionOverride: true)
            var frame = 0
            func nextFrame() async throws {
                try await Task.sleep(for: .milliseconds(30))
                guard let view = bar.content else { throw Failure.message("Could not find dictation panel.") }
                try capture(view, String(format: "animation/frame-%03d", frame))
                frame += 1
            }
            if captureMotion {
                try FileManager.default.createDirectory(at: root.appending(path: "animation"), withIntermediateDirectories: true)
                print("System Reduce Motion:", NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
                bar.show(.starting)
                for _ in 0..<9 { try await nextFrame() }
                bar.show(.locked)
                for index in 0..<(data.count * 30 / 16000) {
                    let start = index * 16000 / 30
                    let end = (index + 1) * 16000 / 30
                    if (index + 1).isMultiple(of: 30) {
                        stream?.offer(Array(data[(end - 16_000)..<end]))
                    }
                    let energy = data[start..<end].reduce(Float.zero) { $0 + $1 * $1 }
                    bar.state.meter.wave.tick(rms: sqrt(energy / Float(end - start)))
                    try await nextFrame()
                }
            }
            guard try doubleOption(61, at: 5000) == .transcribe(1), session.phase == .processing else {
                throw Failure.message("Double-tapping right Option did not finish dictation.")
            }
            if let stream {
                print("First processing frame:", frame)
                bar.show(.processing)
                let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 580, height: 120))
                guard let target = LocalSelection(field) else { throw Failure.message("Missing insertion target.") }
                let job = Task { @MainActor in
                    let text = try await stream.finish(Array(data.suffix(data.count % 16_000)))
                    guard session.send(.resolved(1)) == .deliver, target.insert(text, focused: field),
                          field.string.lowercased().contains("meeting") else {
                        throw Failure.message("The Option flow could not insert the transcript.")
                    }
                    self.latest = text
                    bar.hide()
                }
                for _ in 0..<240 {
                    try await nextFrame()
                    if !bar.state.visible { break }
                }
                try await job.value
                print("End of transcription:", frame)
                for _ in 0..<8 { try await nextFrame() }
                page = .home
                try snapshot(Dashboard(app: self), "result", dashboardSize, dark: true)
                latest = ""
            }
            print("In-memory Option events passed.")
            // Exercise the same audio path with Chinese and a bilingual sequence.
            let recording = try readAudio("mandarin.wav")
            guard recording.count >= 211200 else { throw Failure.message("測試錄音不完整") }
            // 7.4–13.2 seconds, bounded by pauses in the Mandarin recording.
            let zh = Array(recording[118400..<211200])
            let chinese = try await recognizer.recognize(zh, language: .mixed, clean: true)
            let traditional = Transcript.render(chinese, traditional: true)
            print("中文", traditional)
            guard traditional.contains("俄亥俄"), traditional.contains("以北") else {
                throw Failure.message("中文辨識未包含預期地名，請檢查測試音檔與輸出")
            }
            let mixed = zh + Array(repeating: Float.zero, count: 4000) + data
            let raw = try await recognizer.recognize(mixed, language: .mixed, clean: true)
            let converted = Transcript.render(raw, traditional: true)
            print("雙語", converted)
            guard converted.contains("俄亥俄"), converted.lowercased().contains("meeting") else {
                throw Failure.message("雙語測試漏詞")
            }
            let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 580, height: 120))
            editor.string = "A[slot]B"
            editor.setSelectedRange(NSRange(location: 1, length: 6))
            guard let initial = LocalSelection(editor) else { throw Failure.message("無法取得選取範圍") }
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            guard !initial.insert(converted, focused: editor), editor.string == "A[slot]B" else {
                throw Failure.message("游標移動後不應輸入文字")
            }
            editor.setSelectedRange(NSRange(location: 1, length: 6))
            guard !initial.insert(converted, focused: nil),
                  initial.insert(converted, focused: editor), editor.string == "A" + converted + "B" else {
                throw Failure.message("原生文字編輯器插入位置不符")
            }
            print("原生文字欄位替換通過")
            try checkClipboard()
            if captureMotion {
                try await checkPerformance(recognizer: recognizer, english: data, mandarin: recording)
            }
            print("Core ML 轉錄檢查通過。快捷鍵與跨 App 輸入請另行驗收。")
            exit(0)
        } catch { print("檢查未完成", error.localizedDescription); exit(1) }
    }
}
