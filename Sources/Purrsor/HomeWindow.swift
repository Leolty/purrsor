import AppKit
import CatKit
import SwiftUI

/// The window that shows what the cat can do. A tile lights up whenever the cat does its trick, and clicking a tile asks for it.
@MainActor final class HomeWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let tiles: Tiles

    init(stage: Stage, preferences: Preferences) {
        tiles = Tiles(stage: stage, preferences: preferences)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: HomeView.size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "Purrsor"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(srgbRed: 0.914, green: 0.914, blue: 0.910, alpha: 1)
        let content = NSHostingView(rootView: HomeView(stage: stage, preferences: preferences, tiles: tiles))
        content.safeAreaRegions = []  // the title bar is see-through and shares the space
        window.contentView = content
        window.delegate = self
        window.center()
    }

    func open() {
        tiles.start()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { tiles.stop() }
}

/// Pictures for the tiles. Only a tile that is active is redrawn, off the main thread.
@MainActor final class Tiles: ObservableObject {
    struct Tile: Identifiable {
        let id: String, clip: Clip, still: Float
        let isActive: (Stage.Activity) -> Bool
    }

    static let all: [Tile] = [
        Tile(id: "Move", clip: .walk, still: 0.62) { $0 == .move },
        Tile(id: "Left click", clip: .left, still: 0.24) { $0 == .action(.left) },
        Tile(id: "Right click", clip: .right, still: 0.27) { $0 == .action(.right) },
        Tile(id: "Middle click", clip: .both, still: 0.25) { $0 == .action(.both) },
        Tile(id: "Drag yarn", clip: .stretch, still: 0.2) { $0 == .drag || $0 == .action(.stretch) },
        Tile(id: "Load", clip: .loading, still: 0.3) { $0 == .load },
        Tile(id: "Scroll", clip: .roll, still: 0.13) { $0 == .action(.roll) },
        Tile(id: "Volume", clip: .meow, still: 0.42) { $0 == .action(.meow) },
        Tile(id: "Shake gently", clip: .purr, still: 0.18) { $0 == .action(.purr) },
        Tile(id: "Shake hard", clip: .spin, still: 0.74) { $0 == .action(.spin) },
        Tile(id: "Rest", clip: .sleep, still: 0.45) { $0 == .nap },
        Tile(id: "Character", clip: .idle, still: 0) { _ in false },
    ]
    static let size = CGSize(width: 128, height: 118)

    @Published private(set) var active: String?
    /// Kept here rather than in view state, which needs Xcode to compile.
    @Published private(set) var opensAtLogin = LoginItem.isOn
    private let stage: Stage, preferences: Preferences
    private let queue = DispatchQueue(label: "tiles", qos: .userInitiated)
    private var timer: Timer?
    private var glow: [String: Float] = [:], clock: [String: Float] = [:], drawn: [String: String] = [:]
    private var layers: [String: CALayer] = [:]
    private var busy = false, isOddFrame = false

    init(stage: Stage, preferences: Preferences) { self.stage = stage; self.preferences = preferences }

    /// Whom the last tile offers.
    static func next(after pet: Pet) -> Pet { Pet.all[((Pet.all.firstIndex(of: pet) ?? 0) + 1) % Pet.all.count] }

    /// Shows a tile's picture in a layer from now on.
    func show(_ id: String, in layer: CALayer) { layers[id] = layer; drawn[id] = nil }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func stop() { timer?.invalidate(); timer = nil }

    func checkLoginItem() { if opensAtLogin != LoginItem.isOn { opensAtLogin.toggle() } }

    private func tick() {
        guard !busy else { return }
        isOddFrame.toggle()
        let now = Tiles.all.first { $0.isActive(stage.activity) }?.id
        if now != active { active = now }
        var jobs: [(id: String, clip: Clip, u: Float, pet: Pet, glow: Float, still: Bool)] = []
        for tile in Tiles.all {
            let on = tile.id == active
            let g = clamp((glow[tile.id] ?? 0) + (on ? 0.22 : -0.16), 0, 1)
            glow[tile.id] = g
            // An active tile starts from the beginning of its animation and a finished one goes back to its still.
            clock[tile.id] = on ? (clock[tile.id] ?? (tile.clip.loops ? tile.still * tile.clip.duration : 0)) + 1 / 30 : nil
            let u = clock[tile.id].map { t in tile.clip.loops || tile.clip == .stretch ? fract(t / tile.clip.duration) : min(1, t / tile.clip.duration) } ?? tile.still
            let pet = tile.id == "Character" ? Tiles.next(after: preferences.pet) : preferences.pet
            let key = "\(u) \(pet.id) \(g)"
            let isBreathing = on && g == 1 && tile.clip == .sleep  // slow enough for half the frames
            if drawn[tile.id] != key, !(isBreathing && isOddFrame) { drawn[tile.id] = key; jobs.append((tile.id, tile.clip, u, pet, g, !on)) }
        }
        guard !jobs.isEmpty else { return }
        busy = true
        let renderer = stage.renderer, s: Float = 2, size = Tiles.size
        queue.async {
            let done = jobs.compactMap { job in
                renderer.portrait(job.clip, at: job.u, pet: job.pet, width: Int(size.width) * Int(s), height: Int(size.height) * Int(s), scale: 21.5 * s, origin: Vec2(Float(size.width) * 0.5, 97) * s, disc: ease(job.glow), still: job.still).map { (job.id, $0) }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    for (id, picture) in done { self.layers[id]?.contents = picture }
                    CATransaction.commit()
                    self.busy = false
                }
            }
        }
    }
}

/// A tile's picture in a plain layer, so that SwiftUI doesn't lay out the window again for every frame.
private struct Picture: NSViewRepresentable {
    private final class LayerView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }  // clicks are for the button around it
    }

    let tiles: Tiles, id: String

    func makeNSView(context: Context) -> NSView {
        let view = LayerView(), layer = CALayer()
        view.layer = layer
        view.wantsLayer = true
        layer.contentsGravity = .resizeAspect
        tiles.show(id, in: layer)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

private struct HomeView: View {
    @ObservedObject var stage: Stage
    @ObservedObject var preferences: Preferences
    @ObservedObject var tiles: Tiles

    static let size = CGSize(width: 860, height: 488)
    private static let ink = Color(red: 0.07, green: 0.07, blue: 0.07), amber = Color(red: 0.898, green: 0.706, blue: 0.227), paper = Color(red: 0.965, green: 0.965, blue: 0.957)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).font(.system(size: 19, weight: .semibold))
                    Text("Do what a picture says, or click it, to see the trick. The paw in the menu bar has more settings.").font(.system(size: 13)).opacity(0.62)
                }
                Spacer()
                pill(stage.isPausedByHand ? "Bring the cat back" : "Use the normal pointer", isOn: false) { stage.set(.byHand, !stage.isPausedByHand) }
                    .help("⌃⌥⌘P does the same from anywhere")
            }
            .padding(.horizontal, 32).padding(.top, 64)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Tiles.size.width), spacing: 4), count: 6), spacing: 10) {
                ForEach(Tiles.all) { tile in
                    Button { perform(tile) } label: {
                        VStack(spacing: 2) {
                            Picture(tiles: tiles, id: tile.id).frame(width: Tiles.size.width, height: Tiles.size.height)
                            Text(title(tile)).font(.system(size: 13, weight: tiles.active == tile.id ? .bold : .regular))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title(tile))
                }
            }
            .padding(.top, 10)

            HStack(spacing: 8) {
                pill("Red dot", isOn: preferences.dot == .always) { preferences.dot = preferences.dot == .always ? .automatic : .always }
                    .help("Marks where you point all the time, not only when the cat is away")
                pill("Sounds", isOn: preferences.sounds) { preferences.sounds.toggle() }
                pill("Naps", isOn: preferences.naps) { preferences.naps.toggle() }
                pill("Hide while typing", isOn: preferences.hidesWhileTyping) { preferences.hidesWhileTyping.toggle() }
                    .help("Pointer and cat make room while you type, and come back when you move the mouse")
                pill("Ball of yarn", isOn: preferences.yarn) { preferences.yarn.toggle() }
                pill("Open at login", isOn: tiles.opensAtLogin) { LoginItem.isOn.toggle(); tiles.checkLoginItem() }
                Spacer(minLength: 12)
                Text("Size").font(.system(size: 13, weight: .medium))
                Slider(value: $preferences.size, in: Preferences.sizes) { Text("Size") }.labelsHidden().tint(Self.amber).frame(width: 130)
            }
            .padding(.horizontal, 32).padding(.top, 24)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Self.ink)
        .frame(width: Self.size.width, height: Self.size.height)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in tiles.checkLoginItem() }
    }

    private var headline: String {
        if stage.isPausedByHand { return "Your normal pointer is back" }
        return preferences.dot == .always ? "The red dot is your pointer. The cat chases it." : "Your pointer is a cat now"
    }

    private func title(_ tile: Tiles.Tile) -> String { tile.id == "Character" ? Tiles.next(after: preferences.pet).name : tile.id }

    private func perform(_ tile: Tiles.Tile) {
        switch tile.id {
        case "Character": preferences.pet = Tiles.next(after: preferences.pet)
        case "Drag yarn": preferences.yarn = true
        case "Move", "Left click": break  // the click itself already did it
        default: stage.perform(tile.clip)
        }
    }

    private func pill(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: isOn ? .semibold : .medium)).padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(isOn ? Self.amber : Self.paper))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
