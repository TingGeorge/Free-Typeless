import Foundation
import Darwin
import CoreML
import CryptoKit
import FluidAudio
import DictationCore

enum Failure: LocalizedError {
    case message(String)
    var errorDescription: String? { messageText }
    var messageText: String {
        switch self { case .message(let text): return text }
    }
}

/// System and library errors can be in the user's macOS language. Keep them
/// in diagnostics only, never in text displayed in the app.
enum AppMessage {
    static func installFailure(_ error: Error) -> String {
        if let failure = error as? Failure { return failure.messageText }
        let system = error as NSError
        if system.domain == NSURLErrorDomain {
            switch URLError.Code(rawValue: system.code) {
            case .notConnectedToInternet: return "You’re offline. Connect to download the speech model."
            case .timedOut: return "The download timed out. Try again."
            default: return "Couldn’t download the speech model. Check your connection and try again."
            }
        }
        if system.domain == NSCocoaErrorDomain, system.code == CocoaError.fileWriteOutOfSpace.rawValue {
            return "Not enough disk space. Free up space and try again."
        }
        return "Couldn’t install the speech model. Check available storage and try again."
    }
}

private final class Transfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let report: @Sendable (Int) -> Void
    // One observer per file. URLSession serializes callbacks on its delegate queue.
    private var lastReport: TimeInterval = 0
    init(_ report: @escaping @Sendable (Int) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastReport >= 0.1 else { return }
        lastReport = now
        report(Int(totalBytesWritten))
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}

enum ModelStore {
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "Mellow/Nano/" + ModelFile.revision)
    static var installed: Bool {
        ModelFile.required.allSatisfy {
            (try? directory.appending(path: $0.path).resourceValues(forKeys: [.fileSizeKey]).fileSize) == $0.bytes
        }
    }

    private static func valid(_ file: URL, entry: ModelFile) throws -> Bool {
        guard (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == entry.bytes else { return false }
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        var hash = SHA256()
        // Reuse one allocation across the entire weight file. Foundation's
        // autoreleased Data chunks can otherwise outlive this verification.
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        let fd = reader.fileDescriptor
        try buffer.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            while true {
                try Task.checkCancellation()
                let count = Darwin.read(fd, bytes.baseAddress!, bytes.count)
                if count == 0 { break }
                if count < 0 {
                    if errno == EINTR { continue }
                    throw CocoaError(.fileReadUnknown)
                }
                hash.update(bufferPointer: UnsafeRawBufferPointer(start: bytes.baseAddress!, count: count))
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == entry.sha256
    }

    static func install(progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let total = Double(ModelFile.required.reduce(0) { $0 + $1.bytes })
        var completed = 0
        for entry in ModelFile.required {
            try Task.checkCancellation()
            let file = directory.appending(path: entry.path)
            if try !valid(file, entry: entry) {
                let url = URL(string: "https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml/resolve/"
                              + ModelFile.revision + "/q8/" + entry.path)!
                let observer = Transfer { [completed] count in
                    progress(Double(completed + min(entry.bytes, count)) / total)
                }
                let (temp, response) = try await session.download(from: url, delegate: observer)
                defer { try? fm.removeItem(at: temp) }
                guard (response as? HTTPURLResponse)?.statusCode == 200, try valid(temp, entry: entry) else {
                    throw Failure.message("Incomplete model. Check your connection and retry.")
                }
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
                try fm.moveItem(at: temp, to: file)
            }
            completed += entry.bytes
            progress(Double(completed) / total)
        }
    }
}

actor Recognizer {
    // Avoid constructing the mel extractor or models until there is a recording.
    private lazy var pipeline = CoherePipeline()
    private var loaded: Task<CoherePipeline.LoadedModels, Error>?
    private var eviction: Task<Void, Never>?
    private var generation = 0
    private var users = 0
    private var purgeAfterUse = false
    private var policy = ModelPolicy.adaptive
    private var previousFinish: TimeInterval?
    private(set) var loadCount = 0
    var hasModel: Bool { loaded != nil }

    func configure(_ policy: ModelPolicy) {
        self.policy = policy
        if users == 0 && loaded != nil { schedule(recent: false) }
    }

    func releaseMemory() {
        generation += 1
        eviction?.cancel()
        eviction = nil
        previousFinish = nil
        if users == 0 { loaded = nil }
        else { purgeAfterUse = true }
    }

    private func expire(_ token: Int) {
        if generation == token && users == 0 { releaseMemory() }
    }

    private func schedule(recent: Bool) {
        generation += 1
        let token = generation
        eviction?.cancel()
        guard loaded != nil else { return }
        let process = ProcessInfo.processInfo
        let constrained = process.isLowPowerModeEnabled || process.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        let seconds = policy.idleSeconds(recent: recent, constrained: constrained)
        if seconds == 0 || purgeAfterUse {
            purgeAfterUse = false
            releaseMemory()
            return
        }
        eviction = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds), tolerance: .seconds(1)) }
            catch { return }
            await self?.expire(token)
        }
    }

    // Keep one shared load alive for the whole recording, even during long pauses.
    func begin() async throws {
        users += 1
        generation += 1
        eviction?.cancel()
        if loaded == nil {
            loadCount += 1
            loaded = Task {
                let dir = ModelStore.directory
                return try await CoherePipeline.loadModels(
                    encoderDir: dir, decoderDir: dir, vocabDir: dir, model: .transcribe2Nano,
                    computeUnits: .cpuAndNeuralEngine, wordTimestamps: false)
            }
        }
        do { _ = try await loaded?.value }
        catch {
            users -= 1
            if users == 0 { loaded = nil; purgeAfterUse = false }
            throw error
        }
    }

    func end(success: Bool) {
        precondition(users > 0)
        users -= 1
        guard users == 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let recent = previousFinish.map { now - $0 <= 180 } ?? false
        if success { previousFinish = now }
        if !success && previousFinish == nil { purgeAfterUse = true }
        schedule(recent: recent)
    }

    func prepare() async {
        do {
            try await begin()
            // Warming after installation is not a completed dictation.
            users -= 1
            if users == 0 { schedule(recent: false) }
        } catch { /* Retry on the next explicit dictation. */ }
    }

    static func silent(_ samples: [Float]) -> Bool {
        samples.count < 3200 || CoherePipeline.isEffectivelySilent(samples[...])
    }

    func recognize(_ samples: [Float], language: DictationCore.Language, clean: Bool) async throws -> String {
        guard !Self.silent(samples) else { throw Failure.message("No speech detected. Please try again.") }
        try await begin()
        var success = false
        defer { end(success: success) }
        let text = try await decode(samples, language: language, clean: clean)
        guard !text.isEmpty else { throw Failure.message("No speech detected. Please try again.") }
        success = true
        return text
    }

    func decode(_ samples: [Float], language: DictationCore.Language, clean: Bool) async throws -> String {
        try Task.checkCancellation()
        guard let models = try await loaded?.value else { throw Failure.message("Please verify the speech model.") }
        let lang: CohereAsrConfig.Language? = language == .mixed ? nil : (language == .english ? .english : .chinese)
        let result = try await pipeline.transcribeLong(audio: samples, models: models,
            language: lang, transcriptMode: clean ? .clean : .verbatim,
            chunking: .pauseAligned(maxSeconds: 23, searchSeconds: 4),
            skipSilentWindows: true, maxConcurrency: 1)
        try Task.checkCancellation()
        guard result.cappedWindows == 0 else { throw Failure.message("Try a shorter recording.") }
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// One serial consumer per recording. Only the final, complete result reaches
/// the destination. The stream owns immutable batches, never a microphone.
final class DictationStream: Sendable {
    private let sink: AsyncStream<[Float]>.Continuation
    private let job: Task<String, Error>

    init(recognizer: Recognizer, language: DictationCore.Language, clean: Bool,
         traditional: Bool, dictionary: String) {
        let (stream, sink) = AsyncStream<[Float]>.makeStream()
        self.sink = sink
        job = Task(priority: .userInitiated) {
            try Task.checkCancellation()
            try await recognizer.begin()
            do {
                var buffer = SpeechBuffer()
                var parts = [String]()
                for await packet in stream {
                    try Task.checkCancellation()
                    if let chunk = buffer.push(packet), !Recognizer.silent(chunk) {
                        let text = try await recognizer.decode(chunk, language: language, clean: clean)
                        if !text.isEmpty { parts.append(text) }
                    }
                }
                try Task.checkCancellation()
                if !Recognizer.silent(buffer.pending) {
                    let text = try await recognizer.decode(buffer.pending, language: language, clean: clean)
                    if !text.isEmpty { parts.append(text) }
                }
                try Task.checkCancellation()
                let text = Transcript.render(SpeechBuffer.join(parts), traditional: traditional,
                                             dictionary: dictionary, clean: clean)
                guard !text.isEmpty else { throw Failure.message("No speech detected. Please try again.") }
                await recognizer.end(success: true)
                return text
            } catch {
                await recognizer.end(success: false)
                throw error
            }
        }
    }

    func offer(_ packet: [Float]) { sink.yield(packet) }
    func finish(_ remainder: [Float]) async throws -> String {
        if !remainder.isEmpty { offer(remainder) }
        sink.finish()
        return try await job.value
    }
    func cancel() {
        job.cancel()
        sink.finish()
    }
    deinit { cancel() }
}
