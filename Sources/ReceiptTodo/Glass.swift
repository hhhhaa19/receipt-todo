import SwiftUI
import AppKit

// MARK: - Style

/// Opaque paper sheet, or frosted glass that lets the wallpaper show through.
enum WidgetStyle: String, Codable, CaseIterable {
    case paper, glass, blend, vibrant
    var label: String {
        switch self {
        case .paper: return "纸张 Paper"
        case .glass: return "玻璃 Glass"
        case .blend: return "融合 Blend"
        case .vibrant: return "融合·系统 Vibrant (测试)"
        }
    }
}

/// How a glass sheet is drawn. Lives on `Theme` (nil = paper).
struct GlassLook: Equatable {
    var dark: Bool               // dark material + light ink, or light material + dark ink
    var material: NSVisualEffectView.Material
    var veil: Double             // white / black wash over the blur, sized for contrast
    var tint: Color              // wallpaper colour wash
    var tintOpacity: Double
    /// 融合: no sheet at all, only a whisper of blur; text carries its own halo.
    var blend = false
    var halo: Color = .clear
    var haloOpacity: Double = 0
    /// 融合·系统: the whole widget is drawn with AppKit vibrancy (see VibrantContainer).
    var vibrant = false
}

// MARK: - Behind-window blur masked to a shape

/// NSVisualEffectView (behind-window blending) masked to an arbitrary SwiftUI shape.
/// The mask is an image, which is what the window server honours for backdrop blur.
struct GlassBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let dark: Bool
    let shape: (CGRect) -> Path
    var alpha: CGFloat = 1

    final class View: NSVisualEffectView {
        var shape: ((CGRect) -> Path)?
        var maskKey = ""
        override func layout() {
            super.layout()
            updateMask()
        }
        func updateMask(force: Bool = false) {
            guard let shape, bounds.width > 1, bounds.height > 1 else { return }
            let key = "\(Int(bounds.width))x\(Int(bounds.height))"
            if key == maskKey && !force { return }
            maskKey = key
            let path = shape(CGRect(origin: .zero, size: bounds.size)).cgPath
            maskImage = NSImage(size: bounds.size, flipped: true) { _ in
                guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
                ctx.setFillColor(.black)
                ctx.addPath(path)
                ctx.fillPath()
                return true
            }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }   // never steal clicks from SwiftUI
    }

    func makeNSView(context: Context) -> View {
        let v = View()
        v.blendingMode = .behindWindow
        v.state = .active
        v.isEmphasized = false
        return v
    }

    func updateNSView(_ v: View, context: Context) {
        v.material = material
        v.alphaValue = alpha
        v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        v.shape = shape
        v.updateMask(force: true)
    }
}

// MARK: - Sheet fill (paper or glass)

/// Background of one receipt strip: the paper texture, or frosted glass in the
/// same silhouette. `solid` swaps the blur for an opaque look-alike (used while a
/// strip is torn off and falling, where a backdrop blur can't follow the 3D transform).
struct SheetFill<S: Shape>: View {
    let theme: Theme
    let kraft: Bool
    let seed: UInt64
    let shape: S
    var solid = false

    var body: some View {
        if let g = theme.glass, g.vibrant {
            // No sheet: the system blends the strokes and text with the live backdrop.
            ZStack {
                if solid { theme.paper.opacity(0.85).clipShape(shape) }
                shape.stroke(Color.primary.opacity(0.35), lineWidth: 0.6)
            }
        } else if let g = theme.glass, g.blend {
            ZStack {
                if solid {
                    theme.paper.opacity(0.85)   // falling strip: no backdrop blur possible
                } else {
                    GlassBlur(material: .underWindowBackground, dark: g.dark, shape: { shape.path(in: $0) }, alpha: 0.45)
                }
            }
            .clipShape(shape)
            .overlay(shape.stroke(theme.ink.opacity(0.22), lineWidth: 0.5))
        } else if let g = theme.glass {
            ZStack {
                if solid {
                    theme.paper
                } else {
                    GlassBlur(material: g.material, dark: g.dark) { shape.path(in: $0) }
                    (g.dark ? Color.black : Color.white).opacity(g.veil)
                }
                g.tint.opacity(g.tintOpacity)
                // soft top light, like the macOS widget sheen
                LinearGradient(colors: [.white.opacity(g.dark ? 0.06 : 0.12), .clear],
                               startPoint: .top, endPoint: .center)
            }
            .clipShape(shape)
            .overlay(shape.stroke(Color.white.opacity(g.dark ? 0.16 : 0.38), lineWidth: 0.6))
        } else {
            PaperFill(theme: theme, kraft: kraft, seed: seed).clipShape(shape)
        }
    }
}

// MARK: - Glass theme

extension Theme {
    /// Colours for a glass sheet over the given wallpaper region. Ink is dark or
    /// light depending on how bright the region is; the veil over the blur is
    /// raised until ink reaches 7:1 against the region's darkest (or lightest)
    /// sizeable colour, so faint text stays ≥ 4.5:1 too.
    static func glass(_ p: WallpaperPalette?, tint: Bool, newspaper: Bool) -> Theme {
        let mean = p?.mean ?? RGB(0.8, 0.8, 0.8)
        // The newspaper floats over arbitrary windows, so it is always light and well veiled.
        let dark = !newspaper && mean.luminance < 0.22
        let worst = dark ? (p?.light ?? mean) : (p?.dark ?? mean)
        let tintRGB = p?.dominant ?? mean
        let tintOpacity = tint && p != nil ? (newspaper ? 0.14 : 0.22) : 0
        let inkRGB = dark ? RGB(0.965, 0.96, 0.95) : RGB(0.09, 0.09, 0.11)

        // Rough model of what ends up behind the text: material frosting, veil, tint.
        func backdrop(_ base: RGB, veil: Double) -> RGB {
            let frosted = base.mix(dark ? RGB(0.12, 0.12, 0.13) : RGB(0.93, 0.93, 0.94), 0.35)
            let veiled = frosted.mix(dark ? RGB(0, 0, 0) : RGB(1, 1, 1), veil)
            return veiled.mix(tintRGB, tintOpacity)
        }
        var veil = newspaper ? 0.45 : 0.12
        let target = newspaper ? 9.0 : 7.0
        while inkRGB.contrast(backdrop(worst, veil: veil)) < target, veil < 0.9 { veil += 0.04 }
        let bg = backdrop(mean, veil: veil)
        let worstBg = backdrop(worst, veil: veil)

        // Stamp / accent: accent hue, pushed darker (light glass) or lighter (dark glass) until ≥ 4.5:1.
        let a = (p?.accent ?? RGB(0.78, 0.25, 0.22)).hsv
        var v = dark ? max(a.v, 0.7) : min(a.v, 0.62)
        let s = min(max(a.s, 0.5), dark ? 0.7 : 0.85)
        var stamp = RGB(h: a.h, s: s, v: v)
        while stamp.contrast(worstBg) < 4.5, v > 0.08, v < 1 {
            v += dark ? 0.03 : -0.03
            stamp = RGB(h: a.h, s: dark ? max(0.25, s - 0.02) : s, v: min(1, v))
            if dark && v >= 1 { break }
        }

        return Theme(paper: bg.color, paperShade: bg.color, ink: inkRGB.color,
                     faint: inkRGB.color.opacity(dark ? 0.7 : 0.68), stamp: stamp.color,
                     speck: .clear,
                     glass: GlassLook(dark: dark, material: dark ? .hudWindow : .popover, veil: veil,
                                      tint: tintRGB.color, tintOpacity: tintOpacity))
    }
}

extension Theme {
    /// 融合: the wallpaper shows through almost untouched. Ink is light or dark
    /// from the region's luminance, and each glyph gets a soft halo in the
    /// opposite tone. The halo is strengthened until ink reaches 4.5:1 against
    /// the region's worst sizeable colour as seen through the halo.
    static func blend(_ p: WallpaperPalette?) -> Theme {
        let mean = p?.mean ?? RGB(0.7, 0.7, 0.7)
        let darkInk = RGB(0.07, 0.07, 0.08), lightInk = RGB(0.98, 0.975, 0.965)
        // Pick the ink that already reads better on the average colour.
        let dark = lightInk.contrast(mean) > darkInk.contrast(mean)   // dark = "dark backdrop, light ink"
        let ink = dark ? lightInk : darkInk
        let haloRGB = dark ? RGB(0, 0, 0) : RGB(1, 1, 1)
        let worst = dark ? (p?.light ?? mean) : (p?.dark ?? mean)
        var halo = 0.35
        while ink.contrast(worst.mix(haloRGB, halo * 0.6)) < 4.5, halo < 1 { halo += 0.05 }
        let localBg = mean.mix(haloRGB, halo * 0.6)

        let a = (p?.accent ?? RGB(0.78, 0.25, 0.22)).hsv
        var v = dark ? 0.85 : 0.5
        var sat = min(max(a.s, 0.55), 0.85)
        var stamp = RGB(h: a.h, s: sat, v: v)
        let stampBg = worst.mix(haloRGB, halo * 0.6)
        // Darker (or lighter) first; on a dark backdrop, once at full brightness, pale it.
        while stamp.contrast(stampBg) < 4.5, v > 0.05, sat > 0.1 {
            if dark { if v < 1 { v = min(1, v + 0.03) } else { sat -= 0.05 } } else { v -= 0.03 }
            stamp = RGB(h: a.h, s: sat, v: v)
        }
        return Theme(paper: localBg.color, paperShade: localBg.color, ink: ink.color,
                     faint: ink.color.opacity(0.8), stamp: stamp.color, speck: .clear,
                     glass: GlassLook(dark: dark, material: .underWindowBackground, veil: 0,
                                      tint: .clear, tintOpacity: 0, blend: true,
                                      halo: haloRGB.color, haloOpacity: halo))
    }
}

extension Theme {
    /// 融合·系统: ink is the semantic label colour, which AppKit vibrancy blends
    /// with what is behind the window (plus-darker on light, plus-lighter on dark).
    /// Only the light/dark choice comes from the wallpaper; the stamp keeps the
    /// accent hue, adjusted to 4.5:1 against the region's worst colour.
    static func vibrant(_ p: WallpaperPalette?) -> Theme {
        let b = Theme.blend(p), g0 = b.glass!
        let mean = p?.mean ?? RGB(0.7, 0.7, 0.7)
        let worst = g0.dark ? (p?.light ?? mean) : (p?.dark ?? mean)
        let a = (p?.accent ?? RGB(0.78, 0.25, 0.22)).hsv
        var v = g0.dark ? 0.85 : 0.5, sat = min(max(a.s, 0.55), 0.85)
        var stamp = RGB(h: a.h, s: sat, v: v)
        while stamp.contrast(worst) < 4.5, v > 0.05, sat > 0.1 {
            if g0.dark { if v < 1 { v = min(1, v + 0.03) } else { sat -= 0.05 } } else { v -= 0.03 }
            stamp = RGB(h: a.h, s: sat, v: v)
        }
        var g = g0
        g.blend = false
        g.vibrant = true
        return Theme(paper: b.paper, paperShade: b.paper, ink: .primary, faint: .secondary,
                     stamp: stamp.color, speck: .clear, glass: g)
    }
}

/// Root of the widget window in the 融合·系统 style: a behind-window effect view
/// whose own blur is masked away, hosting the SwiftUI receipt with vibrancy on,
/// so text and strokes are blended by the window server against the live wallpaper.
final class VibrantContainer: NSVisualEffectView {
    init(content: NSView) {
        super.init(frame: content.frame)
        blendingMode = .behindWindow
        state = .active
        material = ProcessInfo.processInfo.environment["RT_VIBRANT_MATERIAL"]
            .flatMap { Int($0) }.flatMap(NSVisualEffectView.Material.init(rawValue:)) ?? .fullScreenUI
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The receipt's outline in top-left coordinates; nil = whole window (while tearing).
    /// The mask clips the subviews too, so it must cover everything that is drawn.
    var receiptRect: CGRect? { didSet { if receiptRect != oldValue { updateMask() } } }
    override func layout() { super.layout(); updateMask() }
    private var maskKey = ""
    private func updateMask() {
        let key = "\(bounds.size)-\(String(describing: receiptRect))"
        guard key != maskKey, bounds.width > 1 else { return }
        maskKey = key
        guard let r = receiptRect else { maskImage = nil; return }
        // PaperShape draws from (0, 0), so shift it to the receipt's place in the window.
        let path = PaperShape(top: .zigzag, bottom: .zigzag).path(in: CGRect(origin: .zero, size: r.size))
            .offsetBy(dx: r.minX, dy: r.minY).cgPath
        maskImage = NSImage(size: bounds.size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(.black); ctx.addPath(path); ctx.fillPath(); return true
        }
    }
    func setDark(_ dark: Bool) { appearance = NSAppearance(named: dark ? .vibrantDark : .vibrantLight) }
}

final class VibrantHostingView<V: View>: NSHostingView<V> {
    override var allowsVibrancy: Bool { true }
}

/// Soft opposite-tone glow behind text in the 融合 style (no-op otherwise).
struct TextHalo: ViewModifier {
    let theme: Theme
    func body(content: Content) -> some View {
        if let g = theme.glass, g.blend {
            content
                .shadow(color: g.halo.opacity(min(1, g.haloOpacity)), radius: 0.8)
                .shadow(color: g.halo.opacity(g.haloOpacity * 0.7), radius: 2.5)
                .fontWeight(.medium)
        } else {
            content
        }
    }
}

/// A local frost behind tappable cards in the 融合 style.
struct BlendFrost: ViewModifier {
    let theme: Theme
    func body(content: Content) -> some View {
        if let g = theme.glass, g.blend {
            content.background(
                ZStack {
                    GlassBlur(material: .popover, dark: g.dark, shape: { Path($0) })
                    (g.dark ? Color.black : Color.white).opacity(0.18)
                }
            )
        } else {
            content
        }
    }
}

extension TodoStore {
    var receiptTheme: Theme {
        switch settings.style {
        case .blend: return .blend(wallpaper)
        case .vibrant: return .vibrant(wallpaper)
        case .glass: return .glass(wallpaper, tint: settings.followWallpaper, newspaper: false)
        case .paper: return Theme.of(settings.theme).tinted(by: activePalette)
        }
    }
    var newspaperTheme: Theme {
        settings.style != .paper
            ? .glass(wallpaper, tint: settings.followWallpaper, newspaper: true)
            : Theme.newspaper(settings.theme).tinted(by: activePalette)
    }
}
