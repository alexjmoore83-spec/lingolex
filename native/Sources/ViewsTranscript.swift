import SwiftUI
import AppKit

// MARK: - Transcript panel (right)

struct TranscriptPanel: View {
    @ObservedObject var model: AppModel
    let th: Theme
    @Binding var dropTarget: Bool

    private var idle: Bool { model.booted && !model.busy && !model.finishing && !model.starting }
    private var editEnabled: Bool { model.hasContent() && !model.recording && idle }
    private var copyEnabled: Bool { model.hasContent() && !model.recording }
    private var saveEnabled: Bool { model.hasContent() }
    private var clearEnabled: Bool { model.booted && !model.busy && !model.starting }
    private var showEmpty: Bool { !model.hasContent() && !model.recording && !model.editing && model.openW.isEmpty && model.tail.isEmpty }

    private var modeDot: Color {
        if model.recording { return th.live }
        if model.busy || model.starting || model.finishing { return th.tangerine }
        return Color(hex: 0x26be96)
    }

    private var readTime: String {
        let sec = model.statWords > 0 ? max(1, Int((Double(model.statWords) / 200 * 60).rounded())) : 0
        return sec < 60 ? "\(sec)s" : "\(sec / 60)m \(sec % 60)s"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 14)
            paper
                .frame(maxHeight: .infinity)
            if model.playerVisible {
                PlayerRow(model: model, th: th)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            foot
                .padding(.top, 13)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassCard(th, radius: 30)
        .animation(.easeOut(duration: 0.25), value: model.playerVisible)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(th: th, text: "Transcript", alt: true)
                HStack(spacing: 7) {
                    MetaPill(th: th, system: "globe", text: model.langBadge)
                        .layoutPriority(0)
                    MetaPill(th: th, text: model.modeBadge, dotColor: modeDot, liveDot: model.recording || model.busy || model.starting || model.finishing)
                    Text(model.timeMeta)
                        .font(th.mono(11.5))
                        .foregroundStyle(th.muted)
                        .padding(.leading, 3)
                        .fixedSize()
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                ToolButton(th: th, system: model.editing ? "checkmark" : "pencil", title: model.editing ? "Done" : "Edit",
                           active: model.editing, enabled: editEnabled, help: "Edit transcript (⌘E)") {
                    if model.editing { model.exitEdit() } else { model.enterEdit() }
                }
                CopyButton(model: model, th: th, enabled: copyEnabled)
                saveMenu
                BarIconButton(th: th, system: "trash", help: "Clear transcript (⌘⌫)", size: 34) { model.clearTranscript() }
                    .opacity(clearEnabled ? 1 : 0.38)
                    .disabled(!clearEnabled)
            }
        }
    }

    private var saveMenu: some View {
        Menu {
            Button { model.exportTranscript(format: "txt") } label: { Label("Plain text (.txt)", systemImage: "doc.plaintext") }
            Button { model.exportTranscript(format: "md") } label: { Label("Markdown (.md)", systemImage: "doc.richtext") }
            Divider()
            Button { model.exportTranscript(format: "srt") } label: { Label("Subtitles (.srt)", systemImage: "captions.bubble") }
            Button { model.exportTranscript(format: "vtt") } label: { Label("WebVTT (.vtt)", systemImage: "globe") }
            Button { model.exportTranscript(format: "json") } label: { Label("JSON + timings (.json)", systemImage: "curlybraces") }
            if model.canSaveWav {
                Divider()
                Button { model.saveWavFile() } label: { Label("Recording audio (.wav)", systemImage: "waveform") }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.to.line.compact").font(.system(size: 12, weight: .bold))
                Text("Save transcript").font(th.sans(12.5, .bold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .heavy)).opacity(0.75)
            }
            .foregroundStyle(th.raisedInk)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))
            .shadow(color: Color(hex: 0x1a1627, alpha: th.dark ? 0.25 : 0.2), radius: 12, x: 0, y: 8)
            .opacity(saveEnabled ? 1 : 0.38)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(!saveEnabled)
        .help("Save the transcript to your Mac")
    }

    private var paper: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(th.paper)
            PaperLines(th: th)

            VStack(spacing: 0) {
                // Paper top strip
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Circle().fill(Color(hex: 0xff8c7f)).frame(width: 8, height: 8)
                        Circle().fill(Color(hex: 0xffd073)).frame(width: 8, height: 8)
                        Circle().fill(Color(hex: 0x62dfb9)).frame(width: 8, height: 8)
                    }
                    Text(model.crumb)
                        .font(th.sans(11, .bold))
                        .foregroundStyle(th.muted)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 6)
                    if model.editing {
                        HStack(spacing: 4) {
                            Circle().fill(th.tangerine).frame(width: 6, height: 6)
                            Text("EDITING").font(th.mono(9.5, true)).tracking(0.8).foregroundStyle(th.inkSoft)
                        }
                    }
                    Text("\(model.statWords) \(model.statWords == 1 ? "word" : "words")")
                        .font(th.mono(10))
                        .foregroundStyle(th.faint)
                        .tracking(0.2)
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(th.paperTop)
                .overlay(alignment: .bottom) { Rectangle().fill(th.line).frame(height: 1) }

                ZStack {
                    if showEmpty {
                        EmptyState(th: th)
                            .transition(.opacity)
                    }
                    TranscriptView(
                        model: model,
                        th: th,
                        rev: model.transcriptRev,
                        editing: model.editing,
                        nowRef: model.nowRef,
                        recording: model.recording,
                        onTextChange: { model.editedDidChange($0) },
                        onWordClick: { para, word in model.clickWord(para: para, word: word) }
                    )
                    .opacity(showEmpty ? 0 : 1)
                    .allowsHitTesting(!showEmpty)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if dropTarget {
                DropVeil(th: th)
                    .padding(8)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(dropTarget ? th.accent.opacity(0.7) : th.line, lineWidth: 1)
        )
        .shadow(color: Color(hex: 0x2a1a48, alpha: th.dark ? 0.55 : 0.16), radius: 22, x: 0, y: 16)
        .animation(.easeOut(duration: 0.2), value: dropTarget)
        .animation(.easeOut(duration: 0.25), value: showEmpty)
        .animation(.easeOut(duration: 0.2), value: model.editing)
    }

    private var foot: some View {
        HStack(alignment: .bottom, spacing: 12) {
            HStack(spacing: 22) {
                StatView(th: th, num: "\(model.statWords)", label: "words")
                StatView(th: th, num: "\(model.statChars)", label: "characters")
                StatView(th: th, num: readTime, label: "read time")
            }
            .fixedSize()
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                FootBadge(th: th)
                Text(model.footText)
                    .font(th.sans(11))
                    .foregroundStyle(th.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(model.footText)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// The little spectrum chip beside the footer status line. Drawn on a Canvas so the glyph and
/// tile always travel together when the status text changes width.
struct FootBadge: View {
    let th: Theme
    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            ctx.fill(Path(roundedRect: r, cornerRadius: 6.5), with: .linearGradient(
                Gradient(colors: [th.coral.opacity(0.22), th.rose.opacity(0.16), th.violet.opacity(0.24), th.sky.opacity(0.18)]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size.width, y: size.height)))
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            // Four-point sparkle built from two crossing lens shapes.
            var star = Path()
            let a: CGFloat = 4.6, b: CGFloat = 1.35
            star.move(to: CGPoint(x: mid.x, y: mid.y - a))
            star.addQuadCurve(to: CGPoint(x: mid.x + a, y: mid.y), control: CGPoint(x: mid.x + b, y: mid.y - b))
            star.addQuadCurve(to: CGPoint(x: mid.x, y: mid.y + a), control: CGPoint(x: mid.x + b, y: mid.y + b))
            star.addQuadCurve(to: CGPoint(x: mid.x - a, y: mid.y), control: CGPoint(x: mid.x - b, y: mid.y + b))
            star.addQuadCurve(to: CGPoint(x: mid.x, y: mid.y - a), control: CGPoint(x: mid.x - b, y: mid.y - b))
            ctx.fill(star, with: .color(th.accent))
            // two tiny companion sparkles
            func dot(_ p: CGPoint, _ s: CGFloat) {
                let rr = CGRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2)
                ctx.fill(Path(ellipseIn: rr), with: .color(th.accent.opacity(0.9)))
            }
            dot(CGPoint(x: mid.x + 5.2, y: mid.y - 4.6), 1.05)
            dot(CGPoint(x: mid.x - 4.8, y: mid.y + 4.4), 0.85)
        }
        .frame(width: 22, height: 22)
    }
}

struct StatView: View {
    let th: Theme
    let num: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(num).font(th.sans(15, .extrabold)).tracking(-0.3).foregroundStyle(th.ink).monospacedDigit()
            Text(label.uppercased()).font(th.sans(9, .bold)).tracking(1.1).foregroundStyle(th.faint)
        }
    }
}

struct CopyButton: View {
    @ObservedObject var model: AppModel
    let th: Theme
    let enabled: Bool
    @State private var copied = false
    @State private var hover = false
    @State private var work: DispatchWorkItem?

    var body: some View {
        Button {
            model.copyTranscript()
            copied = true
            work?.cancel()
            let w = DispatchWorkItem { copied = false }
            work = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(copied ? Color(hex: 0x1fae85) : (hover && enabled ? th.ink : th.inkSoft))
                Text(copied ? "Copied" : "Copy").font(th.sans(12.5, .bold)).foregroundStyle(hover && enabled ? th.ink : th.inkSoft)
            }
            .padding(.horizontal, 11)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover && enabled ? th.panelStrong : th.glass))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hover && enabled ? th.lineStrong : th.line, lineWidth: 1))
            .opacity(enabled ? 1 : 0.38)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .onHover { hover = $0 }
        .help("Copy the transcript (⇧⌘C)")
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct PaperLines: View {
    let th: Theme
    var body: some View {
        Canvas { ctx, size in
            let col = th.dark ? Color.white.opacity(0.028) : Color(hex: 0x1a1627, alpha: 0.022)
            var y: CGFloat = 44 + 38 + 60
            while y < size.height {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(p, with: .color(col), lineWidth: 1)
                y += 38
            }
        }
        .allowsHitTesting(false)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - Empty state

struct EmptyState: View {
    let th: Theme
    private static let heights: [CGFloat] = [9, 20, 30, 18, 34, 22, 11]
    private static let cols: [Color] = [Color(hex: 0xff625c), Color(hex: 0xffb347), Color(hex: 0xff5fa2), Color(hex: 0xa75cff), Color(hex: 0x4f8cff), Color(hex: 0x2bd0e8), Color(hex: 0x48ecb5)]

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { tl in
                Canvas { ctx, size in draw(&ctx, size, tl.date.timeIntervalSinceReferenceDate) }
            }
            .frame(width: 132, height: 132)
            .padding(.bottom, 16)

            Text("Your words will land here.")
                .font(th.serif(36))
                .foregroundStyle(th.ink)
            Text("Tap the orb and start talking, or drop an audio or video file anywhere on this window.")
                .font(th.sans(13))
                .foregroundStyle(th.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .frame(maxWidth: 330)
                .padding(.top, 8)
            HStack(spacing: 6) {
                ForEach(["TXT", "Markdown", "SRT", "VTT", "JSON"], id: \.self) { f in
                    Text(f)
                        .font(th.mono(9, true))
                        .tracking(0.5)
                        .foregroundStyle(th.faint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(th.glass))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(th.line, lineWidth: 1))
                }
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: TimeInterval) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)

        // dashed outer orbit
        ctx.opacity = 0.7
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 62, y: c.y - 62, width: 124, height: 124)), with: .color(th.lineStrong),
                   style: StrokeStyle(lineWidth: 1, dash: [4, 6], dashPhase: CGFloat(t * 9)))
        ctx.opacity = 1
        // violet orbit (spins the other way)
        let dashPhase = -CGFloat(t * 15)
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 46, y: c.y - 46, width: 92, height: 92)),
                   with: .color(th.violet.opacity(0.36)), style: StrokeStyle(lineWidth: 1, dash: [26, 12], dashPhase: dashPhase))
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 30, y: c.y - 30, width: 60, height: 60)),
                   with: .color(th.coral.opacity(0.38)), lineWidth: 1)

        // glass bar capsule
        let box = CGRect(x: c.x - 37, y: c.y - 22, width: 74, height: 44)
        ctx.fill(Path(roundedRect: box, cornerRadius: 16), with: .color(th.dark ? Color.white.opacity(0.07) : Color.white.opacity(0.6)))
        ctx.stroke(Path(roundedRect: box, cornerRadius: 16), with: .color(th.line), lineWidth: 1)

        for (i, base) in Self.heights.enumerated() {
            let wave = 0.62 + 0.38 * (0.5 + 0.5 * sin(t * 3.2 + Double(i) * 0.85))
            let h = max(5, base * wave)
            let x = c.x - 24 + CGFloat(i) * 7.5 - 1.75
            let r = CGRect(x: x, y: c.y - h / 2, width: 3.5, height: h)
            ctx.fill(Path(roundedRect: r, cornerRadius: 1.75), with: .color(Self.cols[i]))
        }
    }
}

// MARK: - Player row

struct PlayerRow: View {
    @ObservedObject var model: AppModel
    let th: Theme
    @State private var hoverBtn = false

    private var fraction: Double {
        model.playerDuration > 0 ? max(0, min(1, model.playerTime / model.playerDuration)) : 0
    }

    var body: some View {
        HStack(spacing: 11) {
            Button { model.togglePlay() } label: {
                Image(systemName: model.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(th.raisedInk)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))
                    .scaleEffect(hoverBtn ? 1.06 : 1)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { h in hoverBtn = h; if h { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() } }
            .help(model.playing ? "Pause" : "Play")
            .animation(.easeOut(duration: 0.15), value: hoverBtn)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(model.playerTitle)
                        .font(th.sans(10.5, .bold))
                        .foregroundStyle(th.inkSoft)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text("\(fmtTime(model.playerTime)) / \(fmtTime(model.playerDuration))")
                        .font(th.mono(9.5))
                        .foregroundStyle(th.muted)
                        .monospacedDigit()
                        .fixedSize()
                }
                PlayerTrack(th: th, fraction: fraction) { f in model.seekPlayer(toFraction: f) }
            }
            Text("Click a word to replay")
                .font(th.sans(10.5))
                .foregroundStyle(th.faint)
                .lineLimit(1)
                .fixedSize()
                .padding(.leading, 2)
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(th.glass))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(th.line, lineWidth: 1))
        .padding(.top, 10)
    }
}

struct PlayerTrack: View {
    let th: Theme
    let fraction: Double
    let onSeek: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let f = max(0, min(1, fraction))
            ZStack(alignment: .leading) {
                Capsule().fill(th.ink.opacity(0.10)).frame(height: 5)
                Capsule().fill(th.spectrumGradient).frame(width: max(0, w * f), height: 5)
                Circle()
                    .fill(th.panelSolid)
                    .overlay(Circle().strokeBorder(th.violet, lineWidth: 2))
                    .frame(width: dragging ? 14 : 11, height: dragging ? 14 : 11)
                    .shadow(color: Color(hex: 0x281446, alpha: 0.25), radius: 3, x: 0, y: 2)
                    .offset(x: max(0, min(w - 11, w * f - 5.5)))
            }
            .frame(width: w, height: g.size.height, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        dragging = true
                        onSeek(Double(max(0, min(1, v.location.x / w))))
                    }
                    .onEnded { v in
                        onSeek(Double(max(0, min(1, v.location.x / w))))
                        dragging = false
                    }
            )
            .animation(.easeOut(duration: 0.12), value: dragging)
        }
        .frame(height: 13)
    }
}

// MARK: - Drop veil

struct DropVeil: View {
    let th: Theme
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(th.panelSolid.opacity(0.86))
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(th.violet.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(th.spectrumGradient).frame(width: 48, height: 48)
                    Image(systemName: "arrow.up").font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                }
                .shadow(color: Color(hex: 0x8c46dc, alpha: 0.5), radius: 14, x: 0, y: 10)
                .padding(.bottom, 6)
                Text("Let it go.").font(th.serif(38)).foregroundStyle(th.ink)
                Text("I’ll listen and write it down.").font(th.sans(13)).foregroundStyle(th.muted)
            }
        }
    }
}
