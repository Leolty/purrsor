import Foundation

/// The cat's voice, synthesized from scratch: no recordings.
public enum Voice {
    public static let sampleRate = 44_100

    /// A short "meow". Different seeds give slightly different pitches, lengths and tunes.
    public static func meow(seed: UInt64 = 1) -> [Float] {
        var random = SeededRandom(seed: seed)
        let rate = Float(sampleRate), length = random.range(0.58, 0.74), base = random.range(560, 660), bend = random.range(1.28, 1.42)
        let n = Int(length * rate)
        // The mouth opens from "m" through "ee" and "a" and closes again on "ow". Each row is time, then three resonances.
        let mouth: [(Float, Vec3)] = [(0, Vec3(330, 1250, 2500)), (0.10, Vec3(430, 2250, 3150)), (0.32, Vec3(900, 1850, 3000)), (0.62, Vec3(820, 1350, 2700)), (1, Vec3(420, 850, 2400))]
        var phase: Float = 0, breath: Float = 0, filters = [Resonator](repeating: Resonator(), count: 3), out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Float(i) / Float(n), s = Float(i) / rate
            // Up quickly, then a long fall, with a slight tremble that grows towards the end.
            let tune = t < 0.28 ? lerp(0.88, bend, ease(t / 0.28)) : lerp(bend, 0.74, pow((t - 0.28) / 0.72, 1.35))
            let pitch = base * tune * (1 + 0.012 * t * sin(2 * .pi * 6.5 * s))
            phase = fract(phase + pitch / rate)
            // A voice-like pulse: a sum of harmonics that get weaker, kept below the range where they would alias.
            var pulse: Float = 0
            for h in 1...16 where pitch * Float(h) < 9_000 { pulse += sin(2 * .pi * phase * Float(h)) / pow(Float(h), 1.15) }
            breath += (random.range(-1, 1) - breath) * 0.45
            let source = pulse * 0.5 + breath * 0.05

            var k = 1
            while k < mouth.count - 1, mouth[k].0 < t { k += 1 }
            let f = lerp(mouth[k - 1].1, mouth[k].1, ease((t - mouth[k - 1].0) / (mouth[k].0 - mouth[k - 1].0)))
            var y: Float = 0
            for (j, (q, gain)) in [(Float(5), Float(1)), (8, 0.55), (9, 0.22)].enumerated() { y += filters[j].step(source, frequency: f[j], q: q, rate: rate) * gain }
            y += pulse * 0.05
            let hum = lerp(0.35, 1, ramp(0.02, 0.14, t))  // the closed-mouth "m"
            out[i] = y * hum * ramp(0, 0.05, t) * (1 - ramp(0.62, 1, t))
        }
        return normalized(out, peak: 0.8)
    }

    /// Two breaths of purring.
    public static func purr(seed: UInt64 = 1) -> [Float] {
        var random = SeededRandom(seed: seed)
        let rate = Float(sampleRate), length: Float = 2.3, n = Int(length * rate)
        var low: Float = 0, lower: Float = 0, out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let s = Float(i) / rate, breath = fract(s / 1.15), inward = breath < 0.5
            // About 25 soft thumps a second, a little slower while breathing in.
            let beat = pow(0.5 + 0.5 * sin(2 * .pi * (inward ? 23 : 26) * s), 3)
            low += (random.range(-1, 1) - low) * 0.050
            lower += (low - lower) * 0.050
            let swell = 0.35 + 0.65 * pow(sin(.pi * fract(breath * 2)), 0.8)
            out[i] = (lower * 3 + 0.10 * sin(2 * .pi * 52 * s)) * beat * swell * (inward ? 0.8 : 1) * ramp(0, 0.12, s) * (1 - ramp(length - 0.35, length, s))
        }
        return normalized(out, peak: 0.55)
    }

    /// A band-pass filter whose frequency can change with every sample.
    private struct Resonator {
        var low: Float = 0, band: Float = 0
        mutating func step(_ x: Float, frequency: Float, q: Float, rate: Float) -> Float {
            let f = 2 * sin(.pi * min(frequency, rate / 7) / rate)
            low += f * band
            band += f * (x - low - band / q)
            return band / q * 2
        }
    }

    private static func normalized(_ x: [Float], peak: Float) -> [Float] {
        let top = x.reduce(0) { max($0, abs($1)) }
        return top > 0 ? x.map { $0 / top * peak } : x
    }

    /// Wraps samples in a 16-bit mono WAV file, which every audio player understands.
    public static func wav(_ samples: [Float]) -> Data {
        var d = Data(capacity: 44 + samples.count * 2)
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + samples.count * 2)); d.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(sampleRate)); put(UInt32(sampleRate * 2)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(UInt32(samples.count * 2))
        for s in samples { put(Int16(clamp(s, -1, 1) * 32_767)) }
        return d
    }
}
