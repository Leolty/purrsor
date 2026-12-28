import AppKit
import CatKit
import SwiftUI

/// The large picture of the character. It stands half on a light and half on a dark background, because the outline has to work on both, and turns when it is dragged.
@MainActor final class Mirror {
    static let size = CGSize(width: 312, height: 398)

    private let renderer: CatRenderer, preferences: Preferences
    private var pages: Pages?
    private var timer: Timer?
    private var isOddFrame = false, drawn: Pet?
    private var clock: Float = 0, heading = Spring(Cat.restHeading), wanted = Cat.restHeading
    fileprivate let layer = CALayer()

    init(renderer: CatRenderer, preferences: Preferences) {
        self.renderer = renderer
        self.preferences = preferences
        layer.contentsScale = 2
    }

    func start() {
        guard timer == nil else { return }
        pages = Pages(width: Int(Mirror.size.width) * 2, height: Int(Mirror.size.height) * 2, device: renderer.device)
        drawn = nil
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    /// The last picture stays in the glass.
    func stop() { timer?.invalidate(); timer = nil; pages = nil }

    fileprivate func turn(by degrees: Float) { wanted += degrees }
    fileprivate func turnBack() { wanted = Cat.restHeading + 360 * ((heading.x - Cat.restHeading) / 360).rounded() }

    private func tick() {
        clock += 1 / 60
        heading.step(to: wanted, omega: 18, dt: 1 / 60)
        // Breathing is slow enough for half the frames. Turning and changing are not.
        isOddFrame.toggle()
        let isCalm = abs(heading.x - wanted) < 0.05 && preferences.pet == drawn
        if isCalm, isOddFrame { return }
        drawn = preferences.pet
        let frame = CatFrame(preferences.pet, .idle, at: fract(clock / Clip.idle.duration), heading: heading.x)
        guard let picture = pages?.draw(.init(frame, scale: 212, origin: Vec2(Float(Mirror.size.width), 650)), with: renderer) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = picture
        CATransaction.commit()
    }
}

private struct MirrorView: NSViewRepresentable {
    final class Glass: NSView {
        let mirror: Mirror
        private let dark = CALayer()

        init(_ mirror: Mirror) {
            self.mirror = mirror
            super.init(frame: NSRect(origin: .zero, size: Mirror.size))
            wantsLayer = true
            layer?.backgroundColor = CGColor(srgbRed: 0.985, green: 0.985, blue: 0.98, alpha: 1)
            dark.backgroundColor = CGColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1)
            layer?.addSublayer(dark)
            layer?.addSublayer(mirror.layer)
            setAccessibilityElement(true)
            setAccessibilityRole(.image)
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            dark.frame = CGRect(x: bounds.midX, y: 0, width: bounds.width / 2, height: bounds.height)
            mirror.layer.frame = bounds
        }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDragged(with event: NSEvent) { mirror.turn(by: Float(event.deltaX) * 0.7) }
        override func mouseUp(with event: NSEvent) { if event.clickCount == 2 { mirror.turnBack() } }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }

    let mirror: Mirror
    let label: String
    func makeNSView(context: Context) -> Glass { Glass(mirror) }
    func updateNSView(_ view: Glass, context: Context) { view.setAccessibilityLabel(label) }
}

/// Small pictures of the characters, drawn once for every look.
@MainActor final class Portraits {
    private let renderer: CatRenderer
    private var known: [Pet: NSImage] = [:]

    init(renderer: CatRenderer) { self.renderer = renderer }

    func of(_ pet: Pet) -> NSImage {
        if let image = known[pet] { return image }
        let side = 60, picture = renderer.portrait(.idle, at: 0, pet: pet, width: side * 2, height: side * 2, scale: 42, origin: Vec2(62, 104))
        let image = picture.map { NSImage(cgImage: $0, size: NSSize(width: side, height: side)) } ?? NSImage()
        if known.count > 60 { known = [:] }
        known[pet] = image
        return image
    }
}

/// Who it is, and what they look like.
struct LookPage: View {
    @ObservedObject var preferences: Preferences
    let mirror: Mirror, portraits: Portraits
    private var tr: L10n { preferences.strings }

    private static let furs = [0x030303, 0x7C828A, 0xF5F2EC, 0xF0DFC4, 0xEB8C33, 0x6B4A34], eyes = [0xE2B546, 0x63B85C, 0x59B7FF, 0xDD7A2E, 0xF28AB2, 0xF7F2E6]
    private static let borders = [0xF4F4F2, 0x17171A, 0xE5B43A, 0xE8483A, 0x3D8BFF, 0x7C828A], marks = [0xF6F4ED, 0x3A3A3D, 0x7C828A, 0xC36111, 0x4A3A32, 0xF3A6C0]
    private static let edges = [0x0B0B0B, 0xFFFFFF, 0xF2B333, 0xFF2921, 0x3D8BFF, 0x63B85C]
    private static let dots = [0xF2B333, 0xFF2921, 0x3D8BFF, 0x63B85C, 0x0B0B0B, 0xFFFFFF]

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 12) {
                MirrorView(mirror: mirror, label: tr("Your character")).frame(width: Mirror.size.width, height: Mirror.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .help(tr("Drag to turn, double-click to turn back"))
                characters
            }
            VStack(alignment: .leading, spacing: 12) {
                colors
                shape
                HStack {
                    Text(tr("Your pointer changes right away.")).font(.system(size: 12)).opacity(0.55)
                    Spacer()
                    Pill(tr("Undo changes")) { preferences.taste = Taste() }
                        .disabled(!hasChanges).opacity(hasChanges ? 1 : 0.4)
                        .help(tr("Makes this character look the way it was drawn"))
                }
            }
        }
        .padding(.horizontal, 32).padding(.vertical, 20).frame(maxWidth: 1040)
    }

    private var hasChanges: Bool { preferences.taste != Taste() }
    private var look: Look { preferences.pet.look }
    private var mark: Laser { var l = Laser(preferences.dotColor); l.edgeColor = preferences.edgeColor; l.edgeStyle = preferences.edgeStyle; return l }

    // MARK: Who

    /// Two have room for their names next to them. With more, the cards are so small that one is cut off at the edge, which says that the row goes on.
    private var characters: some View {
        let isShort = Pet.all.count <= 2
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Pet.all) { pet in card(pet, isShort: isShort) }
            }
        }
        .frame(width: Mirror.size.width, alignment: .leading)
    }

    private func card(_ pet: Pet, isShort: Bool) -> some View {
        let isOn = pet.id == preferences.pet.id, layout = isShort ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 0))
        return Button { preferences.choose(pet) } label: {
            layout {
                Image(nsImage: portraits.of(preferences.dressed(pet))).frame(width: 60, height: 60)
                Text(tr(pet.name)).font(.system(size: isShort ? 13 : 11, weight: isOn ? .semibold : .medium)).lineLimit(1).fixedSize()
            }
            .padding(.leading, 6).padding(.trailing, isShort ? 14 : 6).frame(minWidth: 82).frame(height: isShort ? 64 : 84)
            .card()
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Style.amber, lineWidth: isOn ? 3 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Colors

    private var colors: some View {
        VStack(spacing: 9) {
            row(tr("Fur")) { swatches(Self.furs, now: look.fur, \.fur, tr("Fur")) }
            row(tr("Pattern")) {
                Choice(options: [(.plain, tr("Plain")), (.tabby, tr("Stripes")), (.socks, tr("Socks"))], chosen: look.pattern, choose: { choosePattern($0) }, height: 24)
                Spacer(minLength: 0)
            }
            if look.pattern != .plain { row("") { swatches(Self.marks, now: look.marks, \.marks, tr("Pattern")) } }
            row(tr("Eyes")) { swatches(Self.eyes, now: look.eyes.ring, \.eyes, tr("Eyes")) }
            row(tr("Outline")) { swatches(Self.borders, now: look.border, \.border, tr("Outline")) }
            Rectangle().fill(Style.ink.opacity(0.07)).frame(height: 1)
            row(tr("Dot")) { swatches(Self.dots, now: preferences.dotColor, tr("Dot")) { preferences.dotColor = $0 } }
            row(tr("Edge")) {
                Choice(options: [(.sharp, tr("Sharp")), (.soft, tr("Soft")), (.none, tr("None"))], chosen: preferences.edgeStyle, choose: { preferences.edgeStyle = $0 }, height: 24)
                    .help(tr("Without an edge, a light dot can be hard to find"))
                Spacer(minLength: 0)
                if preferences.edgeColor != nil, preferences.edgeStyle != .none {
                    Button { preferences.edgeColor = nil } label: { Text(tr("Reset")).font(.system(size: 12)).underline() }.buttonStyle(.plain).opacity(0.6).help(tr("Picks the color that suits the dot"))
                }
            }
            row("") { swatches(Self.edges, now: mark.ink, tr("Edge")) { preferences.edgeColor = $0 } }
                .disabled(preferences.edgeStyle == .none).opacity(preferences.edgeStyle == .none ? 0.35 : 1)
        }
        .padding(16).card()
    }

    private func choosePattern(_ pattern: Look.Pattern) {
        var taste = preferences.taste
        taste.pattern = pattern == Pet.named(preferences.pet.id).look.pattern ? nil : pattern
        taste.marks = nil  // what suits stripes does not suit socks
        preferences.taste = taste
    }

    private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 9) {
            Text(title).font(.system(size: 13, weight: .medium)).frame(width: 62, alignment: .leading)
            content()
        }
        .frame(height: 30)
    }

    /// A few colors to click on, and a well for all others.
    private func swatches(_ colors: [Int], now: Vec3, _ part: WritableKeyPath<Taste, Vec3?>, _ name: String) -> some View {
        swatches(colors, now: now, name) { preferences.taste[keyPath: part] = $0 }
    }

    private func swatches(_ colors: [Int], now: Vec3, _ name: String, _ choose: @escaping (Vec3) -> Void) -> some View {
        HStack(spacing: 9) {
            ForEach(colors, id: \.self) { hex in
                let color = Vec3(hex: hex), isOn = color.isClose(to: now)
                Button { choose(color) } label: {
                    Circle().fill(Color(cgColor: color.color))
                        .overlay(Circle().strokeBorder(Style.ink.opacity(0.14), lineWidth: 1))
                        .frame(width: 24, height: 24)
                        .padding(3)
                        .overlay(Circle().strokeBorder(Style.amber, lineWidth: isOn ? 2.5 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) \(String(format: "#%06X", hex))")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: 0)
            ColorPicker(name, selection: Binding(get: { now.color }, set: { if let c = Vec3($0) { choose(c) } }), supportsOpacity: false).labelsHidden()
                .help(tr("Any other color"))
        }
    }

    // MARK: Shape

    private var shape: some View {
        VStack(spacing: 5) {
            slider(tr("Size"), Binding(get: { preferences.size }, set: { preferences.size = $0 }), in: Preferences.sizes)
            slider(tr("Eyes"), .eyes)
            slider(tr("Ears"), .ears)
            slider(tr("Tail"), .tail)
            slider(tr("Body"), .body)
            slider(tr("Outline"), .outline)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).card()
    }

    private func slider(_ title: String, _ size: Taste.Size) -> some View {
        let range = Double(size.range.lowerBound)...Double(size.range.upperBound)
        return slider(title, Binding(get: { Double(preferences.taste[size]) }, set: { preferences.taste[size] = Float($0) }), in: range)
    }

    private func slider(_ title: String, _ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        HStack(spacing: 9) {
            Text(title).font(.system(size: 13, weight: .medium)).frame(width: 62, alignment: .leading)
            Slider(value: value, in: range) { Text(title) }.labelsHidden().tint(Style.amber)
            Text("\(Int((value.wrappedValue * 100).rounded()))%").font(.system(size: 12)).monospacedDigit().opacity(0.55).frame(width: 40, alignment: .trailing)
        }
        .frame(height: 24)
    }
}
