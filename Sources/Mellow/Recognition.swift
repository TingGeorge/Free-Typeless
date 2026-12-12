import Foundation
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
    init(_ report: @escaping @Sendable (Int) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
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
        while let data = try reader.read(upToCount: 1 << 20), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == entry.sha256
    }

    static func install(progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        let session = URLSession(configuration: .ephemeral)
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
    private let pipeline = CoherePipeline()
    private var loaded: Task<CoherePipeline.LoadedModels, Error>?
    private var eviction: Task<Void, Never>?
    private var generation = 0

    private func expire(_ token: Int) {
        if generation == token { loaded = nil }
    }

    // One shared load even if the user releases Fn before Core ML finishes.
    private func load() -> Task<CoherePipeline.LoadedModels, Error> {
        if let loaded { return loaded }
        let job = Task {
            let dir = ModelStore.directory
            return try await CoherePipeline.loadModels(
                encoderDir: dir, decoderDir: dir, vocabDir: dir, model: .transcribe2Nano,
                wordTimestamps: false)
        }
        loaded = job
        return job
    }

    private func scheduleExpiry(_ token: Int) {
        guard token == generation else { return }
        eviction?.cancel()
        eviction = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            await self?.expire(token)
        }
    }

    func prepare() async {
        generation += 1
        let token = generation
        do {
            _ = try await load().value
            scheduleExpiry(token)
        } catch { expire(token) }
    }

    func recognize(_ samples: [Float], language: DictationCore.Language, clean: Bool) async throws -> String {
        guard samples.count >= 3200, !CoherePipeline.isEffectivelySilent(samples[...]) else {
            throw Failure.message("No speech detected. Please try again.")
        }
        eviction?.cancel()
        generation += 1
        let token = generation
        defer { scheduleExpiry(token) }
        let models: CoherePipeline.LoadedModels
        do { models = try await load().value }
        catch { expire(token); throw error }
        try Task.checkCancellation()
        let lang: CohereAsrConfig.Language? = language == .mixed ? nil : (language == .english ? .english : .chinese)
        let result = try await pipeline.transcribeLong(audio: samples, models: models,
            language: lang, transcriptMode: clean ? .clean : .verbatim,
            chunking: .pauseAligned(maxSeconds: 23, searchSeconds: 4),
            skipSilentWindows: true, maxConcurrency: 1)
        try Task.checkCancellation()
        guard result.cappedWindows == 0 else {
            throw Failure.message("Try a shorter recording.")
        }
        guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.message("No speech detected. Please try again.")
        }
        return result.text
    }
}
