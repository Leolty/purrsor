import CatKit
import Combine
import Foundation
import simd

/// What the person has chosen. Changes are saved at once.
@MainActor final class Preferences: ObservableObject {
    /// When the dot marks the pointer. `automatic` shows it only while the cat isn't beside the pointer.
    enum Dot: String { case always, automatic, never }

    static let sizes: ClosedRange<Double> = 0.5...2

    private let store: UserDefaults
    private var localeChanges: AnyCancellable?
    @Published private(set) var strings: L10n
    var language: AppLanguage {
        get { strings.language }
        set {
            store.set(newValue.rawValue, forKey: "language")
            strings = L10n(newValue)
        }
    }

    func refreshSystemLanguage() {
        guard language == .system else { return }
        let current = L10n()
        if strings != current { strings = current }
    }

    /// Who is after the pointer, with everything that was changed about them.
    @Published private(set) var pet: Pet
    /// What was changed about each character. They keep it while another one is chosen.
    private var tastes: [String: Taste] { didSet { store.set(try? JSONEncoder().encode(tastes), forKey: "tastes") } }
    @Published var size: Double { didSet { store.set(size, forKey: "size") } }
    @Published var sounds: Bool { didSet { store.set(sounds, forKey: "sounds") } }
    @Published var voice: Voice.Kind { didSet { store.set(voice.rawValue, forKey: "voice") } }
    @Published var purr: Voice.Purr { didSet { store.set(purr.rawValue, forKey: "purr") } }
    @Published var naps: Bool { didSet { store.set(naps, forKey: "naps") } }
    @Published var hidesWhileTyping: Bool { didSet { store.set(hidesWhileTyping, forKey: "hidesWhileTyping") } }
    @Published var yarn: Bool { didSet { store.set(yarn, forKey: "yarn") } }
    @Published var dot: Dot { didSet { store.set(dot.rawValue, forKey: "dot") } }
    @Published var dotColor: Vec3 { didSet { store.set([dotColor.x, dotColor.y, dotColor.z], forKey: "dotColor") } }
    /// The color of the dot's edge, or nil for one that suits the dot.
    @Published var edgeColor: Vec3? { didSet { store.set(edgeColor.map { [$0.x, $0.y, $0.z] }, forKey: "edgeColor") } }
    @Published var edgeStyle: Laser.Edge { didSet { store.set(edgeStyle.rawValue, forKey: "edgeStyle") } }
    /// Whether the dot is above the cat, or the cat above the dot.
    @Published var dotOnTop: Bool { didSet { store.set(dotOnTop, forKey: "dotOnTop") } }
    /// How the cat chases, stretches and turns.
    @Published var feel: Feel { didSet { store.set(try? JSONEncoder().encode(feel), forKey: "feel") } }
    /// Apps in which the normal pointer is used.
    @Published var pausedApps: Set<String> { didSet { store.set(pausedApps.sorted(), forKey: "pausedApps") } }

    init(store: UserDefaults = .standard) {
        self.store = store
        strings = L10n(store.string(forKey: "language").flatMap(AppLanguage.init(rawValue:)) ?? .system)
        let character = Pet.named(store.string(forKey: "coat")), changes = store.data(forKey: "tastes").flatMap { try? JSONDecoder().decode([String: Taste].self, from: $0) } ?? [:]
        tastes = changes
        pet = character.with(changes[character.id] ?? Taste())
        size = (store.object(forKey: "size") as? Double).map { min(max($0, Self.sizes.lowerBound), Self.sizes.upperBound) } ?? 1
        sounds = store.object(forKey: "sounds") as? Bool ?? true
        voice = store.string(forKey: "voice").flatMap(Voice.Kind.init) ?? .mix
        purr = store.string(forKey: "purr").flatMap(Voice.Purr.init) ?? .soft
        naps = store.object(forKey: "naps") as? Bool ?? true
        hidesWhileTyping = store.object(forKey: "hidesWhileTyping") as? Bool ?? true
        yarn = store.bool(forKey: "yarn")
        dot = store.string(forKey: "dot").flatMap(Dot.init) ?? .always
        func color(_ key: String) -> Vec3? { (store.array(forKey: key) as? [NSNumber]).flatMap { $0.count == 3 ? Vec3($0.map(\.floatValue)) : nil } }
        dotColor = color("dotColor") ?? Laser.amber
        edgeColor = color("edgeColor")
        edgeStyle = store.string(forKey: "edgeStyle").flatMap(Laser.Edge.init) ?? .sharp
        dotOnTop = store.object(forKey: "dotOnTop") as? Bool ?? true
        feel = store.data(forKey: "feel").flatMap { try? JSONDecoder().decode(Feel.self, from: $0) } ?? Feel()
        pausedApps = Set(store.stringArray(forKey: "pausedApps") ?? [])
        localeChanges = NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshSystemLanguage() }
    }

    /// A character the way it was left the last time.
    func dressed(_ character: Pet) -> Pet { Pet.named(character.id).with(tastes[character.id] ?? Taste()) }

    func choose(_ character: Pet) {
        store.set(character.id, forKey: "coat")  // all characters were cats when this key got its name
        pet = dressed(character)
    }

    /// What was changed about the present character.
    var taste: Taste {
        get { tastes[pet.id] ?? Taste() }
        set { tastes[pet.id] = newValue == Taste() ? nil : newValue; pet = dressed(pet) }
    }
}
