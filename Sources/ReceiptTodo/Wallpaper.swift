import SwiftUI
import AppKit
import ImageIO

// MARK: - Colour maths

/// Plain sRGB triple used for palette extraction and theme derivation.
struct RGB: Codable, Equatable {
    var r: Double, g: Double, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    init?(_ c: Color) {
        guard let n = NSColor(c).usingColorSpace(.sRGB) else { return nil }
        self.init(Double(n.redComponent), Double(n.greenComponent), Double(n.blueComponent))
    }

    init(h: Double, s: Double, v: Double) {
        let n = NSColor(hue: CGFloat(h), saturation: CGFloat(s), brightness: CGFloat(v), alpha: 1)
            .usingColorSpace(.sRGB)!
        self.init(Double(n.redComponent), Double(n.greenComponent), Double(n.blueComponent))
    }

    var hsv: (h: Double, s: Double, v: Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 1e-9 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }

    /// WCAG relative luminance.
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    func contrast(_ o: RGB) -> Double {
        let a = luminance, b = o.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    func mix(_ o: RGB, _ t: Double) -> RGB {
        RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t)
    }

    func dist2(_ o: RGB) -> Double { (r - o.r) * (r - o.r) + (g - o.g) * (g - o.g) + (b - o.b) * (b - o.b) }

    var color: Color { Color(red: r, green: g, blue: b) }
    var hex: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}

// MARK: - Palette

/// Two colours pulled from a wallpaper: the colour covering most of the area
/// behind the widget, and the image's most vivid sizeable colour (stamps / red text).
struct WallpaperPalette: Codable, Equatable {
    var dominant: RGB
    var accent: RGB
    /// Average colour of the region, and its darkest / lightest sizeable (≥ 5 %)
    /// colours: used to pick glass ink and check contrast against the worst spot.
    var mean: RGB? = nil
    var dark: RGB? = nil
    var light: RGB? = nil
}

/// A wallpaper downsampled once (≤ 128 px on the long side) so that sampling the
/// region behind the widget on every move is cheap. Cached per wallpaper.
struct WallpaperSample {
    let width: Int, height: Int
    let px: [RGB]            // row 0 = top
    let accent: RGB          // from the whole image, so it doesn't jump as the widget moves
    let whole: RGB           // dominant colour of the whole image

    init?(image: CGImage) {
        let long = 128.0, iw = Double(image.width), ih = Double(image.height)
        guard iw > 0, ih > 0 else { return nil }
        let k = min(1, long / max(iw, ih))
        let w = max(8, Int((iw * k).rounded())), h = max(8, Int((ih * k).rounded()))
        var raw = [UInt8](repeating: 0, count: w * h * 4)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var px: [RGB] = []
        px.reserveCapacity(w * h)
        for i in stride(from: 0, to: raw.count, by: 4) {
            px.append(RGB(Double(raw[i]) / 255, Double(raw[i + 1]) / 255, Double(raw[i + 2]) / 255))
        }
        width = w; height = h; self.px = px
        let clusters = Self.kmeans(px)
        guard !clusters.isEmpty else { return nil }
        whole = clusters.max { $0.w < $1.w }!.c
        accent = Self.vivid(clusters, fallbackHue: whole)
    }

    /// Normalised rect (0…1, top-left origin) in image space → palette.
    /// The region is grown by `margin` (fraction of its own size) on every side.
    func palette(region r: CGRect?, margin: Double = 0.15) -> WallpaperPalette {
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let g = (r ?? full).insetBy(dx: -(r ?? full).width * margin, dy: -(r ?? full).height * margin).intersection(full)
        guard !g.isNull, g.width > 0, g.height > 0 else { return WallpaperPalette(dominant: whole, accent: accent) }
        let x0 = Int(Double(g.minX) * Double(width)), x1 = max(x0 + 1, Int(ceil(Double(g.maxX) * Double(width))))
        let y0 = Int(Double(g.minY) * Double(height)), y1 = max(y0 + 1, Int(ceil(Double(g.maxY) * Double(height))))
        var pts: [RGB] = []
        for y in y0..<min(y1, height) { for x in x0..<min(x1, width) { pts.append(px[y * width + x]) } }
        let clusters = Self.kmeans(pts, k: 4)
        let dom = clusters.max { $0.w < $1.w }?.c ?? whole
        let n = Double(max(1, pts.count))
        let sum = pts.reduce(RGB(0, 0, 0)) { RGB($0.r + $1.r, $0.g + $1.g, $0.b + $1.b) }
        let sizeable = clusters.filter { $0.w >= 0.05 }.map(\.c)
        return WallpaperPalette(dominant: dom, accent: accent, mean: RGB(sum.r / n, sum.g / n, sum.b / n),
                                dark: sizeable.min { $0.luminance < $1.luminance },
                                light: sizeable.max { $0.luminance < $1.luminance })
    }

    /// Map the widget's frame on its screen to the image, assuming the image is
    /// shown centred with aspect-fill (cropped to cover the screen).
    static func imageRegion(widget: CGRect, screen: CGRect, imageAspect ai: Double,
                            pan: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> CGRect {
        // Normalised in screen space, top-left origin (AppKit is bottom-left).
        var r = CGRect(x: (widget.minX - screen.minX) / screen.width,
                       y: (screen.maxY - widget.maxY) / screen.height,
                       width: widget.width / screen.width, height: widget.height / screen.height)
        let asp = Double(screen.width / screen.height)
        if ai > asp {        // image wider than screen: left/right cropped
            let f = asp / ai
            r = CGRect(x: Double(pan.x) * (1 - f) + Double(r.minX) * f, y: Double(r.minY), width: Double(r.width) * f, height: Double(r.height))
        } else {             // image taller: top/bottom cropped
            let f = ai / asp
            r = CGRect(x: Double(r.minX), y: Double(pan.y) * (1 - f) + Double(r.minY) * f, width: Double(r.width), height: Double(r.height) * f)
        }
        return r
    }

    var aspect: Double { Double(width) / Double(height) }

    /// Small deterministic k-means in RGB; returns centres with their share of points.
    static func kmeans(_ pts: [RGB], k: Int = 6) -> [(c: RGB, w: Double)] {
        guard !pts.isEmpty else { return [] }
        let n = Double(pts.count)
        var mean = pts.reduce(RGB(0, 0, 0)) { RGB($0.r + $1.r, $0.g + $1.g, $0.b + $1.b) }
        mean = RGB(mean.r / n, mean.g / n, mean.b / n)
        var centers = [mean]
        while centers.count < min(k, pts.count) {   // farthest-point seeding
            var best = pts[0], bd = -1.0
            for p in pts {
                let d = centers.map { p.dist2($0) }.min()!
                if d > bd { bd = d; best = p }
            }
            if bd < 1e-6 { break }
            centers.append(best)
        }
        let kk = centers.count
        var counts = [Int](repeating: 0, count: kk)
        for _ in 0..<10 {
            var sums = [RGB](repeating: RGB(0, 0, 0), count: kk)
            counts = [Int](repeating: 0, count: kk)
            for p in pts {
                var bi = 0, bd = Double.infinity
                for (j, c) in centers.enumerated() { let d = p.dist2(c); if d < bd { bd = d; bi = j } }
                sums[bi] = RGB(sums[bi].r + p.r, sums[bi].g + p.g, sums[bi].b + p.b)
                counts[bi] += 1
            }
            for j in 0..<kk where counts[j] > 0 {
                let c = Double(counts[j])
                centers[j] = RGB(sums[j].r / c, sums[j].g / c, sums[j].b / c)
            }
        }
        return (0..<kk).filter { counts[$0] > 0 }.map { (centers[$0], Double(counts[$0]) / n) }
    }

    /// Most vivid cluster that is saturated, not too dark and covers ≥ 2 % of the image.
    static func vivid(_ clusters: [(c: RGB, w: Double)], fallbackHue: RGB) -> RGB {
        func score(_ c: RGB, _ w: Double) -> Double {
            let h = c.hsv
            return h.s * h.s * (0.35 + h.v) * (0.4 + sqrt(w))
        }
        let cands = clusters.filter { $0.w >= 0.02 && $0.c.hsv.v > 0.18 }
        if let best = cands.max(by: { score($0.c, $0.w) < score($1.c, $1.w) }), best.c.hsv.s >= 0.22 { return best.c }
        // Washed-out image: the main hue made vivid, or the stock stamp red for greys.
        let h = fallbackHue.hsv
        return h.s < 0.08 ? RGB(0.78, 0.25, 0.22) : RGB(h: h.h, s: 0.65, v: 0.65)
    }
}

// MARK: - Tinted theme

extension Theme {
    /// This theme pulled toward a wallpaper palette, keeping text readable:
    /// paper stays light (ink contrast ≥ 7:1), stamps ≥ 4.5:1 on the paper.
    /// `nil` returns the theme unchanged.
    func tinted(by palette: WallpaperPalette?) -> Theme {
        guard let palette, let basePaper = RGB(paper), let baseShade = RGB(paperShade),
              let baseInk = RGB(ink), let baseStamp = RGB(stamp) else { return self }
        let faintAlpha = NSColor(faint).alphaComponent

        let d = palette.dominant.hsv
        // A pale, low-saturation version of the wallpaper's main hue.
        let wash = RGB(h: d.h, s: min(d.s, 0.45) * 0.55, v: 0.97)
        let amount = d.s < 0.06 ? 0.12 : 0.30
        var newPaper = basePaper.mix(wash, amount)
        var newShade = baseShade.mix(RGB(h: d.h, s: min(d.s, 0.45) * 0.6, v: 0.9), amount)

        let tintInk = RGB(h: d.h, s: 0.55, v: 0.22)
        var newInk = baseInk.mix(tintInk, d.s < 0.06 ? 0 : 0.18)
        // Readability guard: lighten paper / darken ink until ink ≥ 7:1.
        var guardSteps = 0
        while newInk.contrast(newPaper) < 7, guardSteps < 20 {
            newPaper = newPaper.mix(RGB(1, 1, 1), 0.15)
            newShade = newShade.mix(RGB(1, 1, 1), 0.1)
            newInk = newInk.mix(RGB(0, 0, 0), 0.15)
            guardSteps += 1
        }

        // Stamp: accent hue with stamp-like saturation; darken until ≥ 4.5:1 on paper.
        let a = palette.accent.hsv, s0 = baseStamp.hsv
        var v = min(max(a.v, 0.45), s0.v + 0.1)
        var newStamp = RGB(h: a.h, s: min(max(a.s, 0.55), 0.85), v: v)
        while newStamp.contrast(newPaper) < 4.5, v > 0.1 {
            v -= 0.03
            newStamp = RGB(h: a.h, s: min(max(a.s, 0.55), 0.85), v: v)
        }

        return Theme(paper: newPaper.color, paperShade: newShade.color, ink: newInk.color,
                     faint: newInk.color.opacity(faintAlpha), stamp: newStamp.color, speck: speck)
    }
}

// MARK: - Wallpaper source

enum WallpaperSource {
    static let wmDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/WallpaperMachine", isDirectory: true)

    /// A key that identifies the current wallpaper (for the palette cache) and the image to read.
    struct Current: Equatable { let key: String; let title: String; let image: URL }

    static func current() -> Current? {
        wallpaperMachine() ?? desktopPicture()
    }

    /// WallpaperMachine (live / scene wallpapers): status.json names the item; its folder has a preview.
    static func wallpaperMachine() -> Current? {
        guard let data = try? Data(contentsOf: wmDir.appendingPathComponent("status.json")),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let displays = obj["displays"] as? [[String: Any]], !displays.isEmpty else { return nil }
        let disp = displays.first { ($0["displayID"] as? String) == "primary" } ?? displays[0]
        guard let id = disp["wallpaperID"].map({ "\($0)" }), !id.isEmpty else { return nil }
        guard let url = previewURL(id: id) else { return nil }
        return Current(key: "wm:\(id)", title: disp["wallpaperTitle"] as? String ?? id, image: url)
    }

    static func previewURL(id: String) -> URL? {
        let dir = wmDir.appendingPathComponent("Library", isDirectory: true).appendingPathComponent(id, isDirectory: true)
        let fm = FileManager.default
        var names: [String] = []
        if let data = try? Data(contentsOf: dir.appendingPathComponent("project.json")),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let p = obj["preview"] as? String, !p.isEmpty { names.append(p) }
        names += ["preview.jpg", "preview.png", "preview.gif", "preview.jpeg", "preview.webp"]
        return names.map { dir.appendingPathComponent($0) }.first { fm.fileExists(atPath: $0.path) }
    }

    /// Ordinary macOS desktop picture, if it is an image file.
    static func desktopPicture() -> Current? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen), url.isFileURL else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return nil }
        let mtime = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        return Current(key: "img:\(url.path):\(Int(mtime))", title: url.lastPathComponent, image: url)
    }

    /// First frame of a gif / any still image.
    static func loadImage(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) > 0 else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 512,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func sample(for url: URL) -> WallpaperSample? {
        loadImage(url).flatMap(WallpaperSample.init(image:))
    }
}

// MARK: - Watcher

/// Keeps `store.wallpaper` in step with the desktop behind the widget. Watches
/// WallpaperMachine's status.json folder, Space / screen changes and the widget
/// moving (debounced), plus a 60 s fallback poll. Downsampled wallpapers are
/// cached per wallpaper key, so a move only re-samples a few hundred pixels.
final class WallpaperWatcher {
    private weak var store: TodoStore?
    /// Widget frame and the frame of the screen it is on (AppKit coordinates).
    var placement: () -> (widget: CGRect, screen: CGRect)? = { nil }
    private var samples: [String: WallpaperSample] = [:]
    private var order: [String] = []
    private var current: WallpaperSource.Current?
    private var loading: String?
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var pending: DispatchWorkItem?
    private var movePending: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private let work = DispatchQueue(label: "receipttodo.wallpaper", qos: .utility)

    init(store: TodoStore) { self.store = store }

    func start() {
        refresh(animated: false)
        let fd = open(WallpaperSource.wmDir.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete],
                                                                queue: .main)
            src.setEventHandler { [weak self] in self?.scheduleRefresh() }
            src.setCancelHandler { close(fd) }
            src.resume()
            source = src
        }
        let wnc = NSWorkspace.shared.notificationCenter
        observers.append(wnc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil,
                                         queue: .main) { [weak self] _ in self?.scheduleRefresh() })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in self?.scheduleRefresh() })
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The widget moved or resized: re-sample the region behind it (~300 ms debounce).
    func widgetMoved() {
        movePending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.resample(animated: true) }
        movePending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    private func scheduleRefresh() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.refresh() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    /// Re-read which wallpaper is showing; load (or reuse) its downsampled image.
    func refresh(animated: Bool = true) {
        guard let cur = WallpaperSource.current() else {
            current = nil
            publish(nil, animated: animated)
            return
        }
        let changed = cur != current
        current = cur
        if samples[cur.key] != nil {
            if changed { resample(animated: animated) }
            return
        }
        guard loading != cur.key else { return }
        loading = cur.key
        work.async { [weak self] in
            let s = WallpaperSource.sample(for: cur.image)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading = nil
                if let s {
                    self.samples[cur.key] = s
                    self.order.removeAll { $0 == cur.key }
                    self.order.append(cur.key)
                    while self.order.count > 6 { self.samples[self.order.removeFirst()] = nil }
                }
                if self.current?.key == cur.key { self.resample(animated: animated) }
            }
        }
    }

    /// Palette for the current wallpaper at the widget's current position.
    private func resample(animated: Bool) {
        // Unreadable image: keep whatever theme is showing.
        guard let key = current?.key, let s = samples[key] else { return }
        publish(palette(s), animated: animated)
    }

    func palette(_ s: WallpaperSample) -> WallpaperPalette {
        guard let p = placement() else { return s.palette(region: nil) }
        return s.palette(region: WallpaperSample.imageRegion(widget: p.widget, screen: p.screen, imageAspect: s.aspect))
    }

    private func publish(_ p: WallpaperPalette?, animated: Bool) {
        guard let store, store.wallpaper != p else { return }
        if animated {
            withAnimation(.easeInOut(duration: 1.2)) { store.wallpaper = p }
        } else {
            store.wallpaper = p
        }
    }
}

// MARK: - CLI: --wallpaper-palette [target ...]

/// Prints the extracted palette and the derived receipt / newspaper colours.
/// A target is a WallpaperMachine id or an image path, optionally followed by
/// `@x,y,w,h`: the widget rect as fractions of the main screen (top-left origin).
func printWallpaperPalettes(_ targets: [String]) {
    var items: [(String, URL, CGRect?)] = []
    if targets.isEmpty {
        if let c = WallpaperSource.current() { items.append(("\(c.key) \(c.title)", c.image, nil)) }
        else { print("no wallpaper image found"); return }
    }
    for t in targets {
        let parts = t.split(separator: "@", maxSplits: 1).map(String.init)
        var rect: CGRect?
        if parts.count == 2 {
            let n = parts[1].split(separator: ",").compactMap { Double($0) }
            if n.count == 4 { rect = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) }
        }
        let name = parts[0]
        if FileManager.default.fileExists(atPath: name) { items.append((t, URL(fileURLWithPath: name), rect)) }
        else if let u = WallpaperSource.previewURL(id: name) { items.append(("wm:\(t)", u, rect)) }
        else { print("\(t): not found") }
    }
    let screen = (NSScreen.main ?? NSScreen.screens.first)?.frame ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
    func hx(_ c: Color) -> String { RGB(c)?.hex ?? "?" }
    for (name, url, rect) in items {
        guard let s = WallpaperSource.sample(for: url) else { print("\(name): unreadable \(url.path)"); continue }
        var p = s.palette(region: nil)
        var where_ = "whole image"
        if let r = rect {
            // fraction-of-screen rect (top-left origin) → AppKit frame
            let w = CGRect(x: screen.minX + r.minX * screen.width, y: screen.maxY - (r.minY + r.height) * screen.height,
                           width: r.width * screen.width, height: r.height * screen.height)
            let ir = WallpaperSample.imageRegion(widget: w, screen: screen, imageAspect: s.aspect)
            p = s.palette(region: ir)
            where_ = String(format: "image region x %.2f–%.2f y %.2f–%.2f", ir.minX, ir.maxX, ir.minY, ir.maxY)
        }
        print("== \(name)  (\(url.lastPathComponent), \(where_))")
        print("   dominant \(p.dominant.hex)  accent \(p.accent.hex)")
        for (label, base) in [("receipt", Theme.of(.thermal)), ("newspaper", Theme.newspaper(.thermal)), ("r-kraft", Theme.of(.kraft)), ("n-kraft", Theme.newspaper(.kraft))] {
            let th = base.tinted(by: p)
            let paper = RGB(th.paper)!, ink = RGB(th.ink)!, stamp = RGB(th.stamp)!
            print(String(format: "   %-9@ paper %@ (was %@)  ink %@ %.1f:1  stamp %@ %.1f:1", label as NSString,
                         paper.hex, hx(base.paper), ink.hex, ink.contrast(paper), stamp.hex, stamp.contrast(paper)))
        }
        do {
            let th = Theme.blend(p), g = th.glass!
            let ink = RGB(th.ink)!, stamp = RGB(th.stamp)!, halo = RGB(g.halo)!
            let mean = p.mean ?? p.dominant, worst = (g.dark ? p.light : p.dark) ?? mean
            print(String(format: "   blend     ink %@ halo %@ %.2f | ink vs mean %.1f:1, vs worst %@ raw %.1f:1, with halo %.1f:1 | stamp %@ %.1f:1 with halo",
                         ink.hex, halo.hex, g.haloOpacity, ink.contrast(mean), worst.hex, ink.contrast(worst),
                         ink.contrast(worst.mix(halo, g.haloOpacity * 0.6)), stamp.hex,
                         stamp.contrast(worst.mix(halo, g.haloOpacity * 0.6))))
        }
        for (label, np) in [("glass", false), ("np-glass", true)] {
            let th = Theme.glass(p, tint: true, newspaper: np), g = th.glass!
            let bg = RGB(th.paper)!, ink = RGB(th.ink)!, stamp = RGB(th.stamp)!
            print(String(format: "   %-9@ %@ veil %.2f  est.bg %@  ink %@ %.1f:1  stamp %@ %.1f:1  (region mean %@ lum %.2f)",
                         label as NSString, g.dark ? "dark " : "light", g.veil, bg.hex, ink.hex, ink.contrast(bg),
                         stamp.hex, stamp.contrast(bg), (p.mean ?? p.dominant).hex, (p.mean ?? p.dominant).luminance))
        }
    }
}
