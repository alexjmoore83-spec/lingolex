import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }
}

enum SansWeight { case regular, semibold, bold, extrabold }

/// The Lingolex palette — warm editorial surfaces with a vivid spectrum for everything alive.
struct Theme {
    let dark: Bool
    let bg, bg2, ink, ink2, inkSoft, muted, faint: Color
    let panel, panelStrong, panelSolid, paper, paperTop, glass, raised, raisedInk: Color

    let coral = Color(hex: 0xff625c)
    let tangerine = Color(hex: 0xffb347)
    let gold = Color(hex: 0xffd15c)
    let rose = Color(hex: 0xff5fa2)
    let plum = Color(hex: 0xa75cff)
    let violet = Color(hex: 0x7e5cff)
    let iris = Color(hex: 0x4f7dff)
    let sky = Color(hex: 0x2bc9f2)
    let mint = Color(hex: 0x48ecb5)
    let live = Color(hex: 0xff4f5e)

    var line: Color { ink.opacity(dark ? 0.09 : 0.085) }
    var lineStrong: Color { ink.opacity(dark ? 0.18 : 0.15) }

    static let paletteHex: [UInt32] = [0xff625c, 0xffb347, 0xff5fa2, 0xa75cff, 0x4f8cff, 0x2bd0e8, 0x48ecb5, 0xffd15c, 0xff625c]
    var spectrum: [Color] { Theme.paletteHex.map { Color(hex: $0) } }
    var spectrumColors: [Color] { [coral, tangerine, rose, plum, iris, sky, mint, gold, coral] }
    var spectrumGradient: LinearGradient {
        LinearGradient(colors: [coral, Color(hex: 0xff9a4d), rose, plum, iris, Color(hex: 0x2bd0e8)], startPoint: .leading, endPoint: .trailing)
    }
    var softSpectrum: LinearGradient {
        LinearGradient(colors: [coral.opacity(0.16), rose.opacity(0.16), violet.opacity(0.16), sky.opacity(0.16)], startPoint: .leading, endPoint: .trailing)
    }
    var accent: Color { dark ? Color(hex: 0xb79cff) : Color(hex: 0x7e5cff) }

    init(dark: Bool) {
        self.dark = dark
        if dark {
            bg = Color(hex: 0x0b0913); bg2 = Color(hex: 0x120e20); ink = Color(hex: 0xf8f2e9); ink2 = Color(hex: 0xe8e0f2)
            inkSoft = Color(hex: 0xd5cce1); muted = Color(hex: 0xa59db5); faint = Color(hex: 0x726b84)
            panel = Color(hex: 0x191428, alpha: 0.66); panelStrong = Color(hex: 0x191428, alpha: 0.88); panelSolid = Color(hex: 0x17131f)
            paper = Color(hex: 0x161222, alpha: 0.84); paperTop = Color(hex: 0x1d182c, alpha: 0.72); glass = Color.white.opacity(0.07)
            raised = Color(hex: 0xf8f2e9); raisedInk = Color(hex: 0x17131f)
        } else {
            bg = Color(hex: 0xf2ede2); bg2 = Color(hex: 0xe9e1d2); ink = Color(hex: 0x1a1627); ink2 = Color(hex: 0x312b42)
            inkSoft = Color(hex: 0x4d465e); muted = Color(hex: 0x756e82); faint = Color(hex: 0x9d96a9)
            panel = Color(hex: 0xfffcf6, alpha: 0.72); panelStrong = Color(hex: 0xfffcf6, alpha: 0.9); panelSolid = Color(hex: 0xfbf8f1)
            paper = Color(hex: 0xfffefa, alpha: 0.9); paperTop = Color(hex: 0xfaf6ee, alpha: 0.72); glass = Color.white.opacity(0.52)
            raised = Color(hex: 0x1a1627); raisedInk = Color(hex: 0xfffaf2)
        }
    }

    // Typography — Instrument Serif for display, Manrope for interface, JetBrains Mono for metadata.
    func serif(_ size: CGFloat) -> Font { .custom("InstrumentSerif-Regular", fixedSize: size) }
    func serifItalic(_ size: CGFloat) -> Font { .custom("InstrumentSerif-Italic", fixedSize: size) }
    func sans(_ size: CGFloat, _ weight: SansWeight = .regular) -> Font {
        let name: String
        switch weight {
        case .regular: name = "Manrope-Regular"
        case .semibold: name = "Manrope-SemiBold"
        case .bold: name = "Manrope-Bold"
        case .extrabold: name = "Manrope-ExtraBold"
        }
        return .custom(name, fixedSize: size)
    }
    func mono(_ size: CGFloat, _ medium: Bool = false) -> Font {
        .custom(medium ? "JetBrainsMono-Medium" : "JetBrainsMono-Regular", fixedSize: size)
    }
}

// MARK: - Small reusable atoms

struct GlassCard<S: InsettableShape>: ViewModifier {
    let th: Theme
    let shape: S
    let strong: Bool
    let radius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(shape.fill(.ultraThinMaterial))
            .background(shape.fill(th.panelStrong.opacity(th.dark ? 0.72 : 0.62)))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [Color.white.opacity(th.dark ? 0.16 : 0.75), th.line.opacity(0.9)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            ))
            .clipShape(shape)
            .shadow(color: Color(hex: 0x2e1c54).opacity(th.dark ? 0.55 : 0.2), radius: 30, x: 0, y: 22)
            .shadow(color: Color(hex: 0x2e1c54).opacity(th.dark ? 0.3 : 0.06), radius: 4, x: 0, y: 2)
    }
}

extension View {
    func glassCard(_ th: Theme, radius: CGFloat = 30) -> some View {
        modifier(GlassCard(th: th, shape: RoundedRectangle(cornerRadius: radius, style: .continuous), strong: false, radius: radius))
    }
}

struct SpectrumDot: View {
    let th: Theme
    var size: CGFloat = 8
    var body: some View {
        Circle()
            .fill(AngularGradient(colors: th.spectrumColors, center: .center))
            .frame(width: size, height: size)
    }
}

struct Eyebrow: View {
    let th: Theme
    let text: String
    var alt: Bool = false
    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill(alt ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x2bd0e8), th.violet], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(AngularGradient(colors: th.spectrumColors, center: .center)))
                    .frame(width: 7, height: 7)
                Circle()
                    .strokeBorder((alt ? th.iris : th.rose).opacity(0.16), lineWidth: 4)
                    .frame(width: 15, height: 15)
            }
            .frame(width: 15, height: 15)
            Text(text.uppercased())
                .font(th.mono(10, true))
                .tracking(1.5)
                .foregroundStyle(th.muted)
        }
    }
}

/// Round glass icon button used in the top bar and toolbars.
struct IconButton: View {
    let th: Theme
    let system: String
    var help: String = ""
    var active: Bool = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(active ? th.accent : th.inkSoft)
                .frame(width: 36, height: 36)
                .background(Circle().fill(hover ? th.ink.opacity(0.08) : th.glass))
                .overlay(Circle().strokeBorder(th.line, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

/// Pill-shaped metadata label.
struct MetaPill: View {
    let th: Theme
    var system: String? = nil
    let text: String
    var dotColor: Color?
    var liveDot: Bool = false
    @State private var blink = false
    var body: some View {
        HStack(spacing: 6) {
            if let system {
                Image(systemName: system).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(th.muted)
            }
            if let dotColor {
                Circle().fill(dotColor).frame(width: 6.5, height: 6.5)
                    .opacity(liveDot && blink ? 0.35 : 1)
                    .scaleEffect(liveDot && blink ? 0.8 : 1)
            }
            Text(text).font(th.sans(11.5, .semibold)).foregroundStyle(th.inkSoft).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 27)
        .background(Capsule().fill(th.glass))
        .overlay(Capsule().strokeBorder(th.line, lineWidth: 1))
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { blink = true }
        }
    }
}

/// Button that brightens slightly on hover and dims when disabled.
struct SoftButtonStyle: ButtonStyle {
    let th: Theme
    var prominent = false
    var tint: Color?
    func makeBody(configuration: Configuration) -> Body {
        Body(configuration: configuration, th: th, prominent: prominent, tint: tint)
    }
    struct Body: View {
        let configuration: ButtonStyleConfiguration
        let th: Theme
        let prominent: Bool
        let tint: Color?
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(th.sans(12.5, .bold))
                .foregroundStyle(prominent ? th.raisedInk : th.inkSoft)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(prominent ? th.raised : (tint ?? th.ink).opacity(hover && enabled ? 0.11 : 0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(prominent ? Color.clear : th.line, lineWidth: 1)
                )
                .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.38)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.15), value: hover)
        }
    }
}

/// Tiny looping shimmer used for progress and "thinking" states.
struct PulseDot: View {
    let color: Color
    var size: CGFloat = 7
    @State private var on = false
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(on ? 1 : 0.35)
            .scaleEffect(on ? 1.15 : 0.85)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
            }
    }
}
