import SwiftUI
import AppKit

// MARK: - Animated backdrop

/// Slow-drifting spectrum lights behind the frosted panels — drawn on a Canvas so it stays cheap.
struct AuroraBackground: View {
    let th: Theme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let W = size.width, H = size.height
                let full = Path(CGRect(origin: .zero, size: size))
                if th.dark {
                    ctx.fill(full, with: .linearGradient(
                        Gradient(colors: [Color(hex: 0x0a0812), Color(hex: 0x100c1c), Color(hex: 0x0a0d1c)]),
                        startPoint: .zero, endPoint: CGPoint(x: W * 0.4, y: H)))
                    ctx.fill(full, with: .radialGradient(
                        Gradient(colors: [Color(hex: 0x5d42ca, alpha: 0.30), Color(hex: 0x5d42ca, alpha: 0)]),
                        center: CGPoint(x: W * 0.5, y: H * 1.12), startRadius: 0, endRadius: H * 0.7))
                } else {
                    ctx.fill(full, with: .linearGradient(
                        Gradient(colors: [th.bg, th.bg2]),
                        startPoint: .zero, endPoint: CGPoint(x: W * 0.45, y: H)))
                    ctx.fill(full, with: .radialGradient(
                        Gradient(colors: [Color(hex: 0xffbe80, alpha: 0.34), Color(hex: 0xffbe80, alpha: 0)]),
                        center: CGPoint(x: W * 0.48, y: H * 1.15), startRadius: 0, endRadius: H * 0.78))
                }
                let dim: Double = th.dark ? 0.58 : 1.0
                blob(ctx, CGPoint(x: W * (0.04 + 0.035 * sin(t * 0.14)), y: H * (0.08 + 0.04 * cos(t * 0.11))),
                     radius: 290, a: Color(hex: 0xff8e7b), b: Color(hex: 0xff5ca8), alpha: 0.58 * dim)
                blob(ctx, CGPoint(x: W * (0.95 + 0.03 * cos(t * 0.12 + 1)), y: H * (0.08 + 0.05 * sin(t * 0.10 + 0.6))),
                     radius: 270, a: Color(hex: 0x50d8ff), b: Color(hex: 0x6c7bff), alpha: 0.50 * dim)
                blob(ctx, CGPoint(x: W * (0.40 + 0.06 * sin(t * 0.09 + 2)), y: H * (1.0 + 0.05 * cos(t * 0.08 + 1.2))),
                     radius: 250, a: Color(hex: 0xb565ff), b: Color(hex: 0xff7aa8), alpha: 0.44 * dim)
                blob(ctx, CGPoint(x: W * (0.90 + 0.04 * cos(t * 0.13 + 2.4)), y: H * (0.98 + 0.05 * sin(t * 0.11 + 1.9))),
                     radius: 180, a: Color(hex: 0x5cecc2), b: Color(hex: 0x39b8f0), alpha: 0.40 * dim)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func blob(_ ctx: GraphicsContext, _ center: CGPoint, radius: CGFloat, a: Color, b: Color, alpha: Double) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        ctx.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(stops: [
                .init(color: a.opacity(alpha), location: 0),
                .init(color: b.opacity(alpha * 0.8), location: 0.48),
                .init(color: b.opacity(0), location: 1),
            ]),
            center: CGPoint(x: center.x - radius * 0.1, y: center.y - radius * 0.1), startRadius: 0, endRadius: radius))
    }
}

// MARK: - Window plumbing

/// Grabs the hosting NSWindow to set its appearance, title and minimum size.
struct WindowConfigurator: NSViewRepresentable {
    let dark: Bool

    final class Holder { var centered = false }

    func makeCoordinator() -> Holder { Holder() }

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { [weak v] in
            guard let win = v?.window else { return }
            win.title = "Lingolex"
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.isMovableByWindowBackground = true
            win.backgroundColor = .clear
            win.minSize = NSSize(width: 1180, height: 840)
            win.collectionBehavior.insert(.fullScreenPrimary)
            if !context.coordinator.centered {
                context.coordinator.centered = true
                win.setContentSize(NSSize(width: 1360, height: 900))
                win.center()
            }
            apply(win)
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { [weak nsView] in
            guard let win = nsView?.window else { return }
            apply(win)
        }
    }

    private func apply(_ win: NSWindow) {
        let want: NSAppearance.Name = dark ? .darkAqua : .aqua
        if win.appearance?.name != want { win.appearance = NSAppearance(named: want) }
        if win.title != "Lingolex" { win.title = "Lingolex" }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @ObservedObject var model: AppModel
    let th: Theme

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 11) {
                if let img = BrandImage.shared.icon {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: Color(hex: 0x1e0f3c, alpha: 0.45), radius: 9, x: 0, y: 7)
                }
                HStack(spacing: 0) {
                    Text("Lingo").font(th.sans(23, .extrabold)).foregroundStyle(th.ink)
                    Text("lex").font(th.sans(23, .semibold)).foregroundStyle(th.muted)
                }
                .tracking(-1.1)
                Text("BETA")
                    .font(th.sans(9, .extrabold))
                    .tracking(1.3)
                    .foregroundStyle(th.muted)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .overlay(Capsule().strokeBorder(th.lineStrong, lineWidth: 1))
                    .offset(y: -1)
            }
            .padding(.leading, 70)

            HStack(spacing: 5) {
                Text("Every voice,").font(th.sans(13)).foregroundStyle(th.muted)
                Text("understood.").font(th.serifItalic(19)).foregroundStyle(th.ink)
            }
            .padding(.leading, 8)

            Spacer(minLength: 12)

            // On-device chip
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield").font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(th.dark ? Color(hex: 0x6ff0c4) : Color(hex: 0x1b9a78))
                Text("On-device").font(th.sans(12, .bold)).foregroundStyle(th.inkSoft)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(th.glass))
            .overlay(Capsule().strokeBorder(th.line, lineWidth: 1))
            .help("Audio and text never leave this Mac")

            BarIconButton(th: th, system: "clock.arrow.circlepath", help: "History — recent transcripts") {
                model.historyOpen = true
            }
            .overlay(alignment: .topTrailing) {
                if !model.history.isEmpty {
                    Text("\(min(model.history.count, 24))")
                        .font(th.mono(8.5, true))
                        .foregroundStyle(th.raisedInk)
                        .padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15)
                        .background(Capsule().fill(th.raised))
                        .offset(x: 4, y: -3)
                }
            }

            BarIconButton(th: th, system: model.themeDark ? "sun.max.fill" : "moon.stars.fill",
                          help: model.themeDark ? "Switch to light theme" : "Switch to dark theme") {
                model.toggleTheme()
            }

            BarIconButton(th: th, system: "questionmark", help: "Help, shortcuts and credits") {
                model.showHelp = true
            }
        }
        .frame(height: 56)
        .padding(.bottom, 8)
    }
}

final class BrandImage {
    static let shared = BrandImage()
    let icon: NSImage?
    private init() {
        let url = (Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")).appendingPathComponent("BrandIcon.png")
        icon = NSImage(contentsOf: url)
    }
}

struct BarIconButton: View {
    let th: Theme
    let system: String
    var help: String = ""
    var size: CGFloat = 38
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: size < 36 ? 12.5 : 14, weight: .semibold))
                .foregroundStyle(hover ? th.ink : th.inkSoft)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? th.panelStrong : th.glass))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hover ? th.lineStrong : th.line, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

// MARK: - Site footer

struct SiteFoot: View {
    @ObservedObject var model: AppModel
    let th: Theme

    var body: some View {
        HStack(spacing: 16) {
            (Text("Built on ").foregroundStyle(th.muted)
             + Text("tinyasr").foregroundStyle(th.inkSoft).fontWeight(.bold)
             + Text(" — a tiny on-device speech engine. Your voice stays yours.").foregroundStyle(th.muted))
                .font(th.sans(11))
            Spacer(minLength: 10)
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 3).fill(th.spectrumGradient).frame(width: 9, height: 9)
                Text("Lingolex").foregroundStyle(th.inkSoft).fontWeight(.semibold)
                Text("·").opacity(0.5)
                Text("\(model.langVoiceCount) voices across \(model.langPackCount) packs")
                Text("·").opacity(0.5)
                Text("0 bytes uploaded")
            }
            .font(th.sans(11))
            .foregroundStyle(th.muted)
            .lineLimit(1)
            .layoutPriority(1)
        }
        .padding(.horizontal, 8)
        .padding(.top, 11)
    }
}

// MARK: - Press feedback

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.972 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

// MARK: - Control panel (left)

struct ControlPanel: View {
    @ObservedObject var model: AppModel
    let th: Theme
    let compact: Bool

    private var recordEnabled: Bool { model.booted && !model.busy && !model.finishing && !model.starting }
    private var uploadEnabled: Bool { model.booted && !model.recording && !model.busy && !model.finishing && !model.starting }
    private var orbEnabled: Bool { model.booted && (model.recording || (!model.busy && !model.finishing && !model.starting)) }
    private var langEnabled: Bool { model.booted && !model.busy && !model.starting && !model.finishing }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeroCopy(th: th, compact: compact)
            OrbStage(model: model, th: th, enabled: orbEnabled, height: compact ? 228 : 264)
                .padding(.top, compact ? 2 : 4)

            HStack(spacing: 10) {
                RecordButton(th: th, recording: model.recording, enabled: recordEnabled) { model.toggleRecord() }
                GhostButton(th: th, system: "arrow.up", title: "Upload audio", enabled: uploadEnabled) { model.openFilePanel() }
                    .help("Transcribe an audio or video file (⌘O)")
            }
            .padding(.top, compact ? 0 : 2)

            Rectangle().fill(th.line).frame(height: 1)
                .padding(.top, compact ? 14 : 18)
                .padding(.bottom, compact ? 12 : 14)

            LangCard(model: model, th: th, enabled: langEnabled, compact: compact)

            Spacer(minLength: compact ? 8 : 12)

            EngineCard(model: model, th: th)
        }
        .padding(.horizontal, 28)
        .padding(.top, compact ? 22 : 26)
        .padding(.bottom, compact ? 16 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassCard(th, radius: 30)
        .overlay(alignment: .bottomLeading) {
            // soft violet glow in the lower-left corner, as on the web
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x7e5cff, alpha: 0.20), Color(hex: 0x7e5cff, alpha: 0)], center: .center, startRadius: 0, endRadius: 140))
                .frame(width: 280, height: 280)
                .offset(x: -120, y: 40)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

struct HeroCopy: View {
    let th: Theme
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(th: th, text: "Multilingual voice studio")
                .padding(.bottom, compact ? 8 : 11)

            VStack(alignment: .leading, spacing: compact ? -7 : -8) {
                Text("Speak freely.")
                    .font(th.serif(compact ? 46 : 54))
                    .foregroundStyle(th.ink)
                Text("We’ll follow.")
                    .font(th.serifItalic(compact ? 46 : 54))
                    .foregroundStyle(LinearGradient(colors: [th.coral, Color(hex: 0xff8a4d), th.rose, th.plum, th.iris, Color(hex: 0x2bc9f2)], startPoint: .leading, endPoint: .trailing))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, compact ? 0 : 9)

            if !compact {
                Text("Live transcription in 75+ languages, detected while you speak. No accounts, no uploads, no trace left behind.")
                    .font(th.sans(13))
                    .foregroundStyle(th.muted)
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 340, alignment: .leading)
            }
        }
    }
}

// MARK: - Orb

struct OrbStage: View {
    @ObservedObject var model: AppModel
    let th: Theme
    let enabled: Bool
    let height: CGFloat
    @State private var hover = false
    @State private var pressed = false

    private var orbLabel: String {
        if model.starting { return "Cancel starting the microphone" }
        return model.recording ? "Stop recording" : "Start recording"
    }

    var body: some View {
        ZStack {
            OrbCanvas(th: th, state: model.orbState, meter: model.level, hover: hover && enabled, pressed: pressed && enabled)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button {
                model.toggleRecord()
            } label: {
                Color.clear
                    .frame(width: 196, height: 196)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .onHover { h in
                hover = h
                if h && enabled { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if enabled { pressed = true } }
                    .onEnded { _ in pressed = false }
            )
            .help("\(orbLabel) (Space)")

            VStack {
                Spacer(minLength: 0)
                OrbReadout(th: th, state: model.orbState, text: model.orbText, booted: model.booted)
            }
            .allowsHitTesting(false)
        }
        .frame(height: height)
        .onChange(of: enabled) { _, on in if !on { hover = false; pressed = false } }
        .onChange(of: model.orbState) { _, _ in pressed = false }
    }
}

struct OrbReadout: View {
    let th: Theme
    let state: OrbState
    let text: String
    let booted: Bool

    @State private var blink = false

    private var dot: (Color, Bool) {
        switch state {
        case .recording: return (th.live, true)
        case .loading, .processing: return (th.tangerine, true)
        case .idle: return (booted ? Color(hex: 0x23b98c) : th.faint, false)
        case .error: return (th.live, false)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                if dot.1 && state == .recording {
                    Circle().fill(th.live.opacity(0.18)).frame(width: 15, height: 15)
                }
                Circle().fill(dot.0).frame(width: 7, height: 7)
                    .opacity(dot.1 && blink ? 0.4 : 1)
                    .scaleEffect(dot.1 && blink ? 0.8 : 1)
            }
            .frame(width: 15, height: 15)
            Text(text)
                .font(th.sans(12, .semibold))
                .foregroundStyle(th.inkSoft)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(Capsule().fill(th.dark ? Color(hex: 0x1b1630, alpha: 0.95) : Color(hex: 0xfffcf6, alpha: 0.95)))
        .overlay(Capsule().strokeBorder(th.line, lineWidth: 1))
        .shadow(color: Color(hex: 0x20123e, alpha: th.dark ? 0.5 : 0.18), radius: 12, x: 0, y: 8)
        .padding(.horizontal, 4)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) { blink = true }
        }
    }
}

/// The living centrepiece: rotating spectrum ring, halo, orbiting glyphs and 76 voice bars.
struct OrbCanvas: View {
    let th: Theme
    let state: OrbState
    @ObservedObject var meter: LevelMeter
    let hover: Bool
    let pressed: Bool

    private static let palette: [(Double, Double, Double)] = [
        (255, 98, 92), (255, 179, 71), (255, 95, 162), (167, 92, 255), (79, 140, 255),
        (43, 201, 242), (72, 236, 181), (255, 209, 92), (255, 98, 92),
    ]
    private static let glyphs: [(String, UInt32)] = [
        ("A", 0xe24b6f), ("あ", 0x7e5cff), ("ض", 0xc16a1d), ("ж", 0x2b9dcc),
        ("ñ", 0xdd4a85), ("한", 0x2aa583), ("ह", 0xdc7a24), ("Ω", 0x6d6be0),
    ]

    private static func paletteAt(_ f: Double) -> (Double, Double, Double) {
        let n = Double(palette.count - 1)
        let x = (((f.truncatingRemainder(dividingBy: 1)) + 1).truncatingRemainder(dividingBy: 1)) * n
        let i = min(palette.count - 2, Int(floor(x)))
        let k = x - Double(i)
        let a = palette[i], b = palette[i + 1]
        return (a.0 + (b.0 - a.0) * k, a.1 + (b.1 - a.1) * k, a.2 + (b.2 - a.2) * k)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { ctx, size in
                draw(&ctx, size, timeline.date.timeIntervalSinceReferenceDate)
            }
        }
        .allowsHitTesting(false)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: TimeInterval) {
        let s = min(size.height / 300.0, 1.15)
        let cx = size.width / 2, cy = size.height / 2
        let c = CGPoint(x: cx, y: cy)
        let rec = state == .recording
        let busy = state == .loading || state == .processing
        let level = rec ? meter.level : 0

        // Orbits
        let orbit2 = CGRect(x: cx - 148 * s, y: cy - 148 * s, width: 296 * s, height: 296 * s)
        ctx.stroke(Path(ellipseIn: orbit2), with: .color(th.line), lineWidth: 1)
        let orbit1 = CGRect(x: cx - 118 * s, y: cy - 118 * s, width: 236 * s, height: 236 * s)
        ctx.opacity = 0.8
        ctx.stroke(Path(ellipseIn: orbit1), with: .color(th.lineStrong), style: StrokeStyle(lineWidth: 1, dash: [4.5 * s, 7 * s], dashPhase: CGFloat(t * 6)))
        ctx.opacity = 1

        // Glyph ring
        let gr = 136 * s
        let dotR = 14 * s
        for (i, g) in Self.glyphs.enumerated() {
            let ang = (22.0 + Double(i) * 45.0) * .pi / 180.0
            let p = CGPoint(x: cx + sin(ang) * gr, y: cy - cos(ang) * gr)
            let bob = 0.62 + 0.38 * (0.5 + 0.5 * sin(t * 1.12 - Double(i) * 0.7))
            let rect = CGRect(x: p.x - dotR, y: p.y - dotR, width: dotR * 2, height: dotR * 2)
            ctx.opacity = bob
            ctx.fill(Path(ellipseIn: rect), with: .color(th.dark ? Color.white.opacity(0.07) : Color.white.opacity(0.55)))
            ctx.stroke(Path(ellipseIn: rect), with: .color(th.line), lineWidth: 1)
            let col = Color(hex: g.1)
            ctx.draw(Text(g.0).font(.system(size: 12 * s, weight: .heavy)).foregroundStyle(th.dark ? col : col),
                     at: p, anchor: .center)
            ctx.opacity = 1
        }

        // 76 voice bars
        let bars = 76
        let r0: CGFloat = 85 * s
        for i in 0..<bars {
            let f = Double(i) / Double(bars)
            let ang = f * .pi * 2 - .pi / 2
            let wob = 0.5 + 0.5 * sin(ang * 5 + t * 1.5) * cos(ang * 3 - t * 1.05)
            let idle = 0.18 + 0.14 * wob + 0.05 * sin(t * 0.8 + ang * 2)
            let amp: Double
            if rec {
                amp = min(1.15, 0.16 + 0.1 * wob + level * (0.32 + 0.78 * pow(max(0, wob), 0.8)) * 1.15)
            } else if busy {
                amp = min(1.15, 0.2 + 0.16 * wob + 0.06 * sin(t * 2.4 + ang * 3))
            } else {
                amp = idle
            }
            let len = (3.5 + amp * (rec ? 38 : busy ? 22 : 15)) * s
            let ca = cos(ang), sa = sin(ang)
            let pc = Self.paletteAt(f)
            let alpha: Double = rec ? 0.78 + 0.2 * min(amp, 1) : (busy ? 0.66 + 0.2 * wob : 0.55 + 0.2 * wob)
            let col = Color(.sRGB, red: pc.0 / 255, green: pc.1 / 255, blue: pc.2 / 255, opacity: alpha)
            var path = Path()
            path.move(to: CGPoint(x: cx + ca * r0, y: cy + sa * r0))
            path.addLine(to: CGPoint(x: cx + ca * (r0 + len), y: cy + sa * (r0 + len)))
            ctx.stroke(path, with: .color(col), style: StrokeStyle(lineWidth: (rec ? 2.6 + min(amp, 1) * 0.8 : 2.2) * s, lineCap: .round))
        }
        if rec {
            let rr = (r0 / s - 7 + level * 2) * s
            let ringRect = CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2)
            ctx.stroke(Path(ellipseIn: ringRect), with: .color(th.dark ? Color.white.opacity(0.13) : Color(hex: 0x5a3296, alpha: 0.10)), lineWidth: 1.2)
        }

        // Orb scale on hover / press
        let os: CGFloat = pressed ? 0.97 : (hover ? 1.035 : 1.0)
        let k = s * os

        // Halo
        let haloD: CGFloat = 198 * k
        let haloRect = CGRect(x: cx - haloD / 2, y: cy - haloD / 2, width: haloD, height: haloD)
        let haloOpacity: Double = rec ? 0.95 : (busy ? 0.9 : 0.62)
        let haloDegPerSec: Double = rec ? 112.5 : (busy ? 138.0 : 22.5)
        let haloAngle = Angle(degrees: (t * haloDegPerSec).truncatingRemainder(dividingBy: 360))
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 20 * k))
            layer.opacity = haloOpacity
            layer.fill(Path(ellipseIn: haloRect), with: .conicGradient(Gradient(colors: th.spectrumColors), center: c, angle: haloAngle))
        }

        // Rainbow ring
        let ringD: CGFloat = 150 * k
        let ringRect = CGRect(x: cx - ringD / 2, y: cy - ringD / 2, width: ringD, height: ringD)
        let ringDegPerSec: Double = rec ? 150 : (busy ? 130 : 40)
        let ringAngle = Angle(degrees: (t * ringDegPerSec).truncatingRemainder(dividingBy: 360))
        let ringShade = GraphicsContext.Shading.conicGradient(Gradient(colors: th.spectrumColors), center: c, angle: ringAngle)
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: Color(hex: 0x3e218a, alpha: th.dark ? 0.55 : 0.42), radius: 18 * k, x: 0, y: 14 * k))
            layer.fill(Path(ellipseIn: ringRect), with: ringShade)
        }

        // Frosted inner ring
        let innerD: CGFloat = 146 * k
        let innerRect = CGRect(x: cx - innerD / 2, y: cy - innerD / 2, width: innerD, height: innerD)
        let innerColors: [Color] = th.dark
            ? [Color.white.opacity(0.22), Color.white.opacity(0.09), Color.white.opacity(0.05)]
            : [Color.white.opacity(0.97), Color.white.opacity(0.72), Color.white.opacity(0.58)]
        ctx.fill(Path(ellipseIn: innerRect), with: .linearGradient(
            Gradient(colors: innerColors),
            startPoint: CGPoint(x: cx - innerD * 0.32, y: cy - innerD * 0.44),
            endPoint: CGPoint(x: cx + innerD * 0.3, y: cy + innerD * 0.44)))
        ctx.stroke(Path(ellipseIn: innerRect), with: .color(Color.white.opacity(th.dark ? 0.14 : 0.55)), lineWidth: 1)

        // Glass sheen
        let glassD: CGFloat = 126 * k
        let glassRect = CGRect(x: cx - glassD / 2, y: cy - glassD / 2, width: glassD, height: glassD)
        ctx.drawLayer { layer in
            layer.clip(to: Path(ellipseIn: glassRect))
            let gc = CGPoint(x: cx - glassD * 0.18, y: cy - glassD * 0.28)
            layer.fill(Path(glassRect), with: .radialGradient(
                Gradient(colors: [Color.white.opacity(th.dark ? 0.16 : 0.6), Color.white.opacity(0)]),
                center: gc, startRadius: 0, endRadius: glassD * 0.5))
        }

        // Face
        let pulse: CGFloat = rec ? 1.0 + 0.05 * (0.5 - 0.5 * cos(t * 2 * .pi / 1.7)) : 1.0
        let faceD: CGFloat = 98 * k * pulse
        let faceRect = CGRect(x: cx - faceD / 2, y: cy - faceD / 2, width: faceD, height: faceD)
        ctx.drawLayer { layer in
            if rec {
                layer.addFilter(.shadow(color: Color(hex: 0xeb3c78, alpha: 0.55), radius: 22 * k, x: 0, y: 12 * k))
                layer.fill(Path(ellipseIn: faceRect), with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xff6a63), Color(hex: 0xff4f9b), Color(hex: 0x9b5cff), Color(hex: 0x4f7dff)]),
                    startPoint: CGPoint(x: faceRect.minX, y: faceRect.minY), endPoint: CGPoint(x: faceRect.maxX, y: faceRect.maxY)))
            } else {
                layer.addFilter(.shadow(color: Color(hex: 0x190c36, alpha: 0.5), radius: 14 * k, x: 0, y: 12 * k))
                layer.fill(Path(ellipseIn: faceRect), with: .radialGradient(
                    Gradient(stops: [
                        .init(color: Color(hex: 0x40345c), location: 0),
                        .init(color: Color(hex: 0x221a37), location: 0.48),
                        .init(color: Color(hex: 0x130e20), location: 1),
                    ]),
                    center: CGPoint(x: cx - faceD * 0.2, y: cy - faceD * 0.3), startRadius: 0, endRadius: faceD * 0.95))
            }
        }
        // Face top highlight
        let hlRect = CGRect(x: cx - faceD / 2 + 1, y: cy - faceD / 2 + 1, width: faceD - 2, height: faceD - 2)
        ctx.stroke(Path(ellipseIn: hlRect), with: .color(Color.white.opacity(rec ? 0.34 : 0.2)), lineWidth: 1)

        // Icon
        let ink = Color(hex: 0xfffaf2)
        if rec {
            let sq: CGFloat = 21 * k * pulse
            let r = CGRect(x: cx - sq / 2, y: cy - sq / 2, width: sq, height: sq)
            ctx.fill(Path(roundedRect: r, cornerRadius: 5.5 * k), with: .color(ink))
        } else if busy {
            let lr: CGFloat = 15 * k
            let lRect = CGRect(x: cx - lr, y: cy - lr, width: lr * 2, height: lr * 2)
            ctx.stroke(Path(ellipseIn: lRect), with: .color(Color.white.opacity(0.22)), lineWidth: 2.8 * k)
            var arc = Path()
            let a0 = (t * 5.2).truncatingRemainder(dividingBy: .pi * 2)
            arc.addArc(center: c, radius: lr, startAngle: Angle(radians: a0), endAngle: Angle(radians: a0 + 1.55 * .pi), clockwise: false)
            ctx.stroke(arc, with: .color(Color.white.opacity(0.95)), style: StrokeStyle(lineWidth: 2.8 * k, lineCap: .round))
        } else {
            // Microphone drawn by hand so it stays crisp at any scale
            let mw = 11.5 * k, mh = 21 * k
            let cap = CGRect(x: cx - mw / 2, y: cy - 16.5 * k, width: mw, height: mh)
            ctx.stroke(Path(roundedRect: cap, cornerRadius: mw / 2), with: .color(ink), lineWidth: 2.5 * k)
            let arcR = 10.5 * k
            var cradle = Path()
            cradle.addArc(center: CGPoint(x: cx, y: cy - 1.5 * k), radius: arcR, startAngle: .degrees(4), endAngle: .degrees(176), clockwise: false)
            ctx.stroke(cradle, with: .color(ink), style: StrokeStyle(lineWidth: 2.5 * k, lineCap: .round))
            var stem = Path()
            stem.move(to: CGPoint(x: cx, y: cy + 9.0 * k))
            stem.addLine(to: CGPoint(x: cx, y: cy + 15.5 * k))
            stem.move(to: CGPoint(x: cx - 6.5 * k, y: cy + 15.5 * k))
            stem.addLine(to: CGPoint(x: cx + 6.5 * k, y: cy + 15.5 * k))
            ctx.stroke(stem, with: .color(ink), style: StrokeStyle(lineWidth: 2.5 * k, lineCap: .round))
        }
    }
}

// MARK: - Buttons

struct RecordButton: View {
    let th: Theme
    let recording: Bool
    let enabled: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(recording ? AnyShapeStyle(Color.white.opacity(0.24)) : AnyShapeStyle(th.spectrumGradient))
                        .frame(width: 22, height: 22)
                    if recording {
                        RoundedRectangle(cornerRadius: 2).fill(Color.white).frame(width: 9, height: 9)
                    } else {
                        Image(systemName: "mic.fill").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                    }
                }
                Text(recording ? "Stop recording" : "Start recording")
                    .font(th.sans(13, .bold))
                    .lineLimit(1)
                    .foregroundStyle(recording || hover ? Color.white : th.raisedInk)
                if !recording {
                    Text("Space")
                        .font(th.mono(9.5, true))
                        .foregroundStyle(hover ? Color.white.opacity(0.9) : th.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Color.white.opacity(0.2) : th.ink.opacity(0.06)))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .frame(maxWidth: .infinity)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous).fill(th.raised)
                    if recording {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: 0xff5b67), Color(hex: 0xff4f9b), Color(hex: 0x9d58ff)], startPoint: .leading, endPoint: .trailing))
                    } else {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: 0xff625c), Color(hex: 0xff8a4d), Color(hex: 0xff5fa2), Color(hex: 0xa75cff)], startPoint: .leading, endPoint: .trailing))
                            .opacity(hover ? 1 : 0)
                    }
                }
            )
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(recording ? Color.clear : th.line, lineWidth: 1))
            .shadow(color: recording ? Color(hex: 0xf04687, alpha: 0.5) : Color(hex: 0x1a1627, alpha: th.dark ? 0 : 0.22), radius: 16, x: 0, y: 10)
            .opacity(enabled ? 1 : 0.42)
            .animation(.easeOut(duration: 0.2), value: hover)
            .animation(.easeOut(duration: 0.22), value: recording)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .onHover { hover = $0 }
        .help(recording ? "Stop recording and write it down (Space)" : "Start recording (Space)")
    }
}

struct GhostButton: View {
    let th: Theme
    let system: String
    let title: String
    var enabled = true
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: system).font(.system(size: 12.5, weight: .bold))
                Text(title).font(th.sans(13, .bold)).lineLimit(1)
            }
            .foregroundStyle(hover && enabled ? th.ink : th.inkSoft)
            .padding(.horizontal, 15)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(hover && enabled ? th.panelStrong : th.glass))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(hover && enabled ? th.lineStrong : th.line, lineWidth: 1))
            .opacity(enabled ? 1 : 0.42)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .fixedSize(horizontal: true, vertical: false)
        .onHover { hover = $0 }
    }
}

/// Compact toolbar button used in the transcript header.
struct ToolButton: View {
    let th: Theme
    let system: String
    let title: String
    var active = false
    var prominent = false
    var enabled = true
    var showChevron = false
    var help = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: system).font(.system(size: 12, weight: .bold))
                Text(title).font(th.sans(12.5, .bold)).lineLimit(1)
                if showChevron {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .heavy)).opacity(0.75)
                }
            }
            .foregroundStyle(active || prominent ? th.raisedInk : (hover && enabled ? th.ink : th.inkSoft))
            .padding(.horizontal, 13)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(active || prominent ? th.raised : (hover && enabled ? th.panelStrong : th.glass))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(active || prominent ? Color.clear : (hover && enabled ? th.lineStrong : th.line), lineWidth: 1)
            )
            .shadow(color: Color(hex: 0x1a1627, alpha: (active || prominent) && enabled ? (th.dark ? 0.25 : 0.2) : 0), radius: 12, x: 0, y: 8)
            .opacity(enabled ? 1 : 0.38)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .onHover { hover = $0 }
        .help(help)
        .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - Language card + LID panel

struct LangCard: View {
    @ObservedObject var model: AppModel
    let th: Theme
    let enabled: Bool
    let compact: Bool
    @State private var hover = false

    private var manual: Bool { !model.auto }

    private var statusText: String { manual ? "Chosen by you" : "Auto-detect" }
    private var titleText: String { manual ? model.langLabel(model.selection.lang) : "Auto-detect" }

    private var subtitle: String {
        if manual, let p = model.selectedPack {
            let label = model.langLabel(model.selection.lang)
            let native = model.langNative(model.selection.lang)
            return "Model: \(p.name)" + ((native != nil && native != label) ? " · \(native!)" : "")
        }
        if model.recording, let cur = model.currentLang {
            return "Listening in \(model.langLabel(cur)) — I’ll follow if you switch"
        }
        if let l = model.lastLid, !l.top.isEmpty {
            let known = model.registry.lid[l.lang] != nil
            return "Last heard: \(model.langLabel(l.lang)) · \(Int((l.p * 100).rounded()))% sure" + (known ? "" : " (not bundled)")
        }
        return "I’ll work out what you’re speaking"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LANGUAGE")
                    .font(th.mono(10, true)).tracking(1.5).foregroundStyle(th.muted)
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(th.spectrumGradient).frame(width: 6, height: 6)
                    Text(statusText).font(th.sans(11, .bold)).foregroundStyle(th.inkSoft)
                }
            }

            Button { model.langModalOpen = true } label: {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: 0xff625c), Color(hex: 0xff5fa2), Color(hex: 0x8d5cff), Color(hex: 0x2bc9f2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 36, height: 36)
                            .shadow(color: Color(hex: 0xa046dc, alpha: 0.4), radius: 8, x: 0, y: 6)
                        Image(systemName: manual ? "character.bubble.fill" : "sparkles")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(titleText).font(th.sans(14, .bold)).foregroundStyle(th.ink).lineLimit(1)
                        Text(subtitle).font(th.sans(11.5)).foregroundStyle(th.muted).lineLimit(1).truncationMode(.tail)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(th.muted)
                }
                .padding(.horizontal, 11)
                .frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(hover && enabled ? th.panelStrong : th.glass))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(hover && enabled ? th.lineStrong : th.line, lineWidth: 1))
                .opacity(enabled ? (hover ? 1 : 0.92) : 0.65)
                .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .disabled(!enabled)
            .onHover { hover = $0 }
            .help("Choose a language, or let Lingolex detect it (⌘K)")

            if let lid = model.lastLid, !lid.top.isEmpty, model.auto {
                LidPanel(lid: lid, th: th, registry: model.registry, limit: compact ? 2 : 3)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.22), value: model.lastLid)
        .animation(.easeOut(duration: 0.2), value: model.auto)
    }
}

struct LidPanel: View {
    let lid: LidDisplay
    let th: Theme
    let registry: Registry
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lid.sure ? "Sounds like \(ModelsHelper.label(lid.lang, registry))" : "Listening for clues…")
                    .font(th.sans(11, .bold)).foregroundStyle(th.inkSoft)
                Spacer(minLength: 6)
                Text("\(String(format: "%.1f", lid.sec))s speech · \(Int((lid.p * 100).rounded()))% sure")
                    .font(th.mono(9.5)).foregroundStyle(th.muted).lineLimit(1)
            }
            ForEach(Array(lid.top.prefix(limit).enumerated()), id: \.offset) { i, hit in
                HStack(spacing: 9) {
                    Text(ModelsHelper.label(hit.lang, registry))
                        .font(th.sans(11, i == 0 ? .extrabold : .semibold))
                        .foregroundStyle(i == 0 ? th.ink : th.inkSoft)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(width: 84, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(th.ink.opacity(0.09))
                            Capsule()
                                .fill(i == 0 ? AnyShapeStyle(th.spectrumGradient) : AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x8d88a2), Color(hex: 0xaca6c0)], startPoint: .leading, endPoint: .trailing)))
                                .frame(width: max(4, g.size.width * CGFloat(max(0.02, min(1, hit.p)))))
                        }
                    }
                    .frame(height: 5)
                    Text("\(Int((hit.p * 100).rounded()))%")
                        .font(th.mono(9.5, i == 0)).foregroundStyle(i == 0 ? th.ink : th.muted)
                        .frame(width: 34, alignment: .trailing)
                }
                .frame(height: 14)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(th.glass))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(th.line, lineWidth: 1))
        .animation(.easeOut(duration: 0.45), value: lid)
    }
}

/// Tiny shim so the view layer and the store name the label helper the same way.
enum ModelsHelper {
    static func label(_ code: String, _ registry: Registry?) -> String {
        langLabel(code, registry: registry)
    }
}

// MARK: - Engine status card

struct EngineCard: View {
    @ObservedObject var model: AppModel
    let th: Theme
    @State private var blink = false

    private var light: (Color, Bool) {
        if let _ = model.bootError { return (th.live, false) }
        if model.orbState == .recording { return (th.live, true) }
        if model.orbState == .loading || model.orbState == .processing || model.busy || model.starting || model.finishing { return (th.tangerine, true) }
        if model.booted { return (Color(hex: 0x27c091), false) }
        return (th.faint, true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    Circle().fill(light.0.opacity(0.16)).frame(width: 15, height: 15).opacity(light.1 ? 1 : (model.booted ? 1 : 0))
                    Circle().fill(light.0).frame(width: 7, height: 7).opacity(light.1 && blink ? 0.35 : 1)
                }
                .frame(width: 15, height: 15)
                Text(model.engineText)
                    .font(th.sans(11.5, .semibold))
                    .foregroundStyle(th.muted)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                if model.booted {
                    Text("\(model.engine.threads) THREADS")
                        .font(th.mono(9.5)).foregroundStyle(th.faint).tracking(0.3).lineLimit(1)
                }
            }
            if let p = model.fileProgress {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(th.ink.opacity(0.08))
                        Capsule().fill(th.spectrumGradient).frame(width: max(6, g.size.width * CGFloat(max(0, min(1, p)))))
                    }
                }
                .frame(height: 3)
                .animation(.easeOut(duration: 0.22), value: p)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { blink = true }
        }
    }
}
