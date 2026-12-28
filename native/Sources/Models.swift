import Foundation

// MARK: - Language registry (models.json shipped in the bundle)

struct LangInfo: Codable, Hashable {
    var code: String
    var label: String
    var native: String?
}

struct PackInfo: Codable, Hashable, Identifiable {
    var id: String
    var file: String
    var name: String
    var size: Double
    var langs: [LangInfo]
}

struct Registry: Codable {
    var version: Int
    var def: String
    var lid: [String: String]
    var models: [PackInfo]

    enum CodingKeys: String, CodingKey { case version, def = "default", lid, models }

    static func load(from url: URL) -> Registry? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Registry.self, from: data)
    }
}

/// Fallback display names for languages the bundled packs do not cover (tinylid classes, regional codes…).
let fallbackLangNames: [String: String] = [
    "af": "Afrikaans", "am": "Amharic", "as": "Assamese", "ba": "Bashkir", "be": "Belarusian", "bg": "Bulgarian",
    "bn": "Bengali", "bs": "Bosnian", "ca": "Catalan", "cs": "Czech", "da": "Danish", "el": "Greek",
    "et": "Estonian", "fi": "Finnish", "gu": "Gujarati", "he": "Hebrew", "hi": "Hindi", "hr": "Croatian",
    "hu": "Hungarian", "hy": "Armenian", "id": "Indonesian", "is": "Icelandic", "ja": "Japanese", "ka": "Georgian",
    "kk": "Kazakh", "km": "Khmer", "kn": "Kannada", "ko": "Korean", "ku": "Kurdish", "ku-Sorani": "Kurdish (Sorani)",
    "ku-Kurmanji": "Kurdish (Kurmanji)", "ky": "Kyrgyz", "lo": "Lao", "lt": "Lithuanian", "lv": "Latvian",
    "mk": "Macedonian", "ml": "Malayalam", "mn": "Mongolian", "mr": "Marathi", "ms": "Malay", "my": "Burmese",
    "ne": "Nepali", "nl": "Dutch", "no": "Norwegian", "or": "Odia", "other": "Another language", "pa": "Punjabi",
    "pl": "Polish", "ro": "Romanian", "si": "Sinhala", "sk": "Slovak", "sl": "Slovenian", "sq": "Albanian",
    "sr": "Serbian", "sv": "Swedish", "sw": "Swahili", "ta": "Tamil", "te": "Telugu", "tg": "Tajik", "th": "Thai",
    "tk": "Turkmen", "tl": "Filipino", "ur": "Urdu", "uz": "Uzbek", "vi": "Vietnamese", "yue": "Cantonese",
]

// MARK: - Engine word / event model

struct Word: Codable, Equatable {
    var text: String
    var start: Double?
    var end: Double?
    var join: Bool?
    /// Client-side marker for hand-edited text that was turned back into paragraphs for appending.
    var plain: Bool?

    var isBreak: Bool { text == "\n" || text == "\n\n" }
}

struct EngineEvent: Codable {
    var type: String
    var words: [Word]?
    var open: [Word]?
    var tail: [Word]?
    var at: Double?
    var p: Double?
}

struct LidHit: Codable, Hashable {
    var lang: String
    var p: Float
}

struct LidResult {
    var lang: String
    var p: Float
    var top: [LidHit]
}

func langLabel(_ code: String, registry: Registry?) -> String {
    if let hit = registry?.models.flatMap({ $0.langs }).first(where: { $0.code.caseInsensitiveCompare(code) == .orderedSame }) {
        return hit.label
    }
    if let name = fallbackLangNames[code] { return name }
    return code.uppercased()
}

// MARK: - Formatting helpers

func pad2(_ n: Int, _ width: Int = 2) -> String {
    let s = String(n)
    return s.count >= width ? s : String(repeating: "0", count: width - s.count) + s
}

/// "1:05" or "1:02:05" — used in the footer, player and paper header.
func fmtTime(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? "\(h):\(pad2(m)):\(pad2(s))" : "\(m):\(pad2(s))"
}

/// "01:05" or "00:00" — the recording timer.
func fmtClock(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? "\(h):\(pad2(m)):\(pad2(s))" : "\(pad2(m)):\(pad2(s))"
}

func stamp(_ d: Date = Date()) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
    return "\(c.year ?? 0)\(pad2(c.month ?? 0))\(pad2(c.day ?? 0))-\(pad2(c.hour ?? 0))\(pad2(c.minute ?? 0))\(pad2(c.second ?? 0))"
}

// MARK: - Transcript model (shared by export, history and UI)

/// Everything the exporter needs; built from live app state or from a history entry.
struct TranscriptDoc {
    var title: String            // raw title (file name or "Microphone take")
    var languageCode: String?
    var languageLabel: String    // used when languageCode == nil
    var languageKnown: Bool
    var confidence: Double?      // 0…1 when auto-detected
    var duration: Double
    var edited: String?
    var paras: [[Word]]          // committed takes / file pieces (with "\n" and "\n\n" tokens)
    var createdAt: Date = Date()
}

struct TextSegment {
    var text: String
    var words: [Word]
}

struct Cue {
    var start: Double
    var end: Double
    var text: String
}

extension TranscriptDoc {
    func wordsToText(_ words: [Word]) -> String {
        var out = ""
        for w in words {
            if w.isBreak {
                out = out.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression) + w.text
                continue
            }
            if !out.isEmpty, !out.hasSuffix("\n"), w.join != true { out += " " }
            out += w.text
        }
        return out
    }

    func plainText() -> String {
        if let ed = edited { return ed.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
        let joined = paras
            .map { wordsToText($0).replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression) }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
        return joined.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
    }

    func hasContent() -> Bool {
        if let ed = edited { return !ed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return paras.contains { !$0.isEmpty }
    }

    func stats() -> (words: Int, chars: Int) {
        let text = plainText()
        let chars = text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
        if edited != nil {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let words = trimmed.isEmpty ? 0 : trimmed.split(whereSeparator: { $0.isWhitespace }).count
            return (words, chars)
        }
        var words = 0
        for p in paras {
            for w in p where !w.isBreak {
                if w.plain == true {
                    words += w.text.split(whereSeparator: { $0.isWhitespace }).count
                } else {
                    words += 1
                }
            }
        }
        return (words, chars)
    }

    /// Paragraphs for Markdown and JSON: splits at blank-line tokens.
    func exportParagraphs() -> [TextSegment] {
        if let ed = edited {
            let parts = ed.components(separatedBy: "\n").reduce(into: [[] as [String]]) { acc, line in
                if line.trimmingCharacters(in: .whitespaces).isEmpty { if acc.last?.isEmpty == false { acc.append([]) } } else { acc[acc.count - 1].append(line) }
            }
            return parts.map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { TextSegment(text: $0, words: []) }
        }
        var out: [TextSegment] = []
        for words in paras {
            var seg: [Word] = []
            func flush() {
                if seg.isEmpty { return }
                let text = wordsToText(seg).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { out.append(TextSegment(text: text, words: seg.filter { !$0.isBreak })) }
                seg = []
            }
            for w in words {
                if w.plain == true {
                    flush()
                    let t = w.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { out.append(TextSegment(text: t, words: [])) }
                    continue
                }
                if w.text == "\n\n" { flush(); continue }
                seg.append(w)
            }
            flush()
        }
        return out
    }

    func titleForExport() -> String {
        let raw = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty || raw == "New transcript" { return "Lingolex transcript" }
        let stripped = raw.replacingOccurrences(of: "\\.[A-Za-z0-9]{1,5}$", with: "", options: .regularExpression)
        return stripped.isEmpty ? "Lingolex transcript" : stripped
    }

    // MARK: Subtitle cues

    private static let endsSentence = try! NSRegularExpression(pattern: "[.!?。？！।۔…][\"'”’)\\]]*$")

    func cuesFromWords(_ words: [Word]) -> [Cue] {
        var cues: [Cue] = []
        var cur: [Word] = []
        func flush() {
            let real = cur.filter { !$0.isBreak }
            if let first = real.first, let last = real.last {
                let start = max(0, first.start ?? 0)
                let end = max(start + 0.3, last.end ?? (start + 1.2))
                let raw = wordsToText(cur).replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { cues.append(Cue(start: start, end: end, text: text)) }
            }
            cur = []
        }
        for w in words {
            if w.text == "\n\n" { flush(); continue }
            if cur.isEmpty { cur.append(w); continue }
            let real = cur.filter { !$0.isBreak }
            let lastReal = real.last, firstReal = real.first
            let isBreak = w.text == "\n"
            let gap = isBreak ? 0 : ((w.start ?? 0) - (lastReal?.end ?? lastReal?.start ?? 0))
            let curText = wordsToText(cur).trimmingCharacters(in: .whitespacesAndNewlines)
            let sep = (curText.isEmpty || w.join == true || isBreak) ? 0 : 1
            let len = curText.count + sep + w.text.count
            let tooLong = len > 88
            let tooSlow = ((lastReal?.end ?? lastReal?.start ?? 0) - (firstReal?.start ?? 0)) > 7 && curText.count > 20
            let ns = curText as NSString
            let sentenceDone = !isBreak && curText.count > 16 && TranscriptDoc.endsSentence.firstMatch(in: curText, range: NSRange(location: 0, length: ns.length)) != nil
            let paused = gap > 1.05
            if tooLong || tooSlow || sentenceDone || paused { flush() }
            cur.append(w)
        }
        flush()
        return cues
    }

    func cuesFromText(_ text: String) -> [Cue] {
        var chunks: [String] = []
        for para in text.components(separatedBy: "\n") {
            let p = para.trimmingCharacters(in: .whitespaces)
            if p.isEmpty { continue }
            let regex = try! NSRegularExpression(pattern: "[^.!?。？！…]+[.!?。？！…]+[\"'”’)\\]]*|[^.!?。？！…]+$")
            let ns = p as NSString
            var parts: [String] = []
            for m in regex.matches(in: p, range: NSRange(location: 0, length: ns.length)) {
                let s = ns.substring(with: m.range).trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { parts.append(s) }
            }
            if parts.isEmpty { parts = [p] }
            for var s in parts {
                while s.count > 90 {
                    var cut = 84
                    let ns2 = s as NSString
                    let space = ns2.range(of: " ", options: .backwards, range: NSRange(location: 0, length: min(85, ns2.length)))
                    if space.location != NSNotFound, space.location >= 30 { cut = space.location }
                    chunks.append(String(s.prefix(cut)).trimmingCharacters(in: .whitespaces))
                    s = String(s.dropFirst(cut)).trimmingCharacters(in: .whitespaces)
                }
                if !s.isEmpty { chunks.append(s) }
            }
        }
        let totalChars = max(1, chunks.reduce(0) { $0 + $1.count })
        let totalWords = chunks.reduce(0) { $0 + $1.split(whereSeparator: { $0.isWhitespace }).count }
        let totalDur = duration > 0 ? duration : max(2, Double(totalWords) / 2.5)
        var t = 0.0
        var cues: [Cue] = []
        for c in chunks {
            let d = max(0.8, totalDur * Double(c.count) / Double(totalChars))
            cues.append(Cue(start: t, end: min(totalDur, t + d), text: c))
            t += d
        }
        return cues
    }

    func allCues() -> [Cue] {
        if let ed = edited { return cuesFromText(ed) }
        var cues: [Cue] = []
        for p in exportParagraphs() where !p.words.isEmpty {
            cues.append(contentsOf: cuesFromWords(p.words))
        }
        var offset = 0.0, prevEnd = 0.0
        return cues.map { c in
            var start = c.start + offset, end = c.end + offset
            if start < prevEnd - 0.05 {
                offset += prevEnd - start + 0.1
                start = c.start + offset
                end = c.end + offset
            }
            prevEnd = max(prevEnd, end)
            return Cue(start: start, end: end, text: c.text)
        }
    }

    // MARK: Formats

    static func srtTime(_ sec: Double) -> String {
        let ms = max(0, Int((sec * 1000).rounded()))
        let h = ms / 3600000, m = (ms % 3600000) / 60000, s = (ms % 60000) / 1000, r = ms % 1000
        return "\(pad2(h)):\(pad2(m)):\(pad2(s)),\(pad2(r, 3))"
    }

    static func vttTime(_ sec: Double) -> String { srtTime(sec).replacingOccurrences(of: ",", with: ".") }

    func build(format: String, now: Date = Date()) -> (content: String, ext: String) {
        let text = plainText().trimmingCharacters(in: .whitespacesAndNewlines)
        let paras = exportParagraphs()
        let st = stats()
        let langText = languageCode != nil ? languageLabel : (languageKnown ? languageLabel : "Language not specified")
        switch format {
        case "txt":
            return (text + "\n", "txt")
        case "md":
            let dur = duration > 0 ? " · \(fmtTime(duration))" : ""
            let body = paras.map { $0.text }.joined(separator: "\n\n")
            let conf = confidence.map { " (\(Int(($0 * 100).rounded()))% confident)" } ?? ""
            let df = DateFormatter()
            df.dateStyle = .medium
            df.timeStyle = .short
            let md = """
            # \(titleForExport())

            > \(langText)\(conf)\(dur) · \(df.string(from: now))

            \(body)

            ---

            *\(st.words) \(st.words == 1 ? "word" : "words") · transcribed on-device with [Lingolex](https://github.com/alexjmoore83-spec/lingolex), powered by [tinyasr](https://github.com/dkaraush/tinyasr).*

            """
            return (md, "md")
        case "srt":
            let cues = allCues()
            let body = cues.enumerated().map { i, c in "\(i + 1)\n\(TranscriptDoc.srtTime(c.start)) --> \(TranscriptDoc.srtTime(c.end))\n\(c.text)\n" }.joined(separator: "\n")
            return (body.isEmpty ? text + "\n" : body, "srt")
        case "vtt":
            let cues = allCues()
            let body = cues.map { c in "\(TranscriptDoc.vttTime(c.start)) --> \(TranscriptDoc.vttTime(c.end))\n\(c.text)\n" }.joined(separator: "\n")
            return ("WEBVTT\n\n" + body, "vtt")
        case "json":
            let iso = ISO8601DateFormatter()
            var obj: [String: Any] = [
                "app": "Lingolex",
                "schema": 1,
                "title": titleForExport(),
                "createdAt": iso.string(from: now),
                "text": text,
                "edited": edited != nil,
                "engine": ["name": "tinyasr", "attribution": "https://github.com/dkaraush/tinyasr", "license": "GPL-3.0-or-later"],
            ]
            obj["language"] = [
                "code": languageCode as Any? ?? NSNull(),
                "label": langText,
                "confidence": confidence.map { dec($0, 4) } ?? NSNull(),
            ]
            func dec(_ v: Double, _ places: Int) -> NSNumber {
                NSDecimalNumber(decimal: Decimal(string: String(format: "%.\(places)f", v)) ?? 0)
            }
            obj["duration"] = duration > 0 ? dec(duration, 3) : NSNull()
            obj["paragraphs"] = paras.map { p -> [String: Any] in
                [
                    "text": p.text,
                    "words": p.words.map { w -> [String: Any] in
                        var d: [String: Any] = [
                            "text": w.text,
                            "start": dec(w.start ?? 0, 2),
                            "end": dec(w.end ?? 0, 2),
                        ]
                        if w.join == true { d["join"] = true }
                        return d
                    },
                ]
            }
            obj["stats"] = ["words": st.words, "characters": st.chars]
            let data = try! JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            return (String(decoding: data, as: UTF8.self) + "\n", "json")
        default:
            return (text + "\n", "txt")
        }
    }
}

// MARK: - WAV encoding (16 kHz mono 16-bit, exactly what the model heard)

func wavData(_ samples: [Float]) -> Data {
    let n = samples.count
    var d = Data(capacity: 44 + n * 2)
    func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + 2 * n))
    d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
    u32(16000); u32(32000); u16(2); u16(16)
    d.append(contentsOf: Array("data".utf8)); u32(UInt32(2 * n))
    var pcm = [Int16](repeating: 0, count: n)
    for i in 0..<n {
        let v = max(-1, min(1, samples[i]))
        pcm[i] = Int16(v * 32767).littleEndian
    }
    pcm.withUnsafeBufferPointer { d.append(UnsafeBufferPointer(start: UnsafeRawPointer($0.baseAddress!).assumingMemoryBound(to: UInt8.self), count: n * 2)) }
    return d
}
