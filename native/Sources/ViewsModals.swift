import SwiftUI
import AppKit

// MARK: - Flow layout for language chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + lineSpacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: maxW.isFinite ? min(maxW, widest) : widest, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxW = bounds.width
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + lineSpacing; rowH = 0 }
            sv.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading, proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

// MARK: - Language picker

struct LanguageModal: View {
    @ObservedObject var model: AppModel
    let th: Theme
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var packs: [(pack: PackInfo, langs: [LangInfo])] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out: [(PackInfo, [LangInfo])] = []
        for p in model.registry.models {
            if q.isEmpty {
                out.append((p, p.langs))
                continue
            }
            let packHit = p.name.lowercased().contains(q) || p.id.lowercased().contains(q)
            let langs = packHit ? p.langs : p.langs.filter { l in
                l.label.lowercased().contains(q) || l.code.lowercased().contains(q) || (l.native?.lowercased().contains(q) ?? false)
            }
            if !langs.isEmpty { out.append((p, langs)) }
        }
        return out
    }

    var body: some View {
        ZStack {
            Color(hex: 0x0b0816, alpha: 0.46)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(alignment: .leading, spacing: 0) {
                // Header
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow(th: th, text: "Language")
                        Text("Who’s speaking?")
                            .font(th.serif(42))
                            .foregroundStyle(th.ink)
                    }
                    Spacer()
                    BarIconButton(th: th, system: "xmark", help: "Close (Esc)", size: 38) { close() }
                }
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 14)

                // Search
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(searchFocused ? th.accent : th.muted)
                    TextField("Search \(model.langVoiceCount) voices — try “Türkçe”, “de”, “Persian”…", text: $query)
                        .textFieldStyle(.plain)
                        .font(th.sans(13, .semibold))
                        .foregroundStyle(th.ink)
                        .focused($searchFocused)
                    if query.isEmpty {
                        Text("Esc").font(th.mono(9, true)).foregroundStyle(th.faint)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(th.glass))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(th.line, lineWidth: 1))
                    } else {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                                .foregroundStyle(th.muted)
                        }
                        .buttonStyle(.plain)
                        .help("Clear search")
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(searchFocused ? th.panelStrong : th.glass))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(searchFocused ? th.accent.opacity(0.55) : th.line, lineWidth: 1))
                .padding(.horizontal, 28)
                .padding(.bottom, 12)

                // Auto card
                Button { model.chooseAuto() } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(LinearGradient(colors: [Color(hex: 0xff625c), Color(hex: 0xff5fa2), Color(hex: 0x8d5cff), Color(hex: 0x2bc9f2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 44, height: 44)
                                .shadow(color: Color(hex: 0xa046dc, alpha: 0.4), radius: 10, x: 0, y: 8)
                            Image(systemName: "sparkles").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            (Text("Auto-detect ").foregroundStyle(th.ink) + Text("while you speak").foregroundStyle(th.spectrumGradient))
                                .font(th.sans(14, .extrabold))
                            Text("Not sure what language it is? Start talking — I’ll listen for clues, pick the language, and keep up if you switch.")
                                .font(th.sans(11.5))
                                .foregroundStyle(th.muted)
                                .lineSpacing(2.5)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 6)
                        Tick(selected: model.auto, th: th)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 13)
                    .background(
                        ZStack {
                            RoundedRectangle(cornerRadius: 19, style: .continuous).fill(th.glass)
                            RoundedRectangle(cornerRadius: 19, style: .continuous).fill(LinearGradient(colors: [th.coral.opacity(0.10), th.rose.opacity(0.10), th.violet.opacity(0.10), th.sky.opacity(0.10)], startPoint: .leading, endPoint: .trailing))
                        }
                    )
                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(model.auto ? th.accent.opacity(0.6) : th.line, lineWidth: 1))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(th.accent.opacity(model.auto ? 0.14 : 0), lineWidth: 4))
                    .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 28)
                .padding(.bottom, 12)

                // Packs
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 8) {
                        if packs.isEmpty {
                            VStack(spacing: 8) {
                                Text("No language matches “\(query)”.").font(th.sans(13, .semibold)).foregroundStyle(th.inkSoft)
                                Text("Try a shorter search, or let Auto-detect work it out.").font(th.sans(12)).foregroundStyle(th.muted)
                                Button("Use Auto-detect") { model.chooseAuto() }
                                    .buttonStyle(.plain)
                                    .font(th.sans(12, .bold))
                                    .foregroundStyle(th.accent)
                                    .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 34)
                        }
                        ForEach(packs, id: \.pack.id) { entry in
                            PackCard(pack: entry.pack, langs: entry.langs, model: model, th: th)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 14)
                }
                .frame(maxHeight: .infinity)

                // Footer
                HStack(spacing: 10) {
                    Text("\(model.langPackCount) language packs · \(model.langVoiceCount) voices")
                        .font(th.mono(10))
                        .foregroundStyle(th.muted)
                    Spacer(minLength: 8)
                    Text("Tip: pick any variant inside a pack — auto-detect remembers it.")
                        .font(th.sans(11))
                        .foregroundStyle(th.faint)
                        .lineLimit(1)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 13)
                .background(th.paperTop)
                .overlay(alignment: .top) { Rectangle().fill(th.line).frame(height: 1) }
            }
            .frame(width: 820, height: 690)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(th.panelSolid))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(th.lineStrong, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: Color(hex: 0x120a26, alpha: th.dark ? 0.7 : 0.32), radius: 44, x: 0, y: 24)
            .overlay(
                Button("") { close() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            )
        }
        .transition(.opacity)
    }

    private func close() {
        model.langModalOpen = false
    }
}

struct Tick: View {
    let selected: Bool
    let th: Theme
    var body: some View {
        ZStack {
            Circle()
                .fill(selected ? th.raised : Color.clear)
                .frame(width: 24, height: 24)
            if !selected {
                Circle().strokeBorder(th.lineStrong, lineWidth: 1.5).frame(width: 24, height: 24)
            }
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(selected ? th.raisedInk : Color.clear)
        }
        .animation(.easeOut(duration: 0.16), value: selected)
    }
}

struct PackCard: View {
    let pack: PackInfo
    let langs: [LangInfo]
    @ObservedObject var model: AppModel
    let th: Theme

    private var packSelected: Bool {
        !model.auto && model.selection.pack == pack.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(pack.name)
                    .font(th.sans(12.5, .bold))
                    .foregroundStyle(th.ink)
                Text("\(pack.id) · \(Int(pack.size.rounded())) MB")
                    .font(th.mono(9))
                    .foregroundStyle(th.faint)
                Spacer(minLength: 4)
                if packSelected {
                    Text("SELECTED").font(th.mono(8.5, true)).tracking(0.9).foregroundStyle(th.accent)
                }
            }
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(langs, id: \.code) { lang in
                    LangChip(lang: lang, selected: packSelected && model.selection.lang == lang.code, th: th) {
                        model.chooseManual(pack: pack, lang: lang)
                    }
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(packSelected ? th.violet.opacity(0.06) : th.glass.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(packSelected ? th.accent.opacity(0.5) : th.line, lineWidth: 1))
        .animation(.easeOut(duration: 0.16), value: packSelected)
    }
}

struct LangChip: View {
    let lang: LangInfo
    let selected: Bool
    let th: Theme
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(lang.label).font(th.sans(11.5, selected ? .bold : .semibold))
                if let n = lang.native, n != lang.label {
                    Text(n).font(th.sans(11.5)).foregroundStyle(selected ? th.raisedInk.opacity(0.72) : th.muted)
                }
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 8.5, weight: .heavy))
                }
            }
            .foregroundStyle(selected ? th.raisedInk : (hover ? th.ink : th.inkSoft))
            .padding(.horizontal, 10)
            .frame(minHeight: 31)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? th.raised : (hover ? th.panelStrong : th.panelStrong.opacity(0.72)))
            )
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Color.clear : (hover ? th.lineStrong : th.line), lineWidth: 1))
            .shadow(color: Color(hex: 0x1a1627, alpha: selected ? (th.dark ? 0.25 : 0.16) : 0), radius: 7, x: 0, y: 5)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Transcribe in \(lang.label)")
    }
}

// MARK: - History drawer

struct HistoryDrawer: View {
    @ObservedObject var model: AppModel
    let th: Theme

    var body: some View {
        ZStack(alignment: .trailing) {
            Color(hex: 0x0b0816, alpha: 0.44)
                .ignoresSafeArea()
                .onTapGesture { model.historyOpen = false }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow(th: th, text: "Library")
                        Text("Recent transcripts")
                            .font(th.serif(36))
                            .foregroundStyle(th.ink)
                    }
                    Spacer()
                    BarIconButton(th: th, system: "xmark", help: "Close (Esc)", size: 36) { model.historyOpen = false }
                }
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 10)

                Text("Saved privately on this Mac. Up to 24 transcripts live here — nothing is uploaded.")
                    .font(th.sans(11.5))
                    .foregroundStyle(th.muted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)

                if model.history.isEmpty {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle().fill(th.softSpectrum).frame(width: 64, height: 64)
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 24, weight: .semibold)).foregroundStyle(th.accent)
                        }
                        Text("Nothing saved yet.").font(th.serif(28)).foregroundStyle(th.ink).padding(.top, 4)
                        Text("Your finished transcripts will gather here automatically — even after you quit.")
                            .font(th.sans(12)).foregroundStyle(th.muted).multilineTextAlignment(.center)
                            .frame(maxWidth: 260)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 40)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 8) {
                            ForEach(model.history) { item in
                                HistoryRow(item: item, th: th, registry: model.registry, onOpen: { model.openHistoryEntry(item) }, onDelete: { model.removeHistoryEntry(item.id) })
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                    }
                    .frame(maxHeight: .infinity)

                    HStack {
                        Button {
                            model.clearHistory()
                            model.showToast("Library cleared.", .info, 2200)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash").font(.system(size: 11, weight: .bold))
                                Text("Clear library").font(th.sans(12, .bold))
                            }
                            .foregroundStyle(th.muted)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(th.glass))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(th.line, lineWidth: 1))
                        }
                        .buttonStyle(PressableStyle())
                        Spacer()
                        Text("Tap a transcript to reopen it").font(th.sans(11)).foregroundStyle(th.faint)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .background(th.paperTop)
                    .overlay(alignment: .top) { Rectangle().fill(th.line).frame(height: 1) }
                }
            }
            .frame(width: 440)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(th.panelSolid)
            .overlay(alignment: .leading) { Rectangle().fill(th.lineStrong).frame(width: 1) }
            .shadow(color: Color(hex: 0x080512, alpha: 0.45), radius: 44, x: -18, y: 0)
            .overlay(
                Button("") { model.historyOpen = false }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            )
        }
        .transition(.opacity)
    }
}

func historyPreview(_ item: HistoryItem) -> String {
    var s: String
    if item.hasEdited, let ed = item.editedText, !ed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        s = ed
    } else {
        s = item.paras.map { words -> String in
            var out = ""
            var has = false
            for w in words {
                if w.isBreak { out += "\n"; has = false; continue }
                if w.plain == true {
                    if has { out += " " }
                    out += w.text
                    has = true
                    continue
                }
                if has && w.join != true { out += " " }
                out += w.text
                has = true
            }
            return out
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n")
    }
    return s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

func historyRelativeDate(_ d: Date) -> String {
    let s = max(0, Date().timeIntervalSince(d))
    if s < 60 { return "just now" }
    if s < 3600 { return "\(Int(s / 60))m ago" }
    if s < 86400 { return "\(Int(s / 3600))h ago" }
    if s < 86400 * 7 { return "\(Int(s / 86400))d ago" }
    let f = DateFormatter()
    f.dateFormat = "MMM d"
    return f.string(from: d)
}

struct HistoryRow: View {
    let item: HistoryItem
    let th: Theme
    let registry: Registry
    let onOpen: () -> Void
    let onDelete: () -> Void
    @State private var hover = false
    @State private var hoverTrash = false

    private var langText: String {
        if let l = item.lang, !l.isEmpty { return langLabel(l, registry: registry) }
        return "—"
    }

    private var meta: String {
        var parts = [langText]
        if let p = item.prob, p > 0 { parts.append("\(Int((p * 100).rounded()))%") }
        parts.append("\(item.words) \(item.words == 1 ? "word" : "words")")
        parts.append(fmtTime(item.duration))
        parts.append(item.source == "file" ? "File" : "Mic")
        parts.append(historyRelativeDate(item.date))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: item.source == "file" ? "waveform" : "mic.fill")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(th.accent)
                    Text(item.title).font(th.sans(13, .bold)).foregroundStyle(th.ink).lineLimit(1).truncationMode(.middle)
                    if item.hasEdited {
                        Text("EDITED").font(th.mono(8, true)).tracking(0.7).foregroundStyle(th.muted)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 5).fill(th.ink.opacity(0.06)))
                    }
                }
                Text(meta).font(th.mono(9.5)).foregroundStyle(th.muted).lineLimit(1).truncationMode(.tail)
                Text(historyPreview(item).prefix(220))
                    .font(th.sans(12))
                    .foregroundStyle(th.inkSoft)
                    .lineLimit(2)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hoverTrash ? th.live : th.faint)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8).fill(hoverTrash ? th.live.opacity(0.1) : Color.clear))
            }
            .buttonStyle(.plain)
            .onHover { hoverTrash = $0 }
            .help("Remove from library")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(hover ? th.panelStrong : th.glass.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(hover ? th.lineStrong : th.line, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture(perform: onOpen)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

// MARK: - Help sheet

struct HelpModal: View {
    let th: Theme
    let onClose: () -> Void

    private let shortcuts: [(String, String)] = [
        ("Space  /  ⌘R", "Start or stop recording"),
        ("⌘O", "Open an audio or video file"),
        ("⌘K", "Choose a language"),
        ("⌘E", "Edit the transcript"),
        ("⇧⌘C", "Copy the transcript"),
        ("⌘S", "Save as plain text"),
        ("⌘⌫", "Clear the transcript"),
        ("Esc", "Cancel loading, or leave edit mode"),
    ]

    var body: some View {
        ZStack {
            Color(hex: 0x0b0816, alpha: 0.46)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow(th: th, text: "Guide")
                        Text("Speak, edit, save.")
                            .font(th.serif(38))
                            .foregroundStyle(th.ink)
                    }
                    Spacer()
                    BarIconButton(th: th, system: "xmark", help: "Close (Esc)", size: 36, action: onClose)
                }
                .padding(.horizontal, 26)
                .padding(.top, 24)
                .padding(.bottom, 12)

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Tap the orb (or press Space) and talk. Lingolex listens in 75+ languages, detects what you’re speaking within seconds, and can switch language mid-sentence if you do. Drop an audio or video file on the window to transcribe it instead.")
                            .font(th.sans(12.5))
                            .foregroundStyle(th.inkSoft)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(spacing: 0) {
                            ForEach(Array(shortcuts.enumerated()), id: \.offset) { i, row in
                                HStack {
                                    Text(row.0).font(th.mono(10.5, true)).foregroundStyle(th.ink)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(RoundedRectangle(cornerRadius: 7).fill(th.glass))
                                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(th.line, lineWidth: 1))
                                    Spacer()
                                    Text(row.1).font(th.sans(12)).foregroundStyle(th.inkSoft)
                                }
                                .padding(.vertical, 6)
                                if i < shortcuts.count - 1 { Rectangle().fill(th.line).frame(height: 1) }
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 14).fill(th.glass.opacity(0.5)))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(th.line, lineWidth: 1))

                        VStack(alignment: .leading, spacing: 5) {
                            Label("Private by design", systemImage: "lock.shield")
                                .font(th.sans(12.5, .bold)).foregroundStyle(th.ink)
                            Text("Audio never leaves this Mac. Models run entirely on the Apple Silicon GPU and CPU; the transcript library lives in your Application Support folder and can be cleared at any time.")
                                .font(th.sans(12)).foregroundStyle(th.muted).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Label("Free software & credits", systemImage: "heart.text.square")
                                .font(th.sans(12.5, .bold)).foregroundStyle(th.ink)
                            Text("Lingolex is released under the GNU GPL-3.0-or-later. Speech recognition and language detection come from tinyasr by Daniel Karaush (dkaraush), also GPL-3.0-or-later. Models are published by TelegramMessenger/TinyASR on Hugging Face.")
                                .font(th.sans(12)).foregroundStyle(th.muted).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 8) {
                                linkButton("tinyasr on GitHub", "https://github.com/dkaraush/tinyasr")
                                linkButton("Lingolex on GitHub", "https://github.com/alexjmoore83-spec/lingolex")
                            }
                            .padding(.top, 3)
                        }

                        Text("Lingolex 1.0.0 · on-device speech studio")
                            .font(th.mono(9.5)).foregroundStyle(th.faint)
                            .padding(.top, 2)
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 22)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(width: 560, height: 620)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(th.panelSolid))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(th.lineStrong, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: Color(hex: 0x120a26, alpha: th.dark ? 0.7 : 0.32), radius: 44, x: 0, y: 24)
            .overlay(
                Button("") { onClose() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            )
        }
        .transition(.opacity)
    }

    private func linkButton(_ title: String, _ url: String) -> some View {
        Button {
            if let u = URL(string: url) { NSWorkspace.shared.open(u) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.right.square").font(.system(size: 10.5, weight: .bold))
                Text(title).font(th.sans(11.5, .bold))
            }
            .foregroundStyle(th.inkSoft)
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9).fill(th.glass))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(th.line, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Toast

struct ToastView: View {
    let toast: ToastInfo
    let th: Theme
    let onTap: () -> Void

    private var icon: (String, Color) {
        switch toast.kind {
        case .error: return ("exclamationmark.triangle.fill", th.live)
        case .success: return ("checkmark.circle.fill", Color(hex: 0x23b98c))
        case .info: return ("sparkles", th.accent)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon.0)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(icon.1)
                .padding(.top, 1)
            Text(toast.text)
                .font(th.sans(12.5, .semibold))
                .foregroundStyle(th.ink)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(th.dark ? Color(hex: 0x231c38, alpha: 0.98) : Color(hex: 0xfffcf6, alpha: 0.98)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(th.lineStrong, lineWidth: 1))
        .shadow(color: Color(hex: 0x1e123a, alpha: 0.28), radius: 22, x: 0, y: 14)
        .frame(maxWidth: 540)
        .onTapGesture(perform: onTap)
    }
}
