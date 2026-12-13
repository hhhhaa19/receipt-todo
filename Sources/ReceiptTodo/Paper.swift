import SwiftUI

// MARK: - Theme

struct Theme {
    let paper: Color
    let paperShade: Color      // slight gradient toward edges
    let ink: Color
    let faint: Color
    let stamp: Color
    let speck: Color
    /// Frosted-glass rendering (see Glass.swift); nil = paper.
    var glass: GlassLook? = nil

    static func of(_ t: PaperTheme) -> Theme {
        switch t {
        case .thermal:
            return Theme(paper: Color(red: 0.985, green: 0.978, blue: 0.958),
                         paperShade: Color(red: 0.93, green: 0.925, blue: 0.905),
                         ink: Color(red: 0.16, green: 0.16, blue: 0.19),
                         faint: Color(red: 0.16, green: 0.16, blue: 0.19).opacity(0.48),
                         stamp: Color(red: 0.78, green: 0.25, blue: 0.22),
                         speck: Color.black.opacity(0.05))
        case .kraft:
            return Theme(paper: Color(red: 0.925, green: 0.835, blue: 0.64),
                         paperShade: Color(red: 0.86, green: 0.75, blue: 0.55),
                         ink: Color(red: 0.24, green: 0.16, blue: 0.09),
                         faint: Color(red: 0.24, green: 0.16, blue: 0.09).opacity(0.55),
                         stamp: Color(red: 0.70, green: 0.18, blue: 0.14),
                         speck: Color(red: 0.42, green: 0.28, blue: 0.12).opacity(0.16))
        }
    }
}

extension Font {
    static func receipt(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Paper outline

enum EdgeStyle { case straight, zigzag, ragged }

/// Outline of one strip of receipt paper. Optional half-circle "ticket notches"
/// at the corners mark perforations; ragged edges are used for torn-off strips.
struct PaperShape: Shape {
    var top: EdgeStyle = .straight
    var bottom: EdgeStyle = .straight
    var notchTop = false
    var notchBottom = false
    var seed: UInt64 = 1

    static let notch: CGFloat = 5
    static let tooth: CGFloat = 4

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let r = PaperShape.notch
        var rng = SplitMix64(seed: seed)
        var p = Path()

        func arc(_ c: CGPoint, _ from: Double, _ to: Double) {
            let steps = 8
            for i in 0...steps {
                let a = (from + (to - from) * Double(i) / Double(steps)) * .pi / 180
                p.addLine(to: CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
            }
        }

        // Top edge, left → right
        let tl = notchTop && top == .straight
        p.move(to: CGPoint(x: 0, y: tl ? r : 0))
        if tl { arc(CGPoint(x: 0, y: 0), 90, 0) }
        let x0: CGFloat = tl ? r : 0, x1: CGFloat = tl ? w - r : w
        edge(&p, from: x0, to: x1, baseY: 0, inward: 1, style: top, rng: &rng)
        if tl { arc(CGPoint(x: w, y: 0), 180, 90) }

        // Right side, bottom edge right → left
        let bl = notchBottom && bottom == .straight
        p.addLine(to: CGPoint(x: w, y: bl ? h - r : h))
        if bl { arc(CGPoint(x: w, y: h), 270, 180) }
        edge(&p, from: bl ? w - r : w, to: bl ? r : 0, baseY: h, inward: -1, style: bottom, rng: &rng)
        if bl { arc(CGPoint(x: 0, y: h), 360, 270) }
        p.closeSubpath()
        return p
    }

    private func edge(_ p: inout Path, from: CGFloat, to: CGFloat, baseY: CGFloat,
                      inward: CGFloat, style: EdgeStyle, rng: inout SplitMix64) {
        let dir: CGFloat = to > from ? 1 : -1
        switch style {
        case .straight:
            p.addLine(to: CGPoint(x: to, y: baseY))
        case .zigzag:
            let t = PaperShape.tooth
            var x = from
            var up = true
            while (to - x) * dir > t {
                x += t * dir
                p.addLine(to: CGPoint(x: x, y: baseY + (up ? t * inward : 0)))
                up.toggle()
            }
            p.addLine(to: CGPoint(x: to, y: baseY))
        case .ragged:
            var x = from
            while (to - x) * dir > 4 {
                x += CGFloat(2 + rng.unit() * 4) * dir
                let d = CGFloat(rng.unit() * 3.2) + (rng.unit() < 0.12 ? 1.5 : 0)
                p.addLine(to: CGPoint(x: x, y: baseY + d * inward))
            }
            p.addLine(to: CGPoint(x: to, y: baseY + 1 * inward))
        }
    }
}

// MARK: - Paper fill + texture

/// Paper colour with a soft edge shade and seeded speckles / fibres.
struct PaperFill: View {
    let theme: Theme
    let kraft: Bool
    let seed: UInt64

    var body: some View {
        ZStack {
            LinearGradient(colors: [theme.paperShade, theme.paper, theme.paper, theme.paperShade],
                           startPoint: .leading, endPoint: .trailing)
                .opacity(0.9)
            theme.paper.opacity(0.35)
            Canvas { ctx, size in
                var rng = SplitMix64(seed: seed)
                let count = Int(size.width * size.height / (kraft ? 55 : 160))
                for _ in 0..<count {
                    let x = rng.unit() * size.width, y = rng.unit() * size.height
                    if kraft && rng.unit() < 0.35 {
                        // short fibre
                        let a = rng.unit() * .pi
                        let l = 2 + rng.unit() * 6
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: y))
                        line.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l))
                        ctx.stroke(line, with: .color(theme.speck), lineWidth: 0.5)
                    } else {
                        let s = 0.5 + rng.unit() * 0.9
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)),
                                 with: .color(theme.speck))
                    }
                }
            }
        }
    }
}

// MARK: - Printed bits

/// Dashed perforation line that runs across the strip.
struct Perforation: View {
    let color: Color
    var body: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: CGPoint(x: 0, y: g.size.height / 2))
                p.addLine(to: CGPoint(x: g.size.width, y: g.size.height / 2))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.1, 4]))
        }
        .frame(height: 2)
    }
}

/// Text rule like "- - - - -" or "=====" across the width.
struct Rule: View {
    let color: Color
    var dash: [CGFloat] = [3, 3]
    var double = false
    var body: some View {
        VStack(spacing: 2) {
            line
            if double { line }
        }
    }
    private var line: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: .zero); p.addLine(to: CGPoint(x: g.size.width, y: 0))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, dash: dash))
        }
        .frame(height: 1)
    }
}

/// Decorative barcode derived from a string (not a real symbology).
struct Barcode: View {
    let value: String
    let color: Color
    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 1469598103934665603
            for b in value.utf8 { seed = (seed ^ UInt64(b)) &* 1099511628211 }
            var rng = SplitMix64(seed: seed)
            var x: CGFloat = 0
            // guard bars
            func bar(_ w: CGFloat, _ h: CGFloat = size.height) {
                ctx.fill(Path(CGRect(x: x, y: 0, width: w, height: h)), with: .color(color))
            }
            bar(1.2); x += 2.4; bar(1.2); x += 2.4
            while x < size.width - 8 {
                let w = CGFloat([1.0, 1.0, 1.6, 2.4, 3.0][Int(rng.unit() * 5)])
                bar(w, size.height - 6)
                x += w + CGFloat([1.0, 1.6, 2.2][Int(rng.unit() * 3)])
            }
            x = size.width - 6
            bar(1.2); x += 2.4; bar(1.2)
        }
    }
}

// MARK: - @Local

/// Drop-in for `@State`. In recent SDKs `@State` is a macro whose plugin ships
/// only with full Xcode; this plain property wrapper lets the app build with
/// the Command Line Tools alone (`swift build`).
@propertyWrapper
struct Local<Value>: DynamicProperty {
    private let state: State<Value>
    init(wrappedValue: Value) { state = State(initialValue: wrappedValue) }
    var wrappedValue: Value {
        get { state.wrappedValue }
        nonmutating set { state.wrappedValue = newValue }
    }
    var projectedValue: Binding<Value> { state.projectedValue }
}
