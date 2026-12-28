import Foundation

struct FileOutcome {
    var words: [Word] = []
    var lang: String?
    var rtf: Double = 0
    var error: String?
    var cancelled: Bool = false
}

/// Speech-only filter matching the web app: keeps 30 ms frames louder than the clip's noise floor (+12 dB, at least
/// −55 dBFS), padded by 200 ms on both sides.
func speechOnly(_ a: [Float]) -> [Float] {
    let hop = 480
    let nf = a.count / hop
    guard nf > 0 else { return [] }
    var db = [Float](repeating: 0, count: nf)
    for f in 0..<nf {
        var e: Float = 0
        let base = f * hop
        for i in base..<(base + hop) { let v = a[i]; e += v * v }
        db[f] = 10 * log10(e / Float(hop) + 1e-12)
    }
    let sorted = db.sorted()
    let floor = sorted[Int(Double(nf) * 0.1)]
    let thr = max(floor + 12, -55)
    let pad = 7 // 200 ms / 30 ms
    var keep = [Bool](repeating: false, count: nf)
    for f in 0..<nf where db[f] > thr {
        for g in max(0, f - pad)...min(nf - 1, f + pad) { keep[g] = true }
    }
    let kept = keep.filter { $0 }.count
    guard kept > 0 else { return [] }
    var out: [Float] = []
    out.reserveCapacity(kept * hop)
    for f in 0..<nf where keep[f] {
        out.append(contentsOf: a[(f * hop)..<((f + 1) * hop)])
    }
    return out
}

/// Thin, serialized wrapper around the tinyasr + tinylid C API. Every stored property is touched only on `queue`.
final class AsrEngine {
    let queue = DispatchQueue(label: "app.lingolex.engine", qos: .userInitiated)

    private var vad: [UInt8] = []
    private var para: [UInt8] = []
    private var lid: OpaquePointer?
    private(set) var lidLangs: [String] = []
    private var models: [String: OpaquePointer] = [:]
    private var lru: [String] = []
    private(set) var threads: Int = 1
    private(set) var booted = false

    var libraryVersion: UInt32 { tinyasr_version() }

    // MARK: Base assets

    private func readGz(_ url: URL) -> [UInt8]? {
        var n = 0
        guard FileManager.default.fileExists(atPath: url.path),
              let p = lingolex_read_gz(url.path, &n), n > 0 else { return nil }
        defer { lingolex_free(p) }
        return Array(UnsafeBufferPointer(start: p, count: n))
    }

    /// Loads the VAD, paragraph model and tinylid detector from the bundled base assets. Call on `queue`.
    func boot(baseDir: URL) -> String? {
        if booted { return nil }
        guard let vadBytes = readGz(baseDir.appendingPathComponent("silero_vad.onnx.gz")) else {
            return "The bundled voice-activity model is missing."
        }
        guard let paraBytes = readGz(baseDir.appendingPathComponent("tinypar.tpar.gz")) else {
            return "The bundled paragraph model is missing."
        }
        guard let lidBytes = readGz(baseDir.appendingPathComponent("tinylid.bin.gz")) else {
            return "The bundled language detector is missing."
        }
        vad = vadBytes
        para = paraBytes
        threads = max(1, min(Int(lingolex_perf_cores()), 8))
        let lidModel = lidBytes.withUnsafeBufferPointer { tinyasr_load_lid_helper($0.baseAddress, $0.count) }
        guard let lidModel else { return "The language detector couldn’t be loaded." }
        lid = lidModel
        let n = tinylid_num_languages(lidModel)
        lidLangs = (0..<n).map { i in
            if let p = tinylid_language(lidModel, i) { return String(cString: p) }
            return ""
        }
        vad.withUnsafeBufferPointer { tinylid_set_vad(lidModel, $0.baseAddress, $0.count) }
        tinylid_set_threads(lidModel, UInt32(threads))
        booted = true
        return nil
    }

    // MARK: Language packs

    /// Loads (or reuses) a compressed .tzf.gz pack. Call on `queue` with no live session on a pack being evicted.
    func loadPack(id: String, file: String, modelsDir: URL) -> String? {
        if models[id] != nil {
            lru.removeAll { $0 == id }
            lru.append(id)
            return nil
        }
        let url = modelsDir.appendingPathComponent(file + ".gz")
        guard let bytes = readGz(url) else {
            return "The \(id) model is missing from the app bundle."
        }
        var err = [CChar](repeating: 0, count: 512)
        let m: OpaquePointer? = bytes.withUnsafeBufferPointer { ab in
            vad.withUnsafeBufferPointer { vb in
                tinyasr_load(ab.baseAddress, ab.count, vb.baseAddress, vb.count, &err, 512)
            }
        }
        guard let m else {
            let msg = String(cString: err)
            return msg.isEmpty ? "The \(id) model didn’t load." : msg
        }
        para.withUnsafeBufferPointer { _ = tinyasr_set_para(m, $0.baseAddress, $0.count, &err, 512) }
        tinyasr_set_threads(m, UInt32(threads))
        models[id] = m
        lru.removeAll { $0 == id }
        lru.append(id)
        while lru.count > 2 {
            let old = lru.removeFirst()
            if old != id, let om = models.removeValue(forKey: old) { tinyasr_free(om) }
        }
        return nil
    }

    // MARK: Spoken language ID

    /// Probabilities over every tinylid class for up to 30 s of 16 kHz speech-only audio. Call on `queue`.
    func detect(_ x: [Float]) -> LidResult? {
        guard let lid, !lidLangs.isEmpty, !x.isEmpty else { return nil }
        let n = lidLangs.count
        var probs = [Float](repeating: 0, count: n)
        let audio = x.count > 480_000 ? Array(x.prefix(480_000)) : x
        let rc: Int32 = audio.withUnsafeBufferPointer { ab in
            probs.withUnsafeMutableBufferPointer { ob in
                if threads > 1 {
                    return tinylid_predict_parallel(lid, ab.baseAddress, ab.count, 16000, 0, ob.baseAddress)
                }
                return tinylid_predict(lid, ab.baseAddress, ab.count, 16000, 0, ob.baseAddress)
            }
        }
        guard rc == 0 else { return nil }
        var top: [LidHit] = []
        for (i, p) in probs.enumerated() where lidLangs[i] != "other" && lidLangs[i] != "" {
            top.append(LidHit(lang: lidLangs[i], p: p))
        }
        top.sort { $0.p > $1.p }
        top = Array(top.prefix(5))
        guard let first = top.first else { return nil }
        return LidResult(lang: first.lang, p: first.p, top: top)
    }

    // MARK: Live sessions

    func startSession(packId: String, lang: String) -> (OpaquePointer?, String?) {
        guard let m = models[packId] else { return (nil, "That language model isn’t loaded yet.") }
        var err = [CChar](repeating: 0, count: 512)
        let s = lang.withCString { cs in tinyasr_session_new(m, cs, nil, 1, 0, &err, 512) }
        if let s { return (s, nil) }
        let msg = String(cString: err)
        return (nil, msg.isEmpty ? "Couldn’t start recognition." : msg)
    }

    private func parseEvents(_ json: String?) -> [EngineEvent] {
        guard let json, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([EngineEvent].self, from: data)) ?? []
    }

    func pushSession(_ s: OpaquePointer, _ x: [Float]) -> [EngineEvent] {
        let json: String? = x.withUnsafeBufferPointer { b in
            guard let base = b.baseAddress, !b.isEmpty, let p = tinyasr_session_push(s, base, b.count) else { return nil }
            return String(cString: p)
        }
        return parseEvents(json)
    }

    func finishSession(_ s: OpaquePointer) -> [EngineEvent] {
        guard let p = tinyasr_session_finish(s) else { return [] }
        return parseEvents(String(cString: p))
    }

    func freeSession(_ s: OpaquePointer?) {
        if let s { tinyasr_session_free(s) }
    }

    // MARK: The single live session (all called on `queue`)

    private var live: OpaquePointer?

    func beginLive(packId: String, lang: String) -> String? {
        if let s = live { tinyasr_session_free(s); live = nil }
        let (s, err) = startSession(packId: packId, lang: lang)
        guard let s else { return err }
        live = s
        return nil
    }

    func pushLive(_ x: [Float]) -> [EngineEvent] {
        guard let s = live else { return [] }
        return pushSession(s, x)
    }

    func finishLive() -> [EngineEvent] {
        guard let s = live else { return [] }
        let ev = finishSession(s)
        tinyasr_session_free(s)
        live = nil
        return ev
    }

    func cancelLive() {
        if let s = live { tinyasr_session_free(s); live = nil }
    }

    /// Starts a fresh live session (in a possibly new language) and replays everything heard so far.
    func replayLive(packId: String, lang: String, audio: [Float], finish: Bool) -> (events: [EngineEvent], error: String?) {
        cancelLive()
        let (s, err) = startSession(packId: packId, lang: lang)
        guard let s else { return ([], err) }
        live = s
        var events: [EngineEvent] = []
        let step = 640
        audio.withUnsafeBufferPointer { b in
            guard let base = b.baseAddress else { return }
            var off = 0
            while off < b.count {
                let n = min(step, b.count - off)
                if let p = tinyasr_session_push(s, base + off, n) {
                    events.append(contentsOf: parseEvents(String(cString: p)))
                }
                off += n
            }
        }
        if finish {
            if let p = tinyasr_session_finish(s) { events.append(contentsOf: parseEvents(String(cString: p))) }
            tinyasr_session_free(s)
            live = nil
        }
        return (events, nil)
    }

    // MARK: Whole-file transcription (blocking; run on `queue`)

    func transcribeFile(packId: String, lang: String, x: [Float], progress: (Float) -> Void, cancelled: () -> Bool) -> FileOutcome {
        guard let m = models[packId] else { return FileOutcome(error: "That language model isn’t loaded yet.") }
        var err = [CChar](repeating: 0, count: 512)
        let f: OpaquePointer? = lang.withCString { cs in tinyasr_file_new(m, cs, 1, &err, 512) }
        guard let f else {
            let msg = String(cString: err)
            return FileOutcome(error: msg.isEmpty ? "Couldn’t start transcription." : msg)
        }
        defer { tinyasr_file_free(f) }
        let t0 = CFAbsoluteTimeGetCurrent()
        let totalSec = Double(x.count) / 16000.0
        let step = 80000
        var words: [Word] = []
        let decoder = JSONDecoder()

        func drain() {
            while let p = tinyasr_file_next(f) {
                if let arr = try? decoder.decode([Word].self, from: Data(String(cString: p).utf8)) {
                    words.append(contentsOf: arr)
                }
            }
        }

        var off = 0
        while off < x.count {
            if cancelled() { return FileOutcome(words: words, lang: nil, rtf: 0, error: nil, cancelled: true) }
            let n = min(step, x.count - off)
            x.withUnsafeBufferPointer { b in
                if let base = b.baseAddress { tinyasr_file_push(f, base + off, n) }
            }
            off += n
            drain()
            let pos = tinyasr_file_position(f)
            if totalSec > 0, pos >= 0 { progress(min(1, pos / Float(totalSec))) }
        }
        tinyasr_file_finish(f)
        drain()
        let dt = max(0.001, CFAbsoluteTimeGetCurrent() - t0)
        let outLang = tinyasr_file_lang(f).map { String(cString: $0) }
        progress(1)
        return FileOutcome(words: words, lang: outLang, rtf: totalSec / dt, error: nil, cancelled: false)
    }
}

/// C shim for tinylid_load so the call site above stays a single expression.
private func tinyasr_load_lid_helper(_ p: UnsafePointer<UInt8>?, _ n: Int) -> OpaquePointer? {
    guard let p else { return nil }
    return tinylid_load(p, n)
}
