import Foundation

/// What the cat sounds like. It has the voices of five real cats.
///
/// The recordings are from Freesound and in the public domain (CC0). They were trimmed, rid of rumble and hiss and made about equally loud, and the purrs were raised a little, because this cat is small:
/// - `meow`: "Cat Meow" by Mafon2, https://freesound.org/people/Mafon2/sounds/436541/
/// - `mrow`: "female cat short meoow" by Lupsi, https://freesound.org/people/Lupsi/sounds/448018/
/// - `mew`: "mew.wav" by Ayana225, https://freesound.org/people/Ayana225/sounds/615893/
/// - `purr-soft`: "Cat Purring (2).wav" by shelbyshark, https://freesound.org/people/shelbyshark/sounds/502052/
/// - `purr-kitten`: "Cat purring" by TiesWijnen, https://freesound.org/people/TiesWijnen/sounds/364893/
public enum Voice {
    public static let sampleRate = 44_100

    /// The voices to choose from.
    public enum Kind: String, CaseIterable, Codable, Sendable {
        /// All of the others, taking turns.
        case mix
        case meow, mrow, mew
        public var title: String { rawValue.capitalized }
    }

    /// The purrs to choose from.
    public enum Purr: String, CaseIterable, Codable, Sendable {
        case soft, kitten
        public var title: String { rawValue.capitalized }
    }

    /// A purr, as the contents of an audio file.
    public static func purr(_ kind: Purr) -> Data { Data(kind == .soft ? PackageResources.purr_soft_m4a : PackageResources.purr_kitten_m4a) }

    /// The meows of a voice, as the contents of audio files.
    public static func meows(_ kind: Kind) -> [Data] {
        switch kind {
        case .mix: [Kind.meow, .mrow, .mew].flatMap(meows)
        case .meow: [Data(PackageResources.meow_m4a)]
        case .mrow: [Data(PackageResources.mrow_m4a)]
        case .mew: [Data(PackageResources.mew_m4a)]
        }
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
