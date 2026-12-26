import Foundation

/// What the cat sounds like. It meows with the voices of three real cats, and its purr is synthesized.
///
/// The recordings are from Freesound and in the public domain (CC0). They were trimmed, rid of the rumble below the voice and made equally loud:
/// - `meow`: "Cat Meow" by Mafon2, https://freesound.org/people/Mafon2/sounds/436541/
/// - `mrow`: "female cat short meoow" by Lupsi, https://freesound.org/people/Lupsi/sounds/448018/
/// - `mew`: "mew.wav" by Ayana225, https://freesound.org/people/Ayana225/sounds/615893/
public enum Voice {
    public static let sampleRate = 44_100
    private static let rate = Float(sampleRate)

    /// The voices to choose from.
    public enum Kind: String, CaseIterable, Codable, Sendable {
        /// All of the others, taking turns.
        case mix
        case meow, mrow, mew
        public var title: String { rawValue.capitalized }
    }

    /// The meows of a voice, as the contents of audio files.
    public static func meows(_ kind: Kind) -> [Data] {
        switch kind {
        case .mix: [Kind.meow, .mrow, .mew].flatMap(meows)
        case .meow: [Data(PackageResources.meow_m4a)]
        case .mrow: [Data(PackageResources.mrow_m4a)]
        case .mew: [Data(PackageResources.mew_m4a)]
        }
    }

    // MARK: Purr

    /// Something thumps, and the hollows of the body let some of it through better than the rest. The numbers were tuned with the sound recognizer that comes with macOS, and a test asks it again.
    ///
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

    /// A hollow that rings at one frequency.
    private struct Hollow {
        var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
        mutating func step(_ x: Float, _ frequency: Float, _ width: Float) -> Float {
            let r = exp(-.pi * width / rate), y = (1 - r) * (x - x2) + 2 * r * cos(2 * .pi * frequency / rate) * y1 - r * r * y2
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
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
