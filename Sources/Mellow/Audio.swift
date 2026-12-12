import AVFoundation
import Accelerate
import Foundation

/// The converter and its input block are used synchronously by a single tap.
final class Sampler {
    private let converter: AVAudioConverter
    private let target: AVAudioFormat
    private let lock = NSLock()
    private var samples: [Float] = []
    private var level: Float = 0
    private var failed = false
    private var closed = false
    private var output: AVAudioPCMBuffer?
    private let deliver: (([Float]) -> Void)?
    private var captured = 0

    init(format: AVAudioFormat, deliver: (([Float]) -> Void)? = nil) throws {
        guard format.sampleRate > 0, format.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let converter = AVAudioConverter(from: format, to: mono) else {
            throw Failure.message("No microphone available")
        }
        self.converter = converter
        self.deliver = deliver
        self.target = mono
        converter.primeMethod = .none
        samples.reserveCapacity(deliver == nil ? 16000 * 15 : 18_432)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let count = ceil(Double(buffer.frameLength) * 16000 / buffer.format.sampleRate) + 64
        let capacity = AVAudioFrameCount(count)
        if (output?.frameCapacity ?? 0) < capacity {
            output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity)
        }
        guard let out = output else { lock.withLock { failed = true }; return }
        out.frameLength = 0
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, state in
            if supplied { state.pointee = .noDataNow; return nil }
            supplied = true
            state.pointee = .haveData
            return buffer
        }
        guard status != .error, let data = out.floatChannelData?[0] else {
            lock.withLock { failed = true }
            return
        }
        guard out.frameLength > 0 else { return }
        var rms: Float = 0
        vDSP_rmsqv(data, 1, &rms, vDSP_Length(out.frameLength))
        lock.withLock {
            guard !closed else { return }
            level = max(level, rms)
            let count = min(Int(out.frameLength), 16000 * 600 - captured)
            captured += count
            samples.append(contentsOf: UnsafeBufferPointer(start: data, count: count))
            if let deliver, samples.count >= 16000 {
                deliver(samples)
                samples = []
                samples.reserveCapacity(18_432)
            }
        }
    }

    func meter() -> Float {
        lock.withLock { defer { level *= 0.6 }; return level }
    }

    func take() throws -> [Float] {
        try lock.withLock {
            closed = true
            if failed { throw Failure.message("Audio format changed. Please try again.") }
            return samples
        }
    }
}

// All mutable engine state is confined to the serial capture queue.
final class Microphone: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Mellow.capture", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var sampler: Sampler?
    private var notification: NSObjectProtocol?

    func start(stream: DictationStream, ready: @escaping (Sampler) -> Void, failure: @escaping (Error) -> Void) {
        queue.async {
            let engine = AVAudioEngine()
            let node = engine.inputNode
            do {
                let format = node.outputFormat(forBus: 0)
                let sampler = try Sampler(format: format, deliver: stream.offer)
                node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    sampler.append(buffer)
                }
                self.engine = engine
                self.sampler = sampler
                engine.prepare()
                try engine.start()
                self.notification = NotificationCenter.default.addObserver(
                    forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
                ) { _ in failure(Failure.message("Microphone changed. Please try again.")) }
                DispatchQueue.main.async { ready(sampler) }
            } catch {
                self.stop()
                DispatchQueue.main.async { failure(error) }
            }
        }
    }

    private func stop() {
        if let notification { NotificationCenter.default.removeObserver(notification) }
        notification = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        sampler = nil
    }

    func finish() async throws -> [Float] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                let current = self.sampler
                self.stop()
                do { continuation.resume(returning: try current?.take() ?? []) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    func cancel() { queue.async { self.stop() } }
}
