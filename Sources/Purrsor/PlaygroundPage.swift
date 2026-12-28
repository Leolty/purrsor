import AppKit
import CatKit
import SwiftUI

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
        Tile(id: "Drag", clip: .stretch, still: 0.2) { $0 == .drag || $0 == .action(.stretch) },
        Tile(id: "Scroll", clip: .roll, still: 0.13) { $0 == .action(.roll) },
        Tile(id: "Pet", clip: .purr, still: 0.18) { $0 == .action(.purr) },
        Tile(id: "Circle", clip: .spin, still: 0.74) { $0 == .action(.spin) },
        Tile(id: "Volume", clip: .meow, still: 0.42) { $0 == .action(.meow) },
        Tile(id: "Load", clip: .loading, still: 0.3) { $0 == .load },
        Tile(id: "Nap", clip: .sleep, still: 0.45) { $0 == .nap },
        Tile(id: "Film", clip: .idle, still: 0) { $0 == .away },
    ]
    static let size = CGSize(width: 84, height: 84)

    @Published private(set) var active: String?
    private let stage: Stage, preferences: Preferences
    private let queue = DispatchQueue(label: "tiles", qos: .userInitiated)
    private var timer: Timer?
    private var glow: [String: Float] = [:], clock: [String: Float] = [:], drawn: [String: Drawn] = [:]
    private var layers: [String: CALayer] = [:]
    /// Surfaces for the tiles that move, which reach the screen without being copied. Only used on the queue.
    private final class Slates: @unchecked Sendable { var pages: [String: Pages] = [:] }
    private let slates = Slates()
    private var busy = false, isOddFrame = false
    private struct Drawn: Equatable { let u: Float, glow: Float, pet: Pet }

    init(stage: Stage, preferences: Preferences) { self.stage = stage; self.preferences = preferences }

    /// Shows a tile's picture in a layer from now on.
    func show(_ id: String, in layer: CALayer) { layers[id] = layer; drawn[id] = nil }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func stop() { timer?.invalidate(); timer = nil; queue.async { [slates] in slates.pages = [:] } }

    private func tick() {
        guard !busy else { return }
        isOddFrame.toggle()
        let now = Tiles.all.first { $0.isActive(stage.activity) && ($0.id != "Film" || stage.pretendsFilm) }?.id
        if now != active { active = now }
        var jobs: [(id: String, clip: Clip, u: Float, pet: Pet, glow: Float, still: Bool)] = []
        for tile in Tiles.all {
            let on = tile.id == active
            let g = clamp((glow[tile.id] ?? 0) + (on ? 0.22 : -0.16), 0, 1)
            glow[tile.id] = g
            // An active tile starts from the beginning of its animation and a finished one goes back to its still.
            clock[tile.id] = on ? (clock[tile.id] ?? (tile.clip.loops ? tile.still * tile.clip.duration : 0)) + 1 / 30 : nil
            let u = clock[tile.id].map { t in tile.clip.loops || tile.clip == .stretch ? fract(t / tile.clip.duration) : min(1, t / tile.clip.duration) } ?? tile.still
            let picture = Drawn(u: u, glow: g, pet: preferences.pet)
            let isBreathing = on && g == 1 && tile.clip == .sleep  // slow enough for half the frames
            if drawn[tile.id] != picture, !(isBreathing && isOddFrame) { drawn[tile.id] = picture; jobs.append((tile.id, tile.clip, u, picture.pet, g, !on)) }
        }
        guard !jobs.isEmpty else { return }
        busy = true
        let renderer = stage.renderer, s: Float = 2, size = Tiles.size, slates = slates
        queue.async {
            let width = Int(size.width) * Int(s), height = Int(size.height) * Int(s), scale = 14.5 * s, origin = Vec2(Float(size.width) * 0.5, 71) * s
            let done: [(String, Any)] = jobs.compactMap { job in
                if job.still, job.glow == 0 {
                    slates.pages[job.id] = nil
                    return renderer.portrait(job.clip, at: job.u, pet: job.pet, width: width, height: height, scale: scale, origin: origin, still: true).map { (job.id, $0) }
                }
                let pages = slates.pages[job.id] ?? Pages(width: width, height: height)
                slates.pages[job.id] = pages
                return pages.draw { renderer.paint(job.clip, at: job.u, pet: job.pet, in: $0, width: width, height: height, scale: scale, origin: origin, disc: ease(job.glow), still: job.still) }.map { (job.id, $0) }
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
        if id == "Film" { layer.opacity = 0.28 }  // it is as good as gone
        tiles.show(id, in: layer)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// A place to try everything. The things on it are real enough to be dragged, read, scrolled and clicked, and a picture lights up whenever the cat does that trick. Clicking a picture asks for it.
struct PlaygroundPage: View {
    let stage: Stage
    @ObservedObject var preferences: Preferences
    @ObservedObject var tiles: Tiles
    @ObservedObject var playground: Playground

    private var tr: L10n { preferences.strings }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text(headline).font(.system(size: 19, weight: .semibold))
                Text(tr("Rub back and forth to pet your cat, or go in circles to make it dizzy. Click a picture to see that trick.")).font(.system(size: 13)).opacity(0.62)
            }
            .padding(.bottom, 4)
            HStack(spacing: 12) {
                table
                VStack(alignment: .leading, spacing: 10) {
                    Letter(tr: tr, clicks: playground.clicks) { playground.clicks += 1 }
                    TextField(tr("Type here, and both make room"), text: $playground.words).textFieldStyle(.plain).font(.system(size: 13))
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Style.ink.opacity(0.14), lineWidth: 1))
                }
                .padding(16).frame(minWidth: 268, maxWidth: 340).frame(maxHeight: .infinity).card()
                list
            }
            .frame(minHeight: 200, maxHeight: .infinity)
            HStack(spacing: 12) {
                grid
                FeelCard(preferences: preferences, isWide: false).frame(minWidth: 268, maxWidth: 340)
            }
            .frame(height: 226)
        }
        .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 24)
    }

    private var headline: String {
        if stage.isPausedByHand { return tr("Your normal pointer is back") }
        return preferences.dot == .always ? tr("The dot is your pointer. The cat chases it.") : tr("Your pointer is a cat now")
    }

    // MARK: Things to use

    private var table: some View {
        ZStack(alignment: .bottom) {
            TableView(table: playground.table, strings: tr)
            Text(tr("Drag, throw or right-click these. The files are only pretend.")).font(.system(size: 11)).opacity(0.5).padding(.bottom, 10).allowsHitTesting(false)
            if playground.isFilmOn { film }
        }
        .card()
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var film: some View {
        VStack(spacing: 6) {
            Image(systemName: "play.fill").font(.system(size: 22))
            Text(tr("A pretend film")).font(.system(size: 15, weight: .semibold)).padding(.top, 4)
            Text(tr("Let go of the mouse. After three seconds the cat and the dot are out of your way. Move it, and they are back.")).font(.system(size: 12)).opacity(0.7).multilineTextAlignment(.center).frame(width: 270)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.09, green: 0.09, blue: 0.10))
    }

    private static let victims = ["a full cup", "a pen", "the other pen", "your keys", "one sock", "a plant", "a glass of water", "the remote", "an earring", "a candle", "the phone", "a photo", "a spoon", "the salt", "homework", "a tower of blocks", "a very small box", "the alarm clock", "your glasses", "a cookie", "the cat bowl", "nothing at all"]

    private var list: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Things to knock over,\nto scroll through")).font(.system(size: 12, weight: .semibold)).padding(.bottom, 6)
                ForEach(PlaygroundPage.victims, id: \.self) { Text(tr($0)).font(.system(size: 12)).opacity(0.75).frame(height: 23) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 14)
        }
        .frame(width: 156)
        .card()
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Tricks

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: Tiles.size.width, maximum: 116), spacing: 2), count: 6), spacing: 6) {
            ForEach(Tiles.all) { tile in
                Button { perform(tile) } label: {
                    VStack(spacing: 1) {
                        Picture(tiles: tiles, id: tile.id).frame(width: Tiles.size.width, height: Tiles.size.height)
                        Text(tr(tile.id)).font(.system(size: 11.5, weight: tiles.active == tile.id ? .bold : .regular)).lineLimit(1).fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(tile.id))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func perform(_ tile: Tiles.Tile) {
        switch tile.id {
        case "Film": playground.setFilm(!playground.isFilmOn)
        case "Drag": playground.table.nudge()
        case "Move", "Left click": break  // the click itself already did it
        default: stage.perform(tile.clip)
        }
    }
}
