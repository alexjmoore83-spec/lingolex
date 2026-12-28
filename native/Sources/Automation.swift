import Foundation
import AppKit

/// Scripted test driver. Inactive unless the `LINGOLEX_SCRIPT` environment variable is set, e.g.
/// `LINGOLEX_SCRIPT="wait:1;rec;wait:6;rec;wait:3;dump:txt"`.
enum Automation {
    static func runIfNeeded(model: AppModel) {
        guard let script = ProcessInfo.processInfo.environment["LINGOLEX_SCRIPT"], !script.isEmpty else { return }
        let steps = script.split(separator: ";").map(String.init)
        var delay = 0.0
        for step in steps {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            let cmd = parts[0]
            let arg = parts.count > 1 ? parts[1] : ""
            if cmd == "wait" {
                delay += Double(arg) ?? 0.5
                continue
            }
            if cmd == "log" {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { FileHandle.standardError.write(Data("AUTO: \(arg)\n".utf8)) }
                delay += 0.05
                continue
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { perform(cmd, arg, model) }
            delay += 0.22
        }
    }

    private static func perform(_ cmd: String, _ arg: String, _ model: AppModel) {
        switch cmd {
        case "theme": model.toggleTheme()
        case "edit": if model.editing { model.exitEdit() } else { model.enterEdit() }
        case "type": model.editedDidChange((model.edited ?? "") + arg.replacingOccurrences(of: "\\n", with: "\n"))
        case "copy": model.copyTranscript()
        case "click":
            let p = arg.split(separator: ",").map { Int($0) ?? 0 }
            if p.count == 2 { model.clickWord(para: p[0], word: p[1]) }
        case "play": model.togglePlay()
        case "rec": model.toggleRecord()
        case "stop":
            if model.recording { model.stopRecording() }
        case "clearmic":
            // cancel a loading/permission-pending start
            if model.starting { model.cancelStart() }
        case "lang": model.langModalOpen = true
        case "langclose": model.langModalOpen = false
        case "auto": model.chooseAuto()
        case "pick":
            let p = arg.split(separator: ",").map(String.init)
            if p.count == 2, let pack = model.registry.models.first(where: { $0.id == p[0] }),
               let lang = pack.langs.first(where: { $0.code == p[1] }) {
                model.chooseManual(pack: pack, lang: lang)
            }
        case "history": model.historyOpen = true
        case "historyclose": model.historyOpen = false
        case "openhistory":
            if let i = Int(arg), i >= 0, i < model.history.count { model.openHistoryEntry(model.history[i]) }
        case "delhistory":
            if let i = Int(arg), i >= 0, i < model.history.count { model.removeHistoryEntry(model.history[i].id) }
        case "clearhistory": model.clearHistory()
        case "help": model.showHelp = true
        case "helpclose": model.showHelp = false
        case "toast": model.showToast(arg, .info, 8000)
        case "foot": model.automationSetFoot(arg)
        case "export": model.exportTranscript(format: arg)
        case "wav": model.saveWavFile()
        case "clear": model.clearTranscript()
        case "file": model.handleFileURL(URL(fileURLWithPath: arg))
        case "dump": dump(arg, model)
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }

    private static var dumpCount = 0

    private static func dump(_ format: String, _ model: AppModel) {
        dumpCount += 1
        let doc = model.currentDoc()
        var d: [String: Any] = [
            "words": model.statWords,
            "chars": model.statChars,
            "foot": model.footText,
            "engine": model.engineText,
            "orb": model.orbText,
            "lang": model.effectiveLang ?? "",
            "badge": model.langBadge,
            "mode": model.modeBadge,
            "title": model.lastTitle,
            "crumb": model.crumb,
            "editing": model.editing,
            "edited": model.edited ?? "",
            "hasContent": model.hasContent(),
            "history": model.history.count,
            "historyTitles": model.history.map { $0.title },
            "player": model.playerVisible,
            "playerTime": model.playerTime,
            "playerDuration": model.playerDuration,
            "playing": model.playing,
            "now": model.nowRef.map { "\($0.para):\($0.word)" } ?? "",
            "recording": model.recording,
            "busy": model.busy,
            "time": model.timeMeta,
            "theme": model.themeDark ? "dark" : "light",
            "selection": model.auto ? "auto" : "\(model.selection.pack ?? ""):\(model.selection.lang ?? "")",
            "canSaveWav": model.canSaveWav,
            "plain": doc.plainText(),
            "words0": model.paras.first.map { $0.map { "\($0.text)@\(String(format: "%.2f", $0.start ?? -1))" }.joined(separator: " ") } ?? "",
            "lastLid": model.lastLid.map { "\($0.lang) \($0.p) sure=\($0.sure) sec=\($0.sec) top=\($0.top.map { "\($0.lang):\($0.p)" }.joined(separator: ","))" } ?? "",
        ]
        if !format.isEmpty {
            let b = doc.build(format: format)
            d["exportFormat"] = format
            d["exportExt"] = b.ext
            d["export"] = b.content
        }
        let outDir = ProcessInfo.processInfo.environment["LINGOLEX_OUT_DIR"] ?? NSTemporaryDirectory()
        let url = URL(fileURLWithPath: outDir).appendingPathComponent("state_\(dumpCount).json")
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: outDir).appendingPathComponent("state.json"))
        if let data = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
