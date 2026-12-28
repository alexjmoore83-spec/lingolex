import AVFoundation
import Foundation

enum AudioError: LocalizedError {
    case noInput
    case converter
    case empty

    var errorDescription: String? {
        switch self {
        case .noInput: return "No microphone was found. Connect one and try again."
        case .converter: return "Couldn’t set up audio conversion."
        case .empty: return "That audio file is empty."
        }
    }
}

/// Converts arbitrary PCM buffers to mono float32 at 16 kHz — the format tinyasr expects.
final class PCMConverter {
    static let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private let converter: AVAudioConverter
    private let sourceRate: Double

    init?(from source: AVAudioFormat) {
        guard source.sampleRate > 0, source.channelCount > 0,
              let c = AVAudioConverter(from: source, to: PCMConverter.target) else { return nil }
        converter = c
        sourceRate = source.sampleRate
    }

    /// One input buffer in, the converted samples out (state is kept between calls for fractional resampling).
    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16000.0 / sourceRate) + 128
        guard let out = AVAudioPCMBuffer(pcmFormat: PCMConverter.target, frameCapacity: capacity) else { return [] }
        var supplied = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        if error != nil || out.frameLength == 0 { return [] }
        guard let channel = out.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
    }
}

/// Decode any audio file macOS understands (WAV, AIFF, M4A, MP3, FLAC, CAF…) into 16 kHz mono floats.
func decodeFileTo16k(url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let src = file.processingFormat
    guard file.length > 0 else { throw AudioError.empty }
    guard let converter = AVAudioConverter(from: src, to: PCMConverter.target) else { throw AudioError.converter }
    let chunkFrames: AVAudioFrameCount = 65536
    guard let inBuf = AVAudioPCMBuffer(pcmFormat: src, frameCapacity: chunkFrames) else { throw AudioError.converter }
    let outCap = AVAudioFrameCount(Double(chunkFrames) * 16000.0 / src.sampleRate) + 512
    guard let outBuf = AVAudioPCMBuffer(pcmFormat: PCMConverter.target, frameCapacity: outCap) else { throw AudioError.converter }

    var result: [Float] = []
    let est = Int(Double(file.length) * 16000.0 / src.sampleRate)
    result.reserveCapacity(max(16000, est))

    func drain() -> Bool {
        // Pull converted samples until the converter needs more input. Returns false on error.
        var guardCount = 0
        while guardCount < 64 {
            guardCount += 1
            outBuf.frameLength = 0
            var error: NSError?
            let status = converter.convert(to: outBuf, error: &error) { _, s in
                s.pointee = .noDataNow
                return nil
            }
            if error != nil { return false }
            if outBuf.frameLength > 0, let ch = outBuf.floatChannelData?[0] {
                result.append(contentsOf: UnsafeBufferPointer(start: ch, count: Int(outBuf.frameLength)))
            }
            if status != .haveData { break }
        }
        return true
    }

    while file.framePosition < file.length {
        inBuf.frameLength = 0
        do { try file.read(into: inBuf, frameCount: chunkFrames) } catch { break } // trailing partial packet / EOF
        if inBuf.frameLength == 0 { break }
        var supplied = false
        var guardCount = 0
        while guardCount < 64 {
            guardCount += 1
            outBuf.frameLength = 0
            var error: NSError?
            let status = converter.convert(to: outBuf, error: &error) { _, s in
                if supplied { s.pointee = .noDataNow; return nil }
                supplied = true
                s.pointee = .haveData
                return inBuf
            }
            if error != nil { throw error! }
            if outBuf.frameLength > 0, let ch = outBuf.floatChannelData?[0] {
                result.append(contentsOf: UnsafeBufferPointer(start: ch, count: Int(outBuf.frameLength)))
            }
            if status == .haveData { continue }
            break
        }
    }
    // Flush whatever the resampler still holds.
    for _ in 0..<64 {
        outBuf.frameLength = 0
        var error: NSError?
        let status = converter.convert(to: outBuf, error: &error) { _, s in
            s.pointee = .endOfStream
            return nil
        }
        if error != nil { break }
        if outBuf.frameLength > 0, let ch = outBuf.floatChannelData?[0] {
            result.append(contentsOf: UnsafeBufferPointer(start: ch, count: Int(outBuf.frameLength)))
        }
        if status != .haveData { break }
    }
    _ = drain
    return result
}

/// Live microphone → 16 kHz mono chunks of 640 samples (40 ms), delivered on a private queue.
final class MicCapture {
    static let chunkSize = 640
    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "app.lingolex.mic", qos: .userInteractive)
    private var converter: PCMConverter?
    private var pending: [Float] = []
    private var running = false
    private(set) var simulated = false

    var onChunk: (([Float]) -> Void)?

    static func authorizationStatus() -> AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    /// Test hook: when set, the microphone is replaced by a real-time replay of this audio file.
    static var simulatePath: String? {
        guard let sim = ProcessInfo.processInfo.environment["LINGOLEX_SIMULATE_MIC"], !sim.isEmpty else { return nil }
        return sim
    }

    func start() throws {
        if let sim = MicCapture.simulatePath {
            try startSimulated(path: sim)
            return
        }
        guard !running else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let conv = PCMConverter(from: format) else {
            throw AudioError.noInput
        }
        converter = conv
        pending = []
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self, let converter = self.converter else { return }
            let samples = converter.convert(buffer)
            self.queue.async { self.emit(samples) }
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        running = true
    }

    /// Test hook (LINGOLEX_SIMULATE_MIC=/path/audio): replays a file in real time through the same chunk pipeline.
    private func startSimulated(path: String) throws {
        guard !running else { return }
        let url = URL(fileURLWithPath: path)
        let samples = try decodeFileTo16k(url: url)
        guard !samples.isEmpty else { throw AudioError.empty }
        simulated = true
        running = true
        pending = []
        let timer = DispatchSource.makeTimerSource(queue: queue)
        var offset = 0
        timer.schedule(deadline: .now(), repeating: .milliseconds(40), leeway: .milliseconds(4))
        timer.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            var piece: [Float] = []
            if offset < samples.count {
                let n = min(MicCapture.chunkSize, samples.count - offset)
                piece = Array(samples[offset..<(offset + n)])
                if n < MicCapture.chunkSize { piece.append(contentsOf: [Float](repeating: 0, count: MicCapture.chunkSize - n)) }
                offset += n
            } else {
                piece = [Float](repeating: 0, count: MicCapture.chunkSize)
            }
            self.emit(piece)
        }
        simTimer = timer
        timer.resume()
    }

    private var simTimer: DispatchSourceTimer?

    /// Called on `queue`: emits fixed 40 ms pieces.
    private func emit(_ samples: [Float]) {
        guard running else { return }
        pending.append(contentsOf: samples)
        while pending.count >= MicCapture.chunkSize {
            let chunk = Array(pending.prefix(MicCapture.chunkSize))
            pending.removeFirst(MicCapture.chunkSize)
            onChunk?(chunk)
        }
    }

    func stop() {
        guard running else { return }
        running = false
        if simulated {
            simTimer?.cancel()
            simTimer = nil
            simulated = false
            return
        }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil
    }
}
