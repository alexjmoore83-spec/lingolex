import Foundation

// Lingolex command-line self-test: transcribes audio files with the same engine the app uses.
//   lingolex-cli [--resources DIR] [--lang CODE | --auto] [--export txt|md|srt|vtt|json] [--out FILE] <audio> [audio…]

func fputsStderr(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

var resourcesDir: URL?
var forcedLang: String?
var exportFormat: String?
var outPath: String?
var inputs: [String] = []
let argv = CommandLine.arguments
var i = 1
while i < argv.count {
    let a = argv[i]
    func next() -> String { i += 1; return i < argv.count ? argv[i] : "" }
    switch a {
    case "--resources": resourcesDir = URL(fileURLWithPath: next())
    case "--lang": forcedLang = next()
    case "--auto": forcedLang = nil
    case "--export": exportFormat = next()
    case "--out": outPath = next()
    default:
        if a.hasPrefix("--") { fputsStderr("Unknown option \(a)"); exit(2) }
        inputs.append(a)
    }
    i += 1
}

func findResources() -> URL? {
    if let r = resourcesDir { return r }
    if let env = ProcessInfo.processInfo.environment["LINGOLEX_RESOURCES"], !env.isEmpty { return URL(fileURLWithPath: env) }
    let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
    for cand in [exe.appendingPathComponent("Resources"), exe.appendingPathComponent("../Resources").standardizedFileURL,
                 URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("native/Resources")] {
        if FileManager.default.fileExists(atPath: cand.appendingPathComponent("models.json").path) { return cand }
    }
    return nil
}

guard let res = findResources(), let registry = Registry.load(from: res.appendingPathComponent("models.json")) else {
    fputsStderr("Couldn’t find models.json (use --resources <native/Resources>).")
    exit(2)
}
guard !inputs.isEmpty else {
    fputsStderr("usage: lingolex-cli [--resources DIR] [--lang CODE] [--export FORMAT] [--out FILE] <audio> [audio…]")
    exit(2)
}

let engine = AsrEngine()
var bootError: String?
engine.queue.sync { bootError = engine.boot(baseDir: res.appendingPathComponent("Base")) }
if let bootError { fputsStderr("Engine boot failed: \(bootError)"); exit(1) }

let modelsDir = res.appendingPathComponent("Models")
let LID_AT: [(Double, Float)] = [(1, 0.85), (2, 0.75), (5, 0.6), (10, 0.6), (20, 0.6)]
let LID_MOVE: Float = 0.4

var failures = 0
for input in inputs {
    let url = URL(fileURLWithPath: input)
    let name = url.lastPathComponent
    let t0 = CFAbsoluteTimeGetCurrent()
    var samples: [Float]
    do { samples = try decodeFileTo16k(url: url) } catch {
        fputsStderr("\(name): couldn’t decode — \(error.localizedDescription)"); failures += 1; continue
    }
    let dur = Double(samples.count) / 16000.0
    var lang = forcedLang
    var prob: Float?
    var modelId: String?
    var auto = lang == nil

    if auto {
        let sp = speechOnly(samples)
        let spSec = Double(sp.count) / 16000.0
        var checks: [(Double, Float)] = []
        if spSec >= 0.5 { checks.append((min(30, spSec), 0.6)) }
        checks.append(contentsOf: LID_AT.reversed())
        var last: LidResult?, first: LidResult?
        engine.queue.sync {
            for (sec, minP) in checks {
                if sec < 0.5 { continue }
                let slice = Array(sp.prefix(Int(sec * 16000)))
                guard let r = engine.detect(slice) else { continue }
                last = r; if first == nil { first = r }
                if r.p >= minP && r.lang != "other" { break }
            }
        }
        if let r = last {
            print(String(format: "  LID: %@ %.0f%% (top: %@) · %.1fs speech", r.lang, r.p * 100, r.top.map { "\($0.lang) \(Int(($0.p * 100).rounded()))%" }.joined(separator: ", "), spSec))
        }
        if let r = last, r.p >= 0.6, r.lang != "other", let mid = registry.lid[r.lang] {
            lang = r.lang; prob = r.p; modelId = mid
        } else if let f = first, let t = f.top.first(where: { registry.lid[$0.lang] != nil && $0.p >= 0.1 }), t.p >= LID_MOVE {
            lang = t.lang; prob = t.p; modelId = registry.lid[t.lang]
            print("  LID: not certain — going with \(t.lang) (\(Int(t.p * 100))%)")
        } else {
            lang = "en"; modelId = registry.lid["en"]; print("  LID: uncertain — falling back to English")
        }
    } else if let l = lang {
        modelId = registry.lid[l] ?? registry.models.first(where: { $0.langs.contains(where: { $0.code.caseInsensitiveCompare(l) == .orderedSame }) })?.id
        if modelId == nil, let li = registry.models.flatMap({ $0.langs }).first(where: { $0.label.caseInsensitiveCompare(l) == .orderedSame }) {
            lang = li.code; modelId = registry.lid[li.code] ?? registry.models.first(where: { $0.langs.contains(li) })?.id
        }
    }
    guard let useLang = lang, let packId = modelId, let pack = registry.models.first(where: { $0.id == packId }) else {
        fputsStderr("\(name): no bundled model handles “\(forcedLang ?? "?")”"); failures += 1; continue
    }
    var langCode = useLang
    if let exact = pack.langs.first(where: { $0.code.caseInsensitiveCompare(useLang) == .orderedSame })?.code { langCode = exact }
    else if let plain = pack.langs.first(where: { $0.code.lowercased().hasPrefix(useLang.lowercased() + "-") })?.code { langCode = plain }

    let tLoad = CFAbsoluteTimeGetCurrent()
    var loadErr: String?
    engine.queue.sync { loadErr = engine.loadPack(id: pack.id, file: pack.file, modelsDir: modelsDir) }
    if let loadErr { fputsStderr("\(name): \(loadErr)"); failures += 1; continue }
    let loadSec = CFAbsoluteTimeGetCurrent() - tLoad

    var outcome = FileOutcome()
    engine.queue.sync {
        outcome = engine.transcribeFile(packId: pack.id, lang: langCode, x: samples, progress: { _ in }, cancelled: { false })
    }
    if let e = outcome.error { fputsStderr("\(name): \(e)"); failures += 1; continue }
    let sec = CFAbsoluteTimeGetCurrent() - t0
    let doc = TranscriptDoc(title: name, languageCode: langCode, languageLabel: langLabel(langCode, registry: registry),
                            languageKnown: true, confidence: auto ? prob.map { Double($0) } : nil, duration: dur, edited: nil,
                            paras: [outcome.words])
    let text = doc.plainText()
    let st = doc.stats()
    print(String(format: "▶ %@  [%@/%@]  %.2fs audio · load %.2fs · transcribe %.2fs (%.1f× real time) · %d words · %d chars · lang %@%@",
                 name, langCode, pack.id, dur, loadSec, dur / max(0.001, outcome.rtf), outcome.rtf, st.words, st.chars,
                 outcome.lang ?? "?", auto ? String(format: " (%.0f%% sure)", (prob ?? 0) * 100) : " (chosen)"))
    if let fmt = exportFormat {
        let built = doc.build(format: fmt)
        if let outPath {
            let target = inputs.count > 1 ? outPath + "-" + url.deletingPathExtension().lastPathComponent + "." + built.ext : outPath
            try? built.content.write(toFile: target, atomically: true, encoding: .utf8)
            print("  wrote \(target)")
        } else {
            print("----- \(built.ext) -----\n\(built.content)-----")
        }
    } else {
        print(text.isEmpty ? "  (no speech recognised)" : text)
    }
    if text.isEmpty { failures += 1 }
}
exit(failures == 0 ? 0 : 1)
