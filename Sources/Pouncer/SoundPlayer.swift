import AVFoundation
import CatKit

/// Plays the cat's voice. The sounds are worked out once, in the background, when the app starts.
@MainActor final class SoundPlayer {
    private var meows: [Data] = [], purrs: [Data] = []
    private var playing: [Cat.Cue: AVAudioPlayer] = [:]
    var isOn = true { didSet { if !isOn { playing.values.forEach { $0.stop() }; playing = [:] } } }

    init() {
        Task.detached(priority: .utility) {
            let meows = (1...4).map { Voice.wav(Voice.meow(seed: $0)) }, purrs = [Voice.wav(Voice.purr())]
            await MainActor.run { [weak self] in self?.meows = meows; self?.purrs = purrs }
        }
    }

    func play(_ cue: Cat.Cue) {
        guard isOn, let sound = (cue == .meow ? meows : purrs).randomElement(), let player = try? AVAudioPlayer(data: sound) else { return }
        player.volume = cue == .meow ? 0.5 : 0.4
        player.play()
        playing[cue]?.stop()
        playing[cue] = player
    }
}
