import Foundation

/// The cat's voice, synthesized from scratch: no recordings.
///
/// Both sounds are made the way a cat makes them. Something vibrates, and the hollows of the throat and the mouth let some of it through better than the rest. The numbers were tuned with the sound recognizer that comes with macOS, until it was sure to hear a cat. A test asks it again.
public enum Voice {
    public static let sampleRate = 44_100
    private static let rate = Float(sampleRate)

    /// The voices to choose from.
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case kitten, classic, soft
        public var title: String { rawValue.capitalized }
    }

    // MARK: Meow

    /// What sets one voice apart from another.
    private struct Throat {
        /// Seconds, and the highest pitch in hertz.
        var length: Float, pitch: Float
        /// The pitch at the beginning and at the end, compared to that, and when it is highest, from 0 to 1.
        var start: Float, end: Float, peak: Float
        /// A smaller cat has higher resonances, and a mouth that opens wider moves the first one up.
        var size: Float, opens: Float
        /// How long it says "m", and when it begins to fade.
        var hums: Float, fades: Float
        /// How quickly the overtones get weaker, how narrow the resonances are, and how much air, roughness and trembling there is.
        var mellow: Float, narrow: Float, breath: Float, rough: Float, trembles: Float
    }

    private static func throat(_ kind: Kind) -> Throat {
        switch kind {
        case .kitten: Throat(length: 0.43, pitch: 1017, start: 0.76, end: 0.70, peak: 0.287, size: 1.281, opens: 1.004, hums: 0.234, fades: 0.852, mellow: 1.441, narrow: 0.783, breath: 0.034, rough: 0.053, trembles: 0.008)
        case .classic: Throat(length: 0.661, pitch: 858, start: 0.732, end: 0.808, peak: 0.333, size: 1.174, opens: 1.239, hums: 0.05, fades: 0.779, mellow: 1.355, narrow: 0.707, breath: 0.072, rough: 0.029, trembles: 0.003)
        case .soft: Throat(length: 0.562, pitch: 817, start: 0.712, end: 0.759, peak: 0.452, size: 1.177, opens: 1.208, hums: 0.102, fades: 0.718, mellow: 1.335, narrow: 0.795, breath: 0.036, rough: 0.037, trembles: 0.005)
        }
    }

    /// A short "meow". Different seeds give slightly different pitches, lengths and tunes.
    public static func meow(_ kind: Kind = .kitten, seed: UInt64 = 1) -> [Float] {
        var random = SeededRandom(seed: seed), k = throat(kind)
        k.length *= random.range(0.95, 1.05)
        k.pitch *= random.range(0.97, 1.02)
        k.end *= random.range(0.96, 1.01)
        let n = Int(k.length * rate), overtones = 24

        // The mouth goes through m, i, e, a, o and u. Each row is a moment and the four resonances it has then.
        let mouth: [(Float, SIMD4<Float>)] = [
            (0, SIMD4(380, 1500, 3300, 6200)), (k.hums, SIMD4(520, 2300, 3900, 6600)), (k.hums + 0.10, SIMD4(760, 3050, 4700, 7200)),
            (max(k.peak + 0.08, k.hums + 0.2), SIMD4(1500 * k.opens, 2850, 4900, 7400)), (max(0.62, k.peak + 0.2), SIMD4(1350 * k.opens, 2250, 4600, 7100)),
            (0.86, SIMD4(900, 1600, 4200, 6800)), (1, SIMD4(560, 1200, 3900, 6500)),
        ]
        let widths = SIMD4<Float>(170, 230, 380, 560) * k.narrow
        var resonances = SIMD4<Float>.zero, gains = [Float](repeating: 0, count: overtones + 1), delays = gains
        var phase: Float = 0, slow = Drift(), quick = Drift(), swell = Drift(), air = [Hollow](repeating: Hollow(), count: 4)
        var out = [Float](repeating: 0, count: n + Int(0.16 * rate))
        for i in 0..<n {
            let t = Float(i) / Float(n)
            let tune = t < k.peak ? lerp(k.start, 1, sin(t / k.peak * .pi / 2)) : lerp(1, k.end, pow((t - k.peak) / (1 - k.peak), 1.7))
            let pitch = k.pitch * tune * (1 + k.trembles * 0.5 * quick.step(&random, 28) + 0.012 * slow.step(&random, 4))
            phase = fract(phase / 2 + pitch / rate / 2) * 2  // counts to two, for the roughness that comes with every other beat
            if i % 32 == 0 {
                var m = 1
                while m < mouth.count - 1, mouth[m].0 < t { m += 1 }
                let part = ease(saturate((t - mouth[m - 1].0) / (mouth[m].0 - mouth[m - 1].0)))
                resonances = (mouth[m - 1].1 + (mouth[m].1 - mouth[m - 1].1) * part) * k.size
                // How strong each overtone gets out. A soft voice has fewer of them.
                let force = ramp(0, 0.3, t) * (1 - 0.6 * ramp(0.55, 1, t))
                for h in 1...overtones {
                    let f = Float(h) * pitch
                    guard f < 14_000 else { gains[h] = 0; continue }
                    var gain = pow(Float(h), -(k.mellow + 0.9 * (1 - force))), delay: Float = 0
                    for j in 0..<4 {
                        let r = resonances[j], a = r * r - f * f, b = widths[j] * f
                        gain *= r * r / (a * a + b * b).squareRoot()
                        delay += atan2(b, a)
                    }
                    gains[h] = gain
                    delays[h] = delay
                }
            }
            var y: Float = 0
            for h in 1...overtones where gains[h] > 0 { y += gains[h] * sin(2 * .pi * phase * Float(h) - delays[h]) }
            y *= 1 + k.rough * ramp(0.2, 0.4, t) * (1 - ramp(0.6, 0.9, t)) * sin(.pi * phase) + 0.05 * swell.step(&random, 18)
            let hiss = random.range(-1, 1)
            var breath: Float = 0
            for j in 0..<4 { breath += air[j].step(hiss, resonances[j], widths[j] * 2.5) * (1 - 0.15 * Float(j)) }
            y += breath * k.breath * 8 * (0.6 + 0.4 * sin(2 * .pi * phase))
            let opening = lerp(0.16, 1, ease(ramp(k.hums * 0.6, k.hums + 0.2, t))), fade = 1 - pow(ramp(k.fades * 0.7, 1, t), 1.3)
            out[i] = y * opening * ease(ramp(0, 0.05, t)) * fade * fade
        }
        return normalized(faded(inRoom(out, 0.07)), peak: 0.8)
    }

    // MARK: Purr

    /// Two breaths of purring: about 26 soft thumps a second, a little slower while breathing in, and three hollows that ring with each of them.
    public static func purr(seed: UInt64 = 1) -> [Float] {
        var random = SeededRandom(seed: seed)
        let breath: Float = 1.19, length = breath * 2, n = Int(length * rate), noise: Float = 0.19
        var phase: Float = 0, beat: Float = 1, strength: Float = 1, hollows = [Hollow](repeating: Hollow(), count: 3), low: Float = 0, out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let s = Float(i) / rate, u = fract(s / breath), isInward = u < 0.45, part = isInward ? u / 0.45 : (u - 0.45) / 0.55
            phase += 26.6 * (isInward ? 0.95 : 1) * beat / rate
            if phase >= 1 {
                phase -= 1
                beat = 1 + random.range(-0.043, 0.043)
                strength = random.range(0.75, 1)
            }
            low += (random.range(-1, 1) - low) * 0.25
            let thump = exp(-phase * 4.87) * min(1, phase * 40) * (1 - noise + noise * low * 4) - (1 - noise) * 0.13, x = thump * strength
            let y = hollows[0].step(x, 112, 42) + hollows[1].step(x, isInward ? 391 : 340, 67) * 0.78 + hollows[2].step(x, isInward ? 1434 : 1304, 126) * 0.44
            out[i] = y * (0.45 + 0.55 * pow(sin(.pi * part), 0.7)) * (isInward ? 0.75 : 1) * ramp(0, 0.15, s) * (1 - ramp(length - 0.4, length, s))
        }
        return normalized(out, peak: 0.55)
    }

    // MARK: Parts

    /// Something that wanders between about -1 and 1, some times a second.
    private struct Drift {
        var a: Float = 0, b: Float = 0
        mutating func step(_ random: inout SeededRandom, _ frequency: Float) -> Float {
            let k = 1 - exp(-2 * .pi * frequency / rate)
            a += (random.range(-1, 1) - a) * k
            b += (a - b) * k
            return b / k.squareRoot()
        }
    }

    /// A hollow that rings at one frequency.
    private struct Hollow {
        var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
        mutating func step(_ x: Float, _ frequency: Float, _ width: Float) -> Float {
            let r = exp(-.pi * width / rate), y = (1 - r) * (x - x2) + 2 * r * cos(2 * .pi * frequency / rate) * y1 - r * r * y2
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
        }
    }

    /// The echo of a small room, without which it would sound as if it came from inside your head.
    private static func inRoom(_ x: [Float], _ amount: Float) -> [Float] {
        var out = x
        for (delay, gain) in [(0.0113, 0.62), (0.0171, 0.55), (0.0237, 0.49), (0.0293, 0.44)] as [(Float, Float)] {
            var line = [Float](repeating: 0, count: Int(delay * rate)), low: Float = 0, p = 0
            for i in x.indices {
                let back = line[p]
                low += (back - low) * 0.45
                line[p] = x[i] + low * gain
                p = (p + 1) % line.count
                out[i] += back * amount
            }
        }
        return out
    }

    /// Ends in silence, whatever is left of the echo.
    private static func faded(_ x: [Float]) -> [Float] {
        let n = min(x.count, 2000)
        var out = x
        for i in 0..<n { out[x.count - 1 - i] *= Float(i) / Float(n) }
        return out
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
