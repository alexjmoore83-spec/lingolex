import AppKit
import AVFoundation
import SwiftUI

enum OrbState { case idle, loading, recording, processing, error }
enum ToastKind { case info, error, success }

struct ToastInfo: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var kind: ToastKind
}

struct WordRef: Hashable {
    var para: Int
    var word: Int
}

struct Selection: Codable, Equatable {
    var mode: String
    var pack: String?
    var lang: String?
    var isAuto: Bool { mode != "manual" }
}

struct LidDisplay: Equatable {
    var lang: String
    var p: Float
    var top: [LidHit]
    var sec: Double
    var minP: Float
    var sure: Bool
}

struct HistoryItem: Codable, Identifiable {
    var id: String
    var title: String
    var lang: String?
    var prob: Double?
    var duration: Double
    var words: Int
    var chars: Int
    var source: String
    var date: Date
    var paras: [[Word]]
    var hasEdited: Bool
    var editedText: String?
}

/// Smoothed microphone loudness for the orb visualiser. Kept separate so 25 Hz updates never re-render the app.
final class LevelMeter: ObservableObject {
    @Published var level: Double = 0
    private var smoothed: Double = 0

    func push(rms: Double) {
        let target = max(0, min(1, rms * 9))
        smoothed += (target - smoothed) * (target > smoothed ? 0.28 : 0.07)
        if abs(smoothed - level) > 0.004 { level = smoothed }
    }

    func reset() {
        smoothed = 0
        level = 0
    }
}

/// One live take (a press of the orb).
final class Take {
    let id = UUID()
    var lang: String
    var packId: String
    var step = 0
    var busy = false
    var done = false
    var confirmed = false
    var unsupported: String?
    var p: Float?
    var cleared = false
    var paraIndex: Int
    var audio: [Float] = []

    init(lang: String, packId: String, paraIndex: Int) {
        self.lang = lang
        self.packId = packId
        self.paraIndex = paraIndex
    }
}

let LID_AT: [(Double, Float)] = [(1, 0.85), (2, 0.75), (5, 0.6), (10, 0.6), (20, 0.6)]
let LID_MOVE: Float = 0.4

final class AppModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    // MARK: Resources & engine
    let registry: Registry
    let resourcesDir: URL
    let modelsDir: URL
    let engine = AsrEngine()
    let mic = MicCapture()
    let level = LevelMeter()

    // MARK: Published UI state
    @Published var booted = false
    @Published var bootError: String?
    @Published var themeDark = false
    @Published var selection = Selection(mode: "auto")
    @Published var paras: [[Word]] = [[]]
    @Published var openW: [Word] = []
    @Published var tail: [Word] = []
    @Published var edited: String?
    @Published var editing = false
    @Published var recording = false
    @Published var starting = false
    @Published var busy = false
    @Published var finishing = false
    @Published var fileProgress: Double?
    @Published var orbState: OrbState = .idle
    @Published var orbText = "Waking up the engine"
    @Published var engineText = "Starting…"
    @Published var footText = "Waking up the on-device engine…"
    @Published var currentLang: String?
    @Published var sourceLang: String?
    @Published var sourceProb: Float?
    @Published var lastLid: LidDisplay?
    @Published var lastTitle = "New transcript"
    @Published var lastDuration: Double = 0
    @Published var timeMeta = "00:00"
    @Published var recElapsed: Double = 0
    @Published var transcriptRev = 0
    @Published var hasAudio = false
    @Published var playerVisible = false
    @Published var playerTitle = "Audio"
    @Published var playerTime: Double = 0
    @Published var playerDuration: Double = 0
    @Published var playing = false
    @Published var nowRef: WordRef?
    @Published var history: [HistoryItem] = []
    @Published var toast: ToastInfo?
    @Published var langModalOpen = false
    @Published var historyOpen = false
    @Published var showHelp = false
    @Published var statWords = 0
    @Published var statChars = 0

    // MARK: Private state
    private var bootStarted = false
    private var loadedPacks: Set<String> = []
    private var paraSamples: [Int: [Float]] = [:]
    private var paraDur: [Int: Double] = [:]
    private var recAudio: [Float] = []
    private var fileMode = false
    private var fileURL: URL?
    private var mediaName = ""
    private var recStart: Date?
    private var recTimer: Timer?
    private var historyWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private var historyId: String?
    private var startSeq = 0
    private var activeGen = 0
    private var take: Take?
    private var pendingFileAfterStop: URL?
    private var player: AVAudioPlayer?
    private var playerPara: Int?
    private var playerTimer: Timer?
    var keyMonitor: Any?

    // MARK: Init
    override init() {
        let res = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        resourcesDir = res
        modelsDir = res.appendingPathComponent("Models")
        registry = Registry.load(from: res.appendingPathComponent("models.json")) ?? Registry(version: 0, def: "auto", lid: [:], models: [])
        super.init()
        let ud = UserDefaults.standard
        if let t = ud.string(forKey: "lingolex.theme") {
            themeDark = t == "dark"
        } else {
            themeDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
        if let data = ud.data(forKey: "lingolex.selection"), let sel = try? JSONDecoder().decode(Selection.self, from: data) {
            if sel.isAuto || (sel.pack != nil && sel.lang != nil) { selection = sel }
        }
        let histDecoder = JSONDecoder()
        histDecoder.dateDecodingStrategy = .iso8601
        if let data = ud.data(forKey: "lingolex.history.v1"), let items = try? histDecoder.decode([HistoryItem].self, from: data) {
            history = items
        }
        if FileManager.default.fileExists(atPath: appSupportURL.appendingPathComponent("history.json").path),
           let data = try? Data(contentsOf: appSupportURL.appendingPathComponent("history.json")),
           let items = try? histDecoder.decode([HistoryItem].self, from: data) {
            history = items
        }
    }

    var appSupportURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("Lingolex", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: Boot
    func start() {
        guard !bootStarted else { return }
        bootStarted = true
        engine.queue.async {
            let err = self.engine.boot(baseDir: self.resourcesDir.appendingPathComponent("Base"))
            let threads = self.engine.threads
            DispatchQueue.main.async {
                if let err {
                    self.bootError = err
                    self.orbState = .error
                    self.orbText = "The engine couldn’t start"
                    self.engineText = "Engine unavailable"
                    self.footText = err
                    return
                }
                self.booted = true
                self.orbState = .idle
                self.orbText = "Tap the orb and start talking"
                self.engineText = "Engine ready · \(threads) threads"
                self.footText = "Ready when you are."
            }
        }
    }

    // MARK: Derived state
    var auto: Bool { selection.isAuto }
    var isIdle: Bool { !recording && !starting && !busy && !finishing }

    func langLabel(_ code: String?) -> String {
        guard let code, !code.isEmpty else { return "…" }
        return Lingolex.langLabel(code, registry: registry)
    }

    func langNative(_ code: String?) -> String? {
        guard let code else { return nil }
        return registry.models.flatMap { $0.langs }.first(where: { $0.code.caseInsensitiveCompare(code) == .orderedSame })?.native
    }

    var effectiveLang: String? { sourceLang ?? currentLang }

    var langBadge: String {
        if recording && auto, let cur = currentLang { return langLabel(cur) }
        if recording && !auto { return langLabel(selection.lang) }
        if hasContent(), let s = sourceLang {
            var t = langLabel(s)
            if auto, let p = sourceProb { t += " · \(Int((p * 100).rounded()))%" }
            return t
        }
        return "Waiting for words"
    }

    var modeBadge: String {
        if recording { return "Live" }
        if busy || starting { return "Working" }
        return playerVisible ? "Recorded" : "Ready"
    }

    var crumb: String { lastTitle }

    var selectedPack: PackInfo? { registry.models.first(where: { $0.id == selection.pack }) }

    func currentDoc() -> TranscriptDoc {
        let code = sourceLang ?? currentLang
        let known = code != nil || !auto
        return TranscriptDoc(
            title: lastTitle,
            languageCode: code,
            languageLabel: code != nil ? langLabel(code) : "Language not specified",
            languageKnown: known,
            confidence: (auto && sourceProb != nil) ? Double(sourceProb!) : nil,
            duration: lastDuration,
            edited: edited,
            paras: paras
        )
    }

    func plainText() -> String { currentDoc().plainText() }

    func hasContent() -> Bool {
        if let ed = edited { return !ed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return paras.contains { !$0.isEmpty } || !openW.isEmpty || !tail.isEmpty
    }

    func updateStats() {
        let st = currentDoc().stats()
        if statWords != st.words { statWords = st.words }
        if statChars != st.chars { statChars = st.chars }
    }

    func paraHasAudio(_ pi: Int) -> Bool { paraSamples[pi] != nil }

    var canSaveWav: Bool { !recAudio.isEmpty }
    var langPackCount: Int { registry.models.count }
    var langVoiceCount: Int { registry.models.reduce(0) { $0 + $1.langs.count } }

    // MARK: Preferences
    func setTheme(_ dark: Bool) {
        themeDark = dark
        UserDefaults.standard.set(dark ? "dark" : "light", forKey: "lingolex.theme")
    }

    func toggleTheme() { setTheme(!themeDark) }

    func saveSelection() {
        if let data = try? JSONEncoder().encode(selection) { UserDefaults.standard.set(data, forKey: "lingolex.selection") }
    }

    func savedLastLid() -> String? {
        guard let l = UserDefaults.standard.string(forKey: "lingolex.lastLid"), registry.lid[l] != nil else { return nil }
        return l
    }

    func saveLastLid(_ l: String) { UserDefaults.standard.set(l, forKey: "lingolex.lastLid") }

    func localeLang() -> String? {
        guard let raw = Locale.preferredLanguages.first?.lowercased() else { return nil }
        let keys = Array(registry.lid.keys)
        if let exact = keys.first(where: { $0.lowercased() == raw }) { return exact }
        let base = raw.split(separator: "-").first.map(String.init) ?? raw
        if let b = keys.first(where: { $0.lowercased() == base }) { return b }
        if let pref = keys.first(where: { raw.hasPrefix($0.lowercased() + "-") }) { return pref }
        return nil
    }

    func lastLang() -> String? { savedLastLid() ?? localeLang() }

    func codeFor(pack: PackInfo, lang: String) -> String {
        if let exact = pack.langs.first(where: { $0.code.caseInsensitiveCompare(lang) == .orderedSame }) { return exact.code }
        if let pref = pack.langs.first(where: { $0.code.lowercased().hasPrefix(lang.lowercased() + "-") }) { return pref.code }
        return lang
    }

    // MARK: Toasts & status helpers
    func showToast(_ text: String, _ kind: ToastKind = .info, _ ms: Double = 3600) {
        toastWork?.cancel()
        toast = ToastInfo(text: text, kind: kind)
        let work = DispatchWorkItem { [weak self] in
            if self?.toast?.text == text { self?.toast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000.0, execute: work)
    }

    func automationSetFoot(_ s: String) { footText = s }

    func dismissToast() {
        toastWork?.cancel()
        toast = nil
    }

    // MARK: Engine events → transcript
    func applyEvents(_ events: [EngineEvent], reset: Bool = false) {
        if reset {
            if !paras.isEmpty { paras[paras.count - 1] = [] }
            openW = []
            tail = []
        }
        var committed = reset
        var partial = false
        for e in events {
            switch e.type {
            case "commit":
                if paras.isEmpty { paras = [[]] }
                paras[paras.count - 1].append(contentsOf: e.words ?? [])
                openW = []
                tail = []
                committed = true
            case "replace":
                if paras.isEmpty { paras = [[]] }
                paras[paras.count - 1] = e.words ?? []
                openW = []
                tail = []
                committed = true
            case "partial":
                openW = e.open ?? []
                tail = e.tail ?? []
                partial = true
            default:
                break
            }
        }
        if committed || partial {
            transcriptRev &+= 1
            if committed { updateStats() }
        }
    }

    // MARK: Show language ID
    func showLid(_ r: LidResult, sec: Double, minP: Float) {
        lastLid = LidDisplay(lang: r.lang, p: r.p, top: r.top, sec: sec, minP: minP, sure: r.p >= minP && r.lang != "other")
    }

    // MARK: Recording — start
    func toggleRecord() {
        if recording { stopRecording(); return }
        if starting { cancelStart(); return }
        guard booted else { return }
        if busy || finishing {
            showToast("One moment — still finishing the last transcription.", .info, 2600)
            return
        }
        startRecording()
    }

    /// Tapping the orb again while the model loads or the permission prompt is up backs out cleanly.
    func cancelStart() {
        guard starting else { return }
        startSeq += 1
        starting = false
        orbState = .idle
        orbText = "Tap the orb and start talking"
        engineText = "Engine ready"
        footText = "Microphone cancelled. Ready when you are."
        if !hasContent() && recAudio.isEmpty && (take?.audio.isEmpty ?? true) {
            resetTranscript()
            orbState = .idle
            orbText = "Tap the orb and start talking"
            engineText = "Engine ready"
            footText = "Microphone cancelled. Ready when you are."
        }
    }

    func startRecording() {
        guard booted, !recording, !starting, !busy, !finishing else { return }
        starting = true
        startSeq += 1
        let seq = startSeq
        let isAuto = auto
        let startLang = isAuto ? (lastLang() ?? "en") : (selection.lang ?? "en")
        let packId = isAuto ? (registry.lid[startLang] ?? "en-ru-uk") : (selection.pack ?? "en-ru-uk")
        guard let pack = registry.models.first(where: { $0.id == packId }) else { starting = false; return }
        orbState = .loading
        orbText = isAuto ? "Warming up your voice engine…" : "Warming up \(langLabel(startLang))…"
        if !loadedPacks.contains(pack.id) { footText = "Loading the \(pack.name) model — bundled right inside the app." }
        pausePlayer()
        let t0 = CFAbsoluteTimeGetCurrent()
        engine.queue.async {
            let err = self.engine.loadPack(id: pack.id, file: pack.file, modelsDir: self.modelsDir)
            let loadSec = CFAbsoluteTimeGetCurrent() - t0
            DispatchQueue.main.async {
                if self.startSeq != seq { return } // cancelled while loading
                if let err {
                    self.starting = false
                    self.orbState = .error
                    self.orbText = "Couldn’t load the language model"
                    self.engineText = "Couldn’t load \(pack.name)"
                    self.footText = err
                    self.showToast("The model didn’t load: \(err)", .error, 5200)
                    return
                }
                self.loadedPacks.insert(pack.id)
                self.engineText = String(format: "Loaded “%@” in %.1fs", pack.name, loadSec)
                self.prepareTranscriptForRecording()
                self.beginCapture(seq: seq, pack: pack, lang: startLang, isAuto: isAuto)
            }
        }
    }

    private func prepareTranscriptForRecording() {
        if edited != nil { materializeEdited() }
        if paras.isEmpty { paras = [[]] }
        if !(paras.last?.isEmpty ?? true) { paras.append([]) }
        let pi = paras.count - 1
        recAudio = []
        paraSamples[pi] = nil
        paraDur[pi] = nil
        hidePlayer()
        sourceLang = nil
        sourceProb = nil
        currentLang = nil
        lastLid = nil
        lastDuration = 0
        fileMode = false
        fileURL = nil
        mediaName = "Microphone take"
        lastTitle = "Microphone take"
        historyId = nil
        recElapsed = 0
        timeMeta = "00:00"
        take = Take(lang: selection.lang ?? "en", packId: "", paraIndex: pi)
        transcriptRev &+= 1
        updateStats()
    }

    private func beginCapture(seq: Int, pack: PackInfo, lang: String, isAuto: Bool) {
        orbText = "Opening the microphone…"
        if MicCapture.simulatePath != nil {
            // A simulated microphone needs no permission prompt.
            afterMicPermission(ok: true, seq: seq, pack: pack, lang: lang, isAuto: isAuto)
            return
        }
        Task {
            let ok = await MicCapture.requestAccess()
            DispatchQueue.main.async { self.afterMicPermission(ok: ok, seq: seq, pack: pack, lang: lang, isAuto: isAuto) }
        }
    }

    private func afterMicPermission(ok: Bool, seq: Int, pack: PackInfo, lang: String, isAuto: Bool) {
        guard startSeq == seq, starting, let take else { return }
        guard ok else {
            starting = false
            orbState = .error
            orbText = "Microphone access is blocked"
            engineText = "Engine ready — waiting for a microphone"
            footText = "Allow microphone access in System Settings › Privacy & Security › Microphone, then try again."
            showToast("Lingolex can’t use the microphone. Enable it in System Settings › Privacy & Security › Microphone.", .error, 6000)
            return
        }
        take.lang = lang
        take.packId = pack.id
        mic.onChunk = { [weak self] chunk in
            DispatchQueue.main.async { self?.onMicChunk(chunk) }
        }
        engine.queue.async {
            let err = self.engine.beginLive(packId: pack.id, lang: self.codeFor(pack: pack, lang: lang))
            if let err { DispatchQueue.main.async { self.showToast("Recognition didn’t start: \(err)", .error, 5000) } }
        }
        do {
            try mic.start()
        } catch {
            starting = false
            mic.onChunk = nil
            orbState = .error
            orbText = "Microphone unavailable"
            engineText = "Engine ready — waiting for a microphone"
            footText = "Microphone unavailable. Open an audio file instead if you like."
            showToast("Couldn’t start the microphone: \(error.localizedDescription)", .error, 5600)
            return
        }
        starting = false
        recording = true
        currentLang = lang
        recStart = Date()
        recElapsed = 0
        timeMeta = "00:00"
        recTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tickRecTimer() }
        RunLoop.main.add(timer, forMode: .common)
        recTimer = timer
        orbState = .recording
        orbText = isAuto ? "Listening in \(langLabel(lang)) — speak naturally" : "Listening in \(langLabel(lang))"
        engineText = "Listening in \(langLabel(lang))"
        footText = "Recording — pauses are fine, I’ll keep listening."
        showToast("Listening… tap the orb again when you’re done.", .info, 2600)
    }

    private func tickRecTimer() {
        guard recording, let t0 = recStart else { return }
        recElapsed = Date().timeIntervalSince(t0)
        timeMeta = fmtClock(recElapsed)
    }

    // MARK: Recording — chunks
    private func onMicChunk(_ chunk: [Float]) {
        guard recording, let take else { return }
        var sum: Double = 0
        for v in chunk { sum += Double(v) * Double(v) }
        level.push(rms: sqrt(sum / Double(max(1, chunk.count))))
        take.audio.append(contentsOf: chunk)
        let g = activeGen
        engine.queue.async {
            let ev = self.engine.pushLive(chunk)
            if !ev.isEmpty {
                DispatchQueue.main.async {
                    if g == self.activeGen && self.take === take && !take.done && !take.cleared { self.applyEvents(ev) }
                }
            }
        }
        if auto { autoStep(take) }
    }

    // MARK: Auto language detection while speaking
    private func autoStep(_ take: Take) {
        guard !take.busy, !take.done, recording, self.take === take else { return }
        let sec: Double, minP: Float
        if take.step < LID_AT.count {
            (sec, minP) = LID_AT[take.step]
        } else {
            sec = 20 + Double(take.step - LID_AT.count + 1) * 10
            minP = 0.6
        }
        if Double(take.audio.count) < sec * 16000 { return }
        take.busy = true
        let audio = take.audio
        engine.queue.async {
            let sp = speechOnly(audio)
            var r: LidResult?
            if Double(sp.count) >= sec * 16000 { r = self.engine.detect(Array(sp.prefix(Int(sec * 16000)))) }
            DispatchQueue.main.async { self.onLiveVerdict(take: take, r: r, sec: sec, minP: minP) }
        }
    }

    private func onLiveVerdict(take: Take, r: LidResult?, sec: Double, minP: Float) {
        take.busy = false
        guard let r else { return } // not enough speech yet — the same check runs again on the next chunk
        guard recording, self.take === take, !take.done, !take.cleared else { return }
        take.step += 1
        showLid(r, sec: sec, minP: minP)
        let sure = r.p >= minP && r.lang != "other"
        guard sure else { return }
        if registry.lid[r.lang] == nil {
            take.unsupported = r.lang
            orbText = "Listening in \(langLabel(take.lang)) — this sounds like \(langLabel(r.lang)), which has no bundled model"
            return
        }
        if r.lang == take.lang {
            take.confirmed = true
            take.p = r.p
            saveLastLid(r.lang)
            sourceProb = r.p
            orbText = "Listening in \(langLabel(r.lang)) · \(Int((r.p * 100).rounded()))% sure — speak naturally"
            engineText = "Listening in \(langLabel(r.lang))"
            return
        }
        if take.confirmed && r.p < 0.8 { return } // a confirmed language only moves on a clearly surer answer
        saveLastLid(r.lang)
        take.confirmed = true
        switchTake(take, to: r.lang, p: r.p, sure: true, finish: false)
    }

    /// Switches the take to another language and replays everything heard so far.
    private func switchTake(_ take: Take, to lang: String, p: Float?, sure: Bool, finish: Bool,
                            explicitPack: PackInfo? = nil, manual: Bool = false) {
        let packId = explicitPack?.id ?? registry.lid[lang]
        guard let packId, let pack = registry.models.first(where: { $0.id == packId }) else { return }
        let liveNow = recording && self.take === take && !take.done
        activeGen += 1
        let g = activeGen
        let finishNow = finish || !liveNow
        if liveNow {
            orbText = "Switching to \(langLabel(lang))" + (loadedPacks.contains(packId) ? "…" : " — loading model…")
            engineText = loadedPacks.contains(packId) ? "Switching to \(langLabel(lang))…" : "Loading \(pack.name)…"
        } else {
            orbState = .processing
            orbText = "Writing it down in \(langLabel(lang))…"
            footText = "Re-listening to your take in \(langLabel(lang))…"
        }
        let audio = take.audio
        engine.queue.async {
            var err = self.engine.loadPack(id: pack.id, file: pack.file, modelsDir: self.modelsDir)
            var ev: [EngineEvent] = []
            if err == nil {
                let res = self.engine.replayLive(packId: pack.id, lang: self.codeFor(pack: pack, lang: lang), audio: audio, finish: finishNow)
                err = res.error
                ev = res.events
            }
            DispatchQueue.main.async {
                if err == nil { self.loadedPacks.insert(pack.id) }
                guard g == self.activeGen else { return }
                if let err {
                    self.showToast("Couldn’t switch to \(self.langLabel(lang)): \(err)", .error, 5200)
                    if liveNow {
                        self.orbState = .recording
                        self.orbText = "Listening in \(self.langLabel(take.lang))"
                        self.engineText = "Listening in \(self.langLabel(take.lang))"
                    } else {
                        self.footText = "The language model didn’t load — keeping \(self.langLabel(take.lang))."
                        self.finishStopStatus(take)
                    }
                    return
                }
                take.lang = lang
                take.packId = pack.id
                if manual { take.p = nil } else if let p { take.p = p }
                if liveNow {
                    self.currentLang = lang
                    self.sourceProb = manual ? nil : take.p
                    self.orbState = .recording
                    if manual {
                        self.orbText = "Listening in \(self.langLabel(lang))"
                        self.engineText = "Listening in \(self.langLabel(lang))"
                    } else {
                        let pct = Int(((take.p ?? 0) * 100).rounded())
                        self.orbText = "Listening in \(self.langLabel(lang)) · \(sure ? "detected" : "best guess"), \(pct)%"
                        self.engineText = "Listening in \(self.langLabel(lang))"
                    }
                    self.applyEvents(ev, reset: true)
                } else {
                    self.sourceLang = lang
                    self.sourceProb = manual ? nil : take.p
                    self.applyEvents(ev, reset: true)
                    self.finishStopStatus(take)
                }
            }
        }
    }

    // MARK: Recording — stop
    func stopRecording(pendingFile: URL? = nil) {
        guard recording, let take else { return }
        recording = false
        take.done = true
        finishing = true
        pendingFileAfterStop = pendingFile
        mic.stop()
        mic.onChunk = nil
        level.reset()
        recTimer?.invalidate()
        recTimer = nil
        let dur = Double(take.audio.count) / 16000.0
        if let t0 = recStart { recElapsed = Date().timeIntervalSince(t0) }
        lastDuration = dur
        timeMeta = fmtClock(dur)
        recAudio = take.audio
        if !take.audio.isEmpty {
            paraSamples[take.paraIndex] = take.audio
            paraDur[take.paraIndex] = dur
            hasAudio = true
            playerTitle = "Microphone take · \(fmtTime(dur))"
            preparePlayerFor(para: take.paraIndex)
        }
        orbState = .processing
        orbText = take.audio.isEmpty ? "Wrapping up…" : "Finishing your transcript…"
        engineText = "Finishing…"
        let g = activeGen
        let isAuto = auto
        let audio = take.audio
        engine.queue.async {
            let ev = self.engine.finishLive()
            var r: LidResult?
            var sec = 0.0
            if isAuto && !take.confirmed && !audio.isEmpty {
                let sp = speechOnly(audio)
                sec = Double(sp.count) / 16000.0
                if sec >= 0.5 && sec <= 30 { r = self.engine.detect(sp) }
            }
            DispatchQueue.main.async {
                if g == self.activeGen { self.applyEvents(ev) }
                if !take.cleared { self.finishStopFlow(take: take, verdict: r, speechSec: sec) }
            }
        }
    }

    /// One last tinylid look at all the speech in the take (0.5–30 s) when no check confirmed it yet.
    private func finishStopFlow(take: Take, verdict r: LidResult?, speechSec sec: Double) {
        if take.cleared { return }
        guard self.take === take else { return }
        guard let r else { finishStopStatus(take); return }
        showLid(r, sec: sec, minP: 0.6)
        take.p = r.p
        let sure = r.p >= 0.6 && r.lang != "other"
        if sure {
            if registry.lid[r.lang] == nil {
                take.unsupported = r.lang
            } else {
                saveLastLid(r.lang)
                if r.lang != take.lang {
                    switchTake(take, to: r.lang, p: r.p, sure: true, finish: true)
                    return
                }
                take.confirmed = true
            }
        } else if let t = r.top.first(where: { registry.lid[$0.lang] != nil && $0.p >= 0.1 }), t.p >= LID_MOVE, t.lang != take.lang {
            take.p = t.p
            switchTake(take, to: t.lang, p: t.p, sure: false, finish: true)
            return
        }
        finishStopStatus(take)
    }

    private func finishStopStatus(_ take: Take) {
        guard self.take === take, !recording, !take.cleared else { return }
        finishing = false
        sourceLang = take.lang
        sourceProb = take.p
        if lastDuration <= 0 { lastDuration = Double(recAudio.count) / 16000 }
        updateStats()
        let words = statWords
        if words > 0 {
            var foot = "Done — \(words) \(words == 1 ? "word" : "words") in \(langLabel(take.lang))"
            if let p = take.p, auto { foot += " (\(Int((p * 100).rounded()))% sure)" }
            foot += " · \(fmtTime(lastDuration))"
            if let u = take.unsupported, u != take.lang { foot += " · sounded like \(langLabel(u)) — no bundled model for it" }
            footText = foot
            engineText = "Ready · \(langLabel(take.lang))"
            orbState = .idle
            orbText = "Done — click any word to replay it from there"
        } else {
            footText = "No words came through. Try again a little closer to the mic, or open an audio file."
            engineText = "Engine ready"
            orbState = .idle
            orbText = "Nothing captured — tap the orb to try again"
        }
        scheduleHistorySave()
        let pending = pendingFileAfterStop
        pendingFileAfterStop = nil
        if let pending { transcribeFileNow(url: pending) }
    }

    // MARK: Transcript commands
    func clearTranscript() {
        guard !busy, !starting else { return }
        let wasRec = recording
        if wasRec, let take {
            take.cleared = true
            take.done = true
            recording = false
            take.cleared = true
            mic.stop()
            mic.onChunk = nil
            level.reset()
            recTimer?.invalidate()
            recTimer = nil
            activeGen += 1
            let g = activeGen
            engine.queue.async {
                self.engine.cancelLive()
                DispatchQueue.main.async { _ = g }
            }
            recAudio = []
        }
        activeGen += 1
        finishing = false
        pendingFileAfterStop = nil
        cancelHistoryWork()
        if !wasRec { saveHistoryBeforeChange() }
        resetTranscript()
        if booted {
            orbState = .idle
            orbText = "Tap the orb and start talking"
            engineText = "Engine ready · models load on first use"
        }
        footText = "Cleared. Ready when you are."
        showToast("Transcript cleared.", .info, 2200)
    }

    func resetTranscript() {
        cancelHistoryWork()
        paras = [[]]
        openW = []
        tail = []
        edited = nil
        editing = false
        fileMode = false
        fileURL = nil
        mediaName = ""
        recAudio = []
        paraSamples.removeAll()
        paraDur.removeAll()
        hasAudio = false
        lastLid = nil
        currentLang = nil
        sourceLang = nil
        sourceProb = nil
        lastDuration = 0
        timeMeta = "00:00"
        recElapsed = 0
        historyId = nil
        lastTitle = "New transcript"
        take = nil
        finishing = false
        pendingFileAfterStop = nil
        hidePlayer()
        transcriptRev &+= 1
        updateStats()
    }

    func enterEdit() {
        guard !recording, !busy, !starting, !finishing, !editing, hasContent() else { return }
        pausePlayer()
        editing = true
        edited = plainText().trimmingCharacters(in: .whitespacesAndNewlines)
        transcriptRev &+= 1
        updateStats()
        footText = "Editing — your changes are kept when you finish."
    }

    func editedDidChange(_ text: String) {
        guard editing else { return }
        edited = text
        updateStats()
    }

    func exitEdit() {
        guard editing else { return }
        let clean = normalizeEdited(edited ?? "")
        edited = clean
        editing = false
        transcriptRev &+= 1
        updateStats()
        if clean.isEmpty {
            footText = "Transcript cleared — start a new take whenever you like."
            if let id = historyId {
                history.removeAll { $0.id == id }
                persistHistory()
                historyId = nil
            }
        } else {
            footText = "Edits saved."
            scheduleHistorySave()
        }
    }

    private func normalizeEdited(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\u{00a0}", with: " ").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        t = t.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?m)[ \\t]+$", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        return t
    }

    /// Turns hand-edited text back into paragraphs so a new take can be appended after it.
    private func materializeEdited() {
        guard let ed = edited else { return }
        let text = ed.trimmingCharacters(in: .whitespacesAndNewlines)
        edited = nil
        paraSamples.removeAll()
        paraDur.removeAll()
        hasAudio = false
        hidePlayer()
        if text.isEmpty {
            paras = [[]]
        } else {
            var parts: [String] = [""]
            for line in text.components(separatedBy: "\n") {
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    if let last = parts.last, !last.isEmpty { parts.append("") }
                } else {
                    parts[parts.count - 1] = parts[parts.count - 1].isEmpty ? line : parts[parts.count - 1] + "\n" + line
                }
            }
            let clean = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            paras = clean.isEmpty ? [[]] : clean.map { [Word(text: $0, plain: true)] }
        }
        transcriptRev &+= 1
    }

    // MARK: File transcription
    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.title = "Open an audio file"
        panel.prompt = "Transcribe"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio, .movie]
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] resp in
            if resp == .OK, let url = panel.url { self?.handleFileURL(url) }
        }
        if let win = NSApp.keyWindow ?? NSApp.mainWindow { panel.beginSheetModal(for: win, completionHandler: handler) }
        else { panel.begin(completionHandler: handler) }
    }

    func handleFileURL(_ url: URL) {
        guard booted else { showToast("The engine is still waking up — try again in a moment.", .info); return }
        if recording { stopRecording(pendingFile: url); return }
        if starting { showToast("One moment — still starting the microphone.", .info, 2600); return }
        if busy || finishing { showToast("Already working on something — one moment.", .info, 2600); return }
        transcribeFileNow(url: url)
    }

    func transcribeFileNow(url: URL) {
        guard booted, !busy, !starting, !recording, !finishing else { return }
        cancelHistoryWork()
        saveHistoryBeforeChange()
        resetTranscript()
        let name = url.lastPathComponent
        fileMode = true
        fileURL = url
        mediaName = name
        lastTitle = name
        busy = true
        fileProgress = 0
        orbState = .processing
        orbText = "Decoding your audio…"
        engineText = "Decoding your audio…"
        footText = "Decoding and converting to 16 kHz mono…"
        let isAuto = auto
        let selLang = selection.lang
        let selPack = selection.pack
        DispatchQueue.global(qos: .userInitiated).async {
            let samples: [Float]
            do { samples = try decodeFileTo16k(url: url) } catch {
                DispatchQueue.main.async { self.fileFailed(name: name, message: "Couldn’t decode “\(name)”. Try WAV, M4A, MP3, AIFF, FLAC or CAF.") }
                return
            }
            DispatchQueue.main.async {
                guard self.busy else { return }
                self.lastDuration = Double(samples.count) / 16000.0
                self.timeMeta = fmtClock(self.lastDuration)
                self.paraSamples[0] = samples
                self.paraDur[0] = self.lastDuration
                self.hasAudio = true
                self.playerTitle = name
                self.preparePlayerFor(para: 0)
                self.runFileEngine(samples: samples, isAuto: isAuto, selLang: selLang, selPack: selPack, name: name)
            }
        }
    }

    private func runFileEngine(samples: [Float], isAuto: Bool, selLang: String?, selPack: String?, name: String) {
        let registry = self.registry
        engine.queue.async {
            var L: String
            var packId: String
            var prob: Float?
            var lidShown: (r: LidResult, sec: Double, minP: Float)?
            var note = ""
            if isAuto {
                let sp = speechOnly(samples)
                let spSec = Double(sp.count) / 16000.0
                var checks: [(Double, Float)] = []
                if spSec >= 0.5 { checks.append((min(30, spSec), 0.6)) }
                checks.append(contentsOf: LID_AT.reversed())
                var last: LidResult?
                var first: LidResult?
                for (sec, minP) in checks where sec >= 0.5 {
                    let slice = Array(sp.prefix(Int(sec * 16000)))
                    guard let r = self.engine.detect(slice) else { continue }
                    last = r
                    if first == nil { first = r }
                    lidShown = (r, sec, minP)
                    if r.p >= minP && r.lang != "other" { break }
                }
                if let r = last, r.p >= 0.6, r.lang != "other", let mid = registry.lid[r.lang] {
                    L = r.lang; packId = mid; prob = r.p
                    note = "Detected \(Lingolex.langLabel(L, registry: registry)) · \(Int((r.p * 100).rounded()))% sure"
                } else if let t = first?.top.first(where: { registry.lid[$0.lang] != nil && $0.p >= 0.1 }), t.p >= LID_MOVE || (self.savedLastLid() == nil && t.p >= 0.1) {
                    L = t.lang; packId = registry.lid[t.lang] ?? "en-ru-uk"; prob = t.p
                    note = "Not certain — going with \(Lingolex.langLabel(L, registry: registry)) · \(Int((t.p * 100).rounded()))%"
                } else {
                    L = self.lastLang() ?? "en"; packId = registry.lid[L] ?? "en-ru-uk"; prob = nil
                    if let r = last, r.p >= 0.6, r.lang != "other", registry.lid[r.lang] == nil {
                        note = "Heard \(Lingolex.langLabel(r.lang, registry: registry)); no bundled model for it — using \(Lingolex.langLabel(L, registry: registry))"
                    } else {
                        note = "Not certain — using \(Lingolex.langLabel(L, registry: registry))"
                    }
                }
                if registry.models.first(where: { $0.id == packId }) == nil { L = "en"; packId = "en-ru-uk" }
            } else {
                L = selLang ?? "en"; packId = selPack ?? "en-ru-uk"; prob = nil
            }
            guard let pack = registry.models.first(where: { $0.id == packId }) else {
                DispatchQueue.main.async { self.fileFailed(name: name, message: "No speech model is available for that language.") }
                return
            }
            let code = self.codeFor(pack: pack, lang: L)
            DispatchQueue.main.async {
                guard self.busy else { return }
                self.currentLang = L
                self.sourceLang = L
                self.sourceProb = prob
                if let ls = lidShown { self.showLid(ls.r, sec: ls.sec, minP: ls.minP) }
                self.orbText = "Transcribing in \(self.langLabel(L))…"
                self.engineText = note.isEmpty ? "Transcribing in \(self.langLabel(L))…" : note
                self.footText = "Transcribing in \(self.langLabel(L)) — this runs entirely on your Mac."
            }
            let loadStart = CFAbsoluteTimeGetCurrent()
            var err = self.engine.loadPack(id: pack.id, file: pack.file, modelsDir: self.modelsDir)
            _ = loadStart
            var outcome = FileOutcome()
            if err == nil {
                outcome = self.engine.transcribeFile(packId: pack.id, lang: code, x: samples, progress: { p in
                    let d = Double(p)
                    DispatchQueue.main.async {
                        guard self.busy, self.fileProgress != nil else { return }
                        self.fileProgress = d
                        self.orbState = .processing
                        self.orbText = "Transcribing… \(Int((d * 100).rounded()))%"
                        self.engineText = "Transcribing… \(Int((d * 100).rounded()))%"
                    }
                }, cancelled: { false })
                err = outcome.error
            }
            DispatchQueue.main.async {
                if let err { self.fileFailed(name: name, message: err) }
                else {
                    self.loadedPacks.insert(pack.id)
                    self.finishFile(pack: pack, L: L, prob: prob, outcome: outcome, isAuto: isAuto)
                }
            }
        }
    }

    private func finishFile(pack: PackInfo, L: String, prob: Float?, outcome: FileOutcome, isAuto: Bool) {
        guard busy else { return }
        busy = false
        fileProgress = nil
        paras = [outcome.words]
        openW = []
        tail = []
        edited = nil
        currentLang = L
        sourceLang = outcome.lang ?? L
        sourceProb = isAuto ? prob : nil
        playerTitle = fileMode ? mediaName : playerTitle
        preparePlayerFor(para: 0)
        transcriptRev &+= 1
        updateStats()
        let rtf = outcome.rtf > 0 ? outcome.rtf : 0
        let words = statWords
        let label = langLabel(sourceLang)
        let rtfText = String(format: "%.1f", rtf)
        if words > 0 {
            engineText = "Transcribed “\(mediaName)”" + (rtf > 0 ? " in \(rtfText)× real time" : "")
            orbState = .idle
            orbText = "Done — \(words) \(words == 1 ? "word" : "words"), ready to edit or save"
            footText = "Done — \(words) \(words == 1 ? "word" : "words") in \(label)" + (rtf > 0 ? " · \(rtfText)× faster than real time" : "") + " · click a word to play from it"
            showToast("“\(mediaName)” is ready — \(words) \(words == 1 ? "word" : "words") in \(label).", .info, 3600)
        } else {
            engineText = "Finished — no speech found"
            orbState = .idle
            orbText = "No speech found in that file"
            footText = "No speech was detected in that file. Try another take or pick the language by hand."
            showToast("No speech was detected in that file.", .info, 3600)
        }
        scheduleHistorySave()
    }

    private func fileFailed(name: String, message: String) {
        busy = false
        fileProgress = nil
        orbState = .idle
        orbText = "Couldn’t transcribe that file — try another format"
        engineText = "Engine ready — that file could not be decoded"
        footText = "Couldn’t decode that file. Try WAV, M4A, MP3, AIFF, FLAC or CAF."
        showToast("Couldn’t transcribe “\(name)”: \(message)", .error, 6000)
        if !hasContent() {
            lastTitle = "New transcript"
            transcriptRev &+= 1
            hidePlayer()
            paraSamples.removeAll()
            paraDur.removeAll()
            hasAudio = false
            lastDuration = 0
            timeMeta = "00:00"
            sourceLang = nil
            currentLang = nil
            sourceProb = nil
            lastLid = nil
        }
    }

    // MARK: Language selection
    func chooseAuto() {
        selection = Selection(mode: "auto", pack: nil, lang: nil)
        saveSelection()
        langModalOpen = false
        applySelectionChange()
    }

    func chooseManual(pack: PackInfo, lang: LangInfo) {
        guard registry.models.contains(where: { $0.id == pack.id }), pack.langs.contains(lang) else { return }
        selection = Selection(mode: "manual", pack: pack.id, lang: lang.code)
        saveSelection()
        langModalOpen = false
        applySelectionChange()
    }

    private func applySelectionChange() {
        if recording, let take {
            if !auto, let p = selection.pack, let l = selection.lang, let pack = registry.models.first(where: { $0.id == p }) {
                take.confirmed = true
                take.step = LID_AT.count
                switchTake(take, to: l, p: nil, sure: true, finish: false, explicitPack: pack, manual: true)
            } else {
                take.confirmed = false
                take.step = 0
                take.busy = false
                currentLang = take.lang
                autoStep(take)
            }
        }
    }

    // MARK: History
    private func cancelHistoryWork() {
        historyWork?.cancel()
        historyWork = nil
    }

    func saveHistoryBeforeChange() {
        guard hasContent() else { return }
        let wasEditing = editing
        editing = false
        saveHistoryNow()
        editing = wasEditing
    }

    func scheduleHistorySave() {
        historyWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveHistoryNow() }
        historyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    func saveHistoryNow() {
        cancelHistoryWork()
        let doc = currentDoc()
        guard doc.hasContent() else { return }
        let st = doc.stats()
        let item = HistoryItem(
            id: historyId ?? UUID().uuidString,
            title: lastTitle,
            lang: sourceLang ?? currentLang,
            prob: (auto && sourceProb != nil) ? Double(sourceProb!) : nil,
            duration: lastDuration,
            words: st.words,
            chars: st.chars,
            source: fileMode ? "file" : "mic",
            date: Date(),
            paras: paras,
            hasEdited: edited != nil,
            editedText: edited
        )
        history.removeAll { $0.id == item.id }
        history.insert(item, at: 0)
        if history.count > 24 { history.removeLast(history.count - 24) }
        historyId = item.id
        persistHistory()
    }

    private func persistHistory() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(history) {
            try? data.write(to: appSupportURL.appendingPathComponent("history.json"), options: .atomic)
        }
    }

    func removeHistoryEntry(_ id: String) {
        history.removeAll { $0.id == id }
        if historyId == id { historyId = nil }
        persistHistory()
    }

    func clearHistory() {
        history.removeAll()
        historyId = nil
        persistHistory()
    }

    func openHistoryEntry(_ item: HistoryItem) {
        guard !busy, !starting, !recording, !finishing else {
            showToast("Finish the current take first.", .info, 2400)
            return
        }
        cancelHistoryWork()
        if historyId != item.id { saveHistoryBeforeChange() }
        resetTranscript()
        historyId = item.id
        lastTitle = item.title
        sourceLang = item.lang
        sourceProb = item.prob.map { Float($0) }
        currentLang = item.lang
        lastDuration = item.duration
        timeMeta = fmtClock(item.duration)
        fileMode = item.source == "file"
        paras = item.paras.isEmpty ? [[]] : item.paras
        edited = item.hasEdited ? (item.editedText ?? "") : nil
        editing = false
        transcriptRev &+= 1
        updateStats()
        orbState = .idle
        orbText = "Restored from your library — tap the orb to keep going"
        engineText = "Engine ready"
        footText = "Restored “\(item.title)” — audio isn’t kept in the library."
        historyOpen = false
    }

    // MARK: Playback
    func preparePlayerFor(para: Int) {
        player?.stop()
        player = nil
        playerPara = nil
        playerTimer?.invalidate()
        playerTimer = nil
        playing = false
        nowRef = nil
        guard let samples = paraSamples[para], !samples.isEmpty else {
            playerVisible = false
            return
        }
        do {
            let p = try AVAudioPlayer(data: wavData(samples))
            p.delegate = self
            p.prepareToPlay()
            player = p
            playerPara = para
            playerDuration = Double(samples.count) / 16000.0
            playerTime = 0
            playerVisible = true
            if playerTitle.isEmpty { playerTitle = fileMode ? mediaName : "Microphone take" }
        } catch {
            playerVisible = false
        }
    }

    func pausePlayer() {
        guard let p = player, p.isPlaying else { return }
        p.pause()
        playing = false
        playerTimer?.invalidate()
        playerTimer = nil
    }

    func hidePlayer() {
        playerTimer?.invalidate()
        playerTimer = nil
        player?.stop()
        player?.delegate = nil
        player = nil
        playerPara = nil
        playing = false
        playerVisible = false
        playerTitle = "Audio"
        playerDuration = 0
        playerTime = 0
        nowRef = nil
    }

    func togglePlay() {
        guard let p = player else { return }
        if p.isPlaying {
            pausePlayer()
        } else {
            if p.currentTime >= p.duration - 0.03 { p.currentTime = 0 }
            if p.play() {
                playing = true
                startPlayerTimer()
            } else {
                showToast("Couldn’t play the audio.", .error)
            }
        }
    }

    private func startPlayerTimer() {
        playerTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tickPlayer() }
        RunLoop.main.add(t, forMode: .common)
        playerTimer = t
    }

    private func tickPlayer() {
        guard let p = player else { return }
        playerTime = p.currentTime
        updateNowRef()
    }

    private func updateNowRef() {
        guard let p = player, let pi = playerPara, pi < paras.count, paraSamples[pi] != nil else {
            if nowRef != nil { nowRef = nil }
            return
        }
        let t = p.currentTime + 0.02
        var cur: WordRef?
        for (i, w) in paras[pi].enumerated() where !w.isBreak && w.plain != true {
            if let s = w.start, s <= t { cur = WordRef(para: pi, word: i) }
        }
        if cur != nowRef { nowRef = cur }
    }

    func clickWord(para: Int, word: Int) {
        guard !recording, !editing, !busy, paraSamples[para] != nil, para < paras.count, word < paras[para].count,
              let start = paras[para][word].start else { return }
        if player == nil || playerPara != para {
            if fileMode && para == 0 {
                playerTitle = mediaName.isEmpty ? "Audio" : mediaName
            } else {
                playerTitle = "Microphone take · \(fmtTime(paraDur[para] ?? 0))"
            }
            preparePlayerFor(para: para)
        }
        guard let p = player else { return }
        p.currentTime = max(0, start - 0.02)
        playerTime = p.currentTime
        updateNowRef()
        if p.play() {
            playing = true
            startPlayerTimer()
        } else {
            showToast("Couldn’t play the audio.", .error)
        }
    }

    func seekPlayer(toFraction frac: Double) {
        guard let p = player, playerDuration > 0 else { return }
        let f = max(0, min(1, frac))
        p.currentTime = f * playerDuration
        playerTime = p.currentTime
        updateNowRef()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            guard self.player === player else { return }
            self.playing = false
            self.playerTimer?.invalidate()
            self.playerTimer = nil
            self.playerTime = 0
            self.nowRef = nil
            player.currentTime = 0
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        DispatchQueue.main.async {
            self.playing = false
            self.showToast("Playback error: \(error?.localizedDescription ?? "unknown")", .error)
        }
    }

    // MARK: Saving
    func exportTranscript(format: String) {
        let doc = currentDoc()
        guard doc.hasContent() else {
            showToast("There’s nothing to save yet — record something or open an audio file first.", .info)
            return
        }
        pausePlayer()
        let built = doc.build(format: format)
        let name = "lingolex-\(stamp()).\(built.ext)"
        presentSavePanel(name: name, data: Data(built.content.utf8)) { [weak self] ok in
            guard ok else { return }
            self?.footText = "Saved \(name) to your computer."
            self?.showToast("Saved \(name)", .info, 3200)
        }
    }

    func saveWavFile() {
        guard !recAudio.isEmpty else { return }
        pausePlayer()
        let name = "lingolex-recording-\(stamp()).wav"
        presentSavePanel(name: name, data: wavData(recAudio)) { [weak self] ok in
            guard ok else { return }
            self?.footText = "Saved \(name) to your computer."
            self?.showToast("Saved \(name)", .info, 3200)
        }
    }

    func copyTranscript() {
        let text = plainText().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("Transcript copied to the clipboard.", .info, 2800)
        footText = "Copied \(statWords) \(statWords == 1 ? "word" : "words") to the clipboard."
    }

    private func presentSavePanel(name: String, data: Data, completion: @escaping (Bool) -> Void) {
        // Test hook: write straight into a directory instead of showing the save panel.
        if let dir = ProcessInfo.processInfo.environment["LINGOLEX_EXPORT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
            do {
                try data.write(to: url, options: .atomic)
                completion(true)
            } catch {
                showToast("Couldn’t save the file: \(error.localizedDescription)", .error, 5200)
                completion(false)
            }
            return
        }
        let panel = NSSavePanel()
        panel.title = "Save transcript"
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let handler: (NSApplication.ModalResponse) -> Void = { resp in
            guard resp == .OK, let url = panel.url else { completion(false); return }
            do {
                try data.write(to: url, options: .atomic)
                completion(true)
            } catch {
                self.showToast("Couldn’t save the file: \(error.localizedDescription)", .error, 5200)
                completion(false)
            }
        }
        if let win = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: win, completionHandler: handler)
        } else {
            panel.begin(completionHandler: handler)
        }
    }

    // MARK: Lifecycle
    func persistOnQuit() {
        if hasContent() && !editing { saveHistoryNow() }
    }
}
