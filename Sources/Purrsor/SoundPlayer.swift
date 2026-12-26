import AVFoundation
import CatKit

/// Plays the character's voice. The sounds are worked out in the background, once for everyone who is chosen.
@MainActor final class SoundPlayer {
    private var calls: [Data] = [], purrs: [Data] = []
    private var playing: [Cat.Cue: AVAudioPlayer] = [:]
    private var speaker: (pet: Pet, voice: Voice.Kind)?
    var isOn = true { didSet { if !isOn { playing.values.forEach { $0.stop() }; playing = [:] } } }

    /// - Parameter tries: called when another voice has been chosen and can be heard.
    func use(_ pet: Pet, _ voice: Voice.Kind, tries: @escaping @MainActor () -> Void) {
        guard speaker?.pet.id != pet.id || speaker?.voice != voice else { return }
        let isNew = speaker != nil && speaker?.voice != voice
        speaker = (pet, voice)
        Task.detached(priority: isNew ? .userInitiated : .utility) {
            let calls = (1...4).map { Voice.wav(pet.call?($0) ?? Voice.meow(voice, seed: $0)) }, purrs = [Voice.wav(pet.purr(1))]
            await MainActor.run { [weak self] in
                guard let self, speaker?.pet.id == pet.id, speaker?.voice == voice else { return }
                self.calls = calls
                self.purrs = purrs
                if isNew { tries() }
            }
        }
    }

    func play(_ cue: Cat.Cue) {
        guard isOn, let sound = (cue == .meow ? calls : purrs).randomElement(), let player = try? AVAudioPlayer(data: sound) else { return }
        player.volume = cue == .meow ? 0.4 : 0.5
        #if DEBUG
        if Rehearsal.isOffstage { player.volume = 0 }
        let isPlaying = player.play()
        Rehearsal.note("\(cue) in the voice \(speaker.map { "\($0.voice)" } ?? "-"), \(String(format: "%.2f", player.duration)) s, playing: \(isPlaying)")
        #else
        player.play()
        #endif
        playing[cue]?.stop()
        playing[cue] = player
    }
}
