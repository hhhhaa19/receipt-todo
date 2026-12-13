import AppKit

/// A paper-tear sound synthesised procedurally at launch (no audio assets).
/// Filtered noise plus randomly-spawned "fibre snap" grains whose density
/// swells and fades, which reads as a quick "rrrip".
enum TearSound {
    private static var sound: NSSound? = {
        NSSound(data: makeWAV(seed: 0x7EA2))
    }()

    static func play() {
        guard let s = sound else { return }
        s.stop()
        s.play()
    }

    static func makeWAV(seed: UInt64, sampleRate: Int = 44_100, duration: Double = 0.62) -> Data {
        var rng = SplitMix64(seed: seed)
        let n = Int(Double(sampleRate) * duration)
        var buf = [Float](repeating: 0, count: n)

        // Grain state
        var grainLeft = 0
        var grainLen = 1
        var grainAmp: Float = 0

        for i in 0..<n {
            let t = Double(i) / Double(sampleRate)
            let u = t / duration
            // Overall envelope: fast attack, wobbling body, tail.
            let attack = min(1, t / 0.012)
            let tail = u < 0.72 ? 1 : max(0, 1 - (u - 0.72) / 0.28)
            let wobble = 0.75 + 0.25 * sin(t * 2 * .pi * 23)
            let env = Float(attack * tail * tail * wobble)

            // Density of fibre snaps: rises, peaks ~40%, falls.
            let density = 0.0025 + 0.02 * sin(.pi * min(1, u * 1.15))
            if grainLeft <= 0, rng.unit() < density {
                grainLen = 30 + Int(rng.unit() * 380)
                grainLeft = grainLen
                grainAmp = Float(0.35 + rng.unit() * 0.75)
            }
            var g: Float = 0
            if grainLeft > 0 {
                let k = Float(grainLeft) / Float(grainLen)
                g = grainAmp * k * k * Float(rng.signed())
                grainLeft -= 1
            }
            let hiss = Float(rng.signed()) * 0.22
            buf[i] = (hiss + g) * env
        }

        // Band-limit: one-pole high-pass (~500 Hz) then low-pass (~6 kHz).
        let dt = 1.0 / Double(sampleRate)
        let rcH = 1.0 / (2 * .pi * 500), aH = Float(rcH / (rcH + dt))
        let rcL = 1.0 / (2 * .pi * 6000), aL = Float(dt / (rcL + dt))
        var prevX: Float = 0, prevH: Float = 0, prevL: Float = 0
        var peak: Float = 0
        for i in 0..<n {
            let x = buf[i]
            let h = aH * (prevH + x - prevX)
            prevX = x; prevH = h
            let l = prevL + aL * (h - prevL)
            prevL = l
            buf[i] = l
            peak = max(peak, abs(l))
        }
        let gain: Float = peak > 0 ? 0.6 / peak : 1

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
            let s = Int16(max(-1, min(1, v * gain)) * 32767)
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
