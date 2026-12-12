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
            let dashboardSize = NSSize(width: 780, height: 544)
            mic = false
            trusted = false
            installed = false
            try snapshot(Dashboard(app: self), "setup", dashboardSize)
            mic = true
            trusted = true
            installed = true
            try snapshot(Dashboard(app: self), "home", dashboardSize)
            try snapshot(Dashboard(app: self), "home-dark", dashboardSize, dark: true)
            page = .words
            try snapshot(Dashboard(app: self), "words", dashboardSize)
            page = .preferences
            try snapshot(Dashboard(app: self), "settings", dashboardSize)
            for (i, mode) in [Presentation.listening, .locked, .processing, .recover].enumerated() {
                let state = BarState()
                state.visible = true
                state.mode = mode
                for _ in 0..<8 { state.meter.wave.tick(rms: 0.09) }
                try snapshot(VoiceBar(state: state), "bar-\(i)", NSSize(width: 402, height: 84))
            }
            print("已輸出 SwiftUI 畫面。正在驗證模型檔案…")
            try await ModelStore.install { _ in }
            func readAudio(_ name: String) throws -> [Float] {
                let audio = try AVAudioFile(forReading: root.appending(path: name))
                let input = try Sampler(format: audio.processingFormat)
                let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4096)!
                while audio.framePosition < audio.length {
                    try audio.read(into: buffer)
                    if buffer.frameLength == 0 { break }
                    input.append(buffer)
                }
                return try input.take()
            }
            let data = try readAudio("sample.aiff")
            let recognizer = Recognizer()
            for pass in ["cold","warm"] {
                let start = ProcessInfo.processInfo.systemUptime
                let result = try await recognizer.recognize(data, language: .mixed, clean: true)
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                print(pass, String(format: "%.3f s", elapsed), result)
                guard result.lowercased().contains("meeting") else {
                    throw Failure.message("預期辨識出 meeting，請檢查測試音訊與輸出。")
                }
            }
            // Exercise the same audio path with Chinese and a bilingual sequence.
            let zh = try readAudio("mandarin.aiff")
            let chinese = try await recognizer.recognize(zh, language: .mixed, clean: true)
            let traditional = Transcript.render(chinese, traditional: true)
            print("中文", traditional)
            guard traditional.contains("明天"), traditional.contains("下午") else {
                throw Failure.message("中文辨識未包含預期時間，請檢查測試音檔與輸出")
            }
            let mixed = zh + Array(repeating: Float.zero, count: 4000) + data
            let raw = try await recognizer.recognize(mixed, language: .mixed, clean: true)
            let converted = Transcript.render(raw, traditional: true)
            print("雙語", converted)
            guard converted.contains("明天"), converted.lowercased().contains("meeting") else {
                throw Failure.message("雙語測試漏詞")
            }
            let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 580, height: 120))
            editor.string = "A[slot]B"
            editor.setSelectedRange(NSRange(location: 1, length: 6))
            editor.insertText(converted, replacementRange: editor.selectedRange())
            guard editor.string == "A" + converted + "B" else {
                throw Failure.message("原生文字編輯器插入位置不符")
            }
            print("原生文字欄位替換通過")
            print("Core ML 轉錄檢查通過。快捷鍵與跨 App 輸入請另行驗收。")
            exit(0)
        } catch { print("檢查未完成", error.localizedDescription); exit(1) }
    }
}
