import AppKit

/// A short, soft receipt-tear sound synthesised procedurally (no audio assets).
/// It is built from many tiny fibre clicks whose rate rises and then decays
/// (a Poisson process with a moving rate), over a faint hiss, band-passed to
/// about 0.7–5 kHz. Each play picks one of several pre-rendered variants, with
/// a slightly different length, pitch and rhythm, so it never sounds the same twice.
enum TearSound {
    private static var variants: [NSSound] = (0..<6).compactMap {
        NSSound(data: makeWAV(seed: 0x7EA2 &+ UInt64($0) &* 0x9E37))
    }
    private static var last = -1

    static func play() {
        guard !variants.isEmpty else { return }
        var i = Int.random(in: 0..<variants.count)
        if i == last { i = (i + 1) % variants.count }
        last = i
        let s = variants[i]
        s.stop()
        s.volume = Float.random(in: 0.8...1.0)
        s.play()
    }

    static func makeWAV(seed: UInt64, sampleRate: Int = 44_100) -> Data {
        var rng = SplitMix64(seed: seed)
        let sr = Double(sampleRate)
        let duration = 0.27 + rng.unit() * 0.12            // 0.27–0.39 s
        let n = Int(sr * duration)
        var buf = [Double](repeating: 0, count: n)
        let peakAt = 0.22 + rng.unit() * 0.12              // where the crackle is densest
        let peakRate = 700 + rng.unit() * 500              // clicks per second at the peak

        let decay = 4.5 + rng.unit() * 2
        func rate(_ u: Double) -> Double {
            if u < peakAt { return peakRate * pow(u / peakAt, 1.4) + 40 }
            return peakRate * exp(-(u - peakAt) * decay)
        }

        // Clicks: a few-ms burst of noise with a fast exponential decay.
        var t = 0.0
        while t < duration {
            let r = max(30, rate(t / duration))
            t += -log(max(1e-9, rng.unit())) / r
            let start = Int(t * sr)
            guard start < n else { break }
            let snap = rng.unit() < 0.07                    // an occasional louder fibre snap
            let len = snap ? 90 + Int(rng.unit() * 160) : 12 + Int(rng.unit() * 70)
            let amp = (snap ? 0.9 : 0.25 + rng.unit() * 0.45) * (rng.unit() < 0.5 ? -1 : 1)
            let tau = Double(len) * (0.25 + rng.unit() * 0.2)
            for k in 0..<len where start + k < n {
                buf[start + k] += amp * exp(-Double(k) / tau) * (0.6 * rng.signed() + 0.4 * (k == 0 ? 1 : 0))
            }
        }
        // Faint paper hiss following the same swell.
        for i in 0..<n {
            let u = Double(i) / Double(n)
            buf[i] += rng.signed() * 0.05 * (rate(u) / peakRate)
        }

        // High-pass (one-pole, ~700 Hz) then 2-pole low-pass (RBJ biquad, 4.2–5.8 kHz).
        let rcH = 1 / (2 * .pi * 700.0), aH = rcH / (rcH + 1 / sr)
        var px = 0.0, py = 0.0
        for i in 0..<n { let y = aH * (py + buf[i] - px); px = buf[i]; py = y; buf[i] = y }
        let fc = 4200 + rng.unit() * 1600, q = 0.75
        let w0 = 2 * .pi * fc / sr, alpha = sin(w0) / (2 * q), cw = cos(w0)
        let a0 = 1 + alpha
        let b0 = (1 - cw) / 2 / a0, b1 = (1 - cw) / a0, b2 = b0
        let a1 = -2 * cw / a0, a2 = (1 - alpha) / a0
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        var peak = 0.0
        for i in 0..<n {
            let x = buf[i]
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            buf[i] = y
            peak = max(peak, abs(y))
        }
        // Gentle level, short fades so there's no click at either end.
        let gain = peak > 0 ? 0.34 / peak : 1
        let fadeIn = Int(0.003 * sr), fadeOut = Int(0.02 * sr)
        for i in 0..<n {
            var g = gain
            if i < fadeIn { g *= Double(i) / Double(fadeIn) }
            if i > n - fadeOut { g *= Double(n - i) / Double(fadeOut) }
            buf[i] *= g
        }

        // 16-bit mono PCM WAV
        var data = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        data.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + n * 2))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(UInt32(n * 2))
        for v in buf {
            let s = Int16(max(-1, min(1, v)) * 32767)
            u16(UInt16(bitPattern: s))
        }
        return data
    }
}

/// Small deterministic RNG (used for sound and paper texture).
struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func signed() -> Double { unit() * 2 - 1 }
}
