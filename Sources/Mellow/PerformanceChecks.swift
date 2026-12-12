import AppKit
import Darwin
import DictationCore

extension Controller {
    func reportMemory(_ stage: String) {
        var info = task_vm_info_data_t()
        let slots = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(slots)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: slots) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            print("Footprint", stage, info.phys_footprint / 1_048_576,
                  "MiB, resident", info.resident_size / 1_048_576, "MiB")
        }
    }

    /// A fresh instance with its normal status item and pressure observers.
    /// No global event tap, microphone permission request or SwiftUI windows.
    func checkIdle() async {
        try? await Task.sleep(for: .seconds(1))
        reportMemory("menu_only")
        let start = ProcessInfo.processInfo.systemUptime
        let before = clock()
        try? await Task.sleep(for: .seconds(5))
        let cpu = Double(clock() - before) / Double(CLOCKS_PER_SEC)
        print(String(format: "Menu idle %.3f s, process CPU %.4f s",
                     ProcessInfo.processInfo.systemUptime - start, cpu))
        exit(0)
    }

    // Private pasteboard only. Never examine or replace the user's clipboard.
    func checkClipboard() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("original", forType: .string)
        guard let backup = TemporaryPasteboard(board), backup.put("test") else {
            throw Failure.message("Could not stage a temporary paste.")
        }
        guard board.string(forType: .string) == "test", TemporaryPasteboard(board) == nil else {
            throw Failure.message("An overlapping paste would have read transient data.")
        }
        backup.restore()
        guard board.string(forType: .string) == "original",
              let another = TemporaryPasteboard(board), another.put("test") else {
            throw Failure.message("Clipboard was not restored.")
        }
        board.clearContents()
        board.setString("new", forType: .string)
        another.restore()
        guard board.string(forType: .string) == "new" else {
            throw Failure.message("Clipboard changed after a new copy.")
        }
        print("Private pasteboard restore and conflict checks passed.")
    }

    func checkPerformance(recognizer: Recognizer, english: [Float], mandarin: [Float]) async throws {
        let process = ProcessInfo.processInfo
        func makeStream() -> DictationStream {
            DictationStream(recognizer: recognizer, language: .mixed, clean: true,
                            traditional: true, dictionary: "")
        }
        await recognizer.prepare()
        let initialLoads = await recognizer.loadCount
        var times = [Double]()
        for _ in 0..<10 {
            let start = process.systemUptime
            let stream = makeStream()
            let end = min(english.count, 16_000)
            stream.offer(Array(english.prefix(end)))
            let text = try await stream.finish(Array(english.dropFirst(end)))
            times.append(process.systemUptime - start)
            guard text.lowercased().contains("meeting") else {
                throw Failure.message("Repeated dictation dropped a word.")
            }
        }
        times.sort()
        let loads = await recognizer.loadCount
        print(String(format: "Warm stream n=10 median %.3f s max %.3f s", (times[4]+times[5])/2, times[9]))
        print("Loads before/after repeated use:", initialLoads, loads)
        guard initialLoads == loads else { throw Failure.message("Unexpected model reload.") }
        reportMemory("after_10")

        // A real Mandarin recording, a long quiet gap and a separate English voice.
        // Verify that incremental inference preserves both sides of the pause.
        let audio = Array(mandarin[118400..<211200])
        let first = audio + Array(repeating: Float.zero, count: 15 * 16_000)
        let combined = first + Array(repeating: Float.zero, count: 4 * 16_000) + english
        let long = makeStream()
        for start in stride(from: 0, to: combined.count, by: 16_000) {
            long.offer(Array(combined[start..<min(combined.count, start + 16_000)]))
        }
        let text = try await long.finish([])
        print("Long stream:", text)
        guard text.lowercased().contains("meeting"), text.contains(where: { $0.isLetter && !$0.isASCII }) else {
            throw Failure.message("A language was missing across the long pause.")
        }

        let stopped = makeStream()
        stopped.offer(english)
        stopped.cancel()
        do {
            _ = try await stopped.finish([])
            throw Failure.message("Cancelled stream produced text.")
        } catch is CancellationError {}
        try await recognizer.begin()
        await recognizer.releaseMemory()
        guard await recognizer.hasModel else { throw Failure.message("Active model was evicted.") }
        await recognizer.end(success: true)
        guard await !recognizer.hasModel else { throw Failure.message("Idle model was not released.") }
        try await Task.sleep(for: .milliseconds(550))
        reportMemory("released")
        let before = clock()
        let start = process.systemUptime
        try await Task.sleep(for: .seconds(2))
        let cpu = Double(clock() - before) / Double(CLOCKS_PER_SEC)
        print(String(format: "Diagnostic idle %.3f s, process CPU %.4f s", process.systemUptime - start, cpu))
        // Separate first-install Core ML compilation from a reload after eviction.
        let reloadStart = process.systemUptime
        try await recognizer.begin()
        let ready = process.systemUptime
        let textAfterReload = try await recognizer.decode(english, language: .mixed, clean: true)
        await recognizer.end(success: true)
        guard textAfterReload.lowercased().contains("meeting"), await recognizer.loadCount == loads + 1 else {
            throw Failure.message("Model reload check failed.")
        }
        print(String(format: "Reload %.3f s, decode %.3f s", ready - reloadStart, process.systemUptime - ready))
        await recognizer.configure(.compact)
        guard await !recognizer.hasModel else { throw Failure.message("Save memory did not release the model.") }
    }
}
