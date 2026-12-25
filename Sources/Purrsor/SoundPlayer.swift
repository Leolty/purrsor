import AVFoundation
import CatKit

/// Plays the character's voice. The sounds are worked out in the background, once for everyone who is chosen.
@MainActor final class SoundPlayer {
    private var calls: [Data] = [], purrs: [Data] = []
    private var playing: [Cat.Cue: AVAudioPlayer] = [:]
    var isOn = true { didSet { if !isOn { playing.values.forEach { $0.stop() }; playing = [:] } } }

    var pet: Pet? {
        didSet {
            guard let pet, pet.id != oldValue?.id else { return }
            Task.detached(priority: .utility) {
                let calls = (1...4).map { Voice.wav(pet.call($0)) }, purrs = [Voice.wav(pet.purr(1))]
                await MainActor.run { [weak self] in if self?.pet?.id == pet.id { self?.calls = calls; self?.purrs = purrs } }
            }
        }
    }

    func play(_ cue: Cat.Cue) {
        guard isOn, let sound = (cue == .meow ? calls : purrs).randomElement(), let player = try? AVAudioPlayer(data: sound) else { return }
        player.volume = cue == .meow ? 0.5 : 0.4
        player.play()
        playing[cue]?.stop()
        playing[cue] = player
    }
}
