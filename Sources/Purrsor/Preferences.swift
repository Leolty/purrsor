import CatKit
import Combine
import Foundation

/// What the person has chosen. Changes are saved at once.
@MainActor final class Preferences: ObservableObject {
    /// When the red dot marks the pointer. `automatic` shows it only while the cat isn't beside the pointer, like the gray dot in the original's video.
    enum Dot: String { case always, automatic, never }

    static let sizes: ClosedRange<Double> = 0.5...2

    private let store: UserDefaults

    @Published var pet: Pet { didSet { store.set(pet.id, forKey: "coat") } }  // all characters were cats when this key got its name
    @Published var size: Double { didSet { store.set(size, forKey: "size") } }
    @Published var sounds: Bool { didSet { store.set(sounds, forKey: "sounds") } }
    @Published var naps: Bool { didSet { store.set(naps, forKey: "naps") } }
    @Published var hidesWhileTyping: Bool { didSet { store.set(hidesWhileTyping, forKey: "hidesWhileTyping") } }
    @Published var yarn: Bool { didSet { store.set(yarn, forKey: "yarn") } }
    @Published var dot: Dot { didSet { store.set(dot.rawValue, forKey: "dot") } }
    /// Apps in which the normal pointer is used.
    @Published var pausedApps: Set<String> { didSet { store.set(pausedApps.sorted(), forKey: "pausedApps") } }
    @Published var welcomed: Bool { didSet { store.set(welcomed, forKey: "welcomed") } }

    init(store: UserDefaults = .standard) {
        self.store = store
        pet = Pet.named(store.string(forKey: "coat"))
        size = (store.object(forKey: "size") as? Double).map { min(max($0, Self.sizes.lowerBound), Self.sizes.upperBound) } ?? 1
        sounds = store.object(forKey: "sounds") as? Bool ?? true
        naps = store.object(forKey: "naps") as? Bool ?? true
        hidesWhileTyping = store.object(forKey: "hidesWhileTyping") as? Bool ?? true
        yarn = store.bool(forKey: "yarn")
        dot = store.string(forKey: "dot").flatMap(Dot.init) ?? .always
        pausedApps = Set(store.stringArray(forKey: "pausedApps") ?? [])
        welcomed = store.bool(forKey: "welcomed")
    }
}
