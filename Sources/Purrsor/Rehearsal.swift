#if DEBUG
import AppKit
import CatKit

/// Developer aid, left out of release builds. Drives the cat with a scripted pointer instead of the real one, which it leaves alone, and writes down what every frame did.
///
///     CAT_REHEARSAL=script.json .build/debug/Purrsor
///
/// The script holds `path` ([seconds, x, y], joined by straight lines), `events` ([seconds, name]), `shots` (seconds at which to save the app's own windows) and `out`, a folder.
@MainActor final class Rehearsal {
    static let shared: Rehearsal? = ProcessInfo.processInfo.environment["CAT_REHEARSAL"].flatMap(Rehearsal.init)

    /// With CAT_OFFSTAGE set, everything happens in windows that nobody can see, so that whoever uses the Mac is not disturbed.
    static let isOffstage = ProcessInfo.processInfo.environment["CAT_OFFSTAGE"] != nil
    static let offstage = CGFloat(-20000)

    /// The scripted pointer in a window whose top left corner a script expects at 100, 100.
    func at(in window: NSWindow) -> NSPoint { NSPoint(x: at.x - 100, y: window.frame.height - (at.y - 100)) }

    /// Whether the scripted mouse button is held down.
    static var holdsButton = false
    /// Further things a script can ask for by name.
    static var extras: [String: @MainActor () -> Void] = [:]

    private static let writes: Bool = {
        guard let log = ProcessInfo.processInfo.environment["CAT_LOG"] else { return false }
        if log.hasPrefix("/") { freopen(log, "a", stdout) }
        return true
    }()

    /// With CAT_LOG set, prints what the app notices, or adds it to the file that CAT_LOG names.
    static func note(_ s: @autoclosure () -> String) {
        guard writes else { return }
        print(String(format: "%.2f app: ", CACurrentMediaTime()) + s())
        fflush(stdout)
    }

    private static var last = (time: 0.0, isHidden: false)
    /// With CAT_LOG set, says twice a second what can be seen, and at once when everything hides or comes back.
    static func report(_ cat: Cat, at p: CGPoint, isHidden: Bool, opacity: Float) {
        let now = CACurrentMediaTime(), pointer = Vec2(Float(p.x), Float(p.y))
        if isHidden != last.isHidden { last.isHidden = isHidden; note(isHidden ? "HIDES" : "COMES BACK") }
        guard now - last.time > 0.5 else { return }
        last.time = now
        let gap = cat.frame.silhouette.distance(to: (pointer - cat.position) / cat.scale) * cat.scale - cat.pointerWidth
        note(String(format: "at %.0f,%.0f %@ size %.2f gap %.1f opacity %.2f", p.x, p.y, cat.clip.rawValue, cat.scale / Cat.standardScale, gap, opacity))
    }

    private struct Script: Decodable { let path: [[Double]], events: [Event], shots: [Double], out: String; struct Event: Decodable { let at: Double, name: String } }
    private let script: Script
    private var start: CFTimeInterval = 0, now: Double = 0
    private var events: ArraySlice<Script.Event>, shots: ArraySlice<Double>
    private var log = ["t,dt,x,y,catX,catY,heading,clip,progress,dot,cost,refresh,cpu,yarnX,yarnY"]

    private init?(file: String) {
        guard let data = FileManager.default.contents(atPath: file), let script = try? JSONDecoder().decode(Script.self, from: data) else { return nil }
        self.script = script
        events = script.events[...]
        shots = script.shots[...]
    }

    func pointer(at time: CFTimeInterval, stage: Stage) -> CGPoint {
        if start == 0 { start = time }
        now = time - start
        while let e = events.first, e.at <= now {
            events.removeFirst()
            switch e.name {
            case "left": stage.rehearse(.press(.left))
            case "right": stage.rehearse(.press(.right))
            case "both": stage.rehearse(.press(.both))
            case "release": stage.rehearse(.release)
            case "scroll": stage.rehearse(.scroll)
            case "volume": stage.rehearse(.volume)
            case "gentle": stage.rehearse(.shake(hard: false))
            case "hard": stage.rehearse(.shake(hard: true))
            case "load": stage.rehearse(.loading(true))
            case "loaded": stage.rehearse(.loading(false))
            case "text": stage.rehearse(over: .iBeam)
            case "link": stage.rehearse(over: .pointingHand)
            case "edge": stage.rehearse(over: .resizeLeftRight)
            case "plain": stage.rehearse(over: .arrow)
            case "blank": stage.rehearse(blank: true)
            case "menu opens": stage.rehearse(menu: true)
            case "menu closes": stage.rehearse(menu: false)
            case "key": stage.rehearseKey()
            default: Rehearsal.extras[e.name]?()
            }
        }
        let p = script.path
        guard let i = p.firstIndex(where: { $0[0] > now }) else { return CGPoint(x: p.last![1], y: p.last![2]) }
        guard i > 0 else { return CGPoint(x: p[0][1], y: p[0][2]) }
        let (a, b) = (p[i - 1], p[i]), t = (now - a[0]) / (b[0] - a[0])
        return CGPoint(x: a[1] + (b[1] - a[1]) * t, y: a[2] + (b[2] - a[2]) * t)
    }

    func record(_ link: CADisplayLink, cat: Cat, dt: Float, cost: CFTimeInterval, activity: Stage.Activity, yarn: Vec2) {
        log.append(String(format: "%.4f,%.5f,%.2f,%.2f,%.2f,%.2f,%.1f,%@,%.3f,%.2f,%.5f,%.5f,%.4f,%.2f,%.2f", now, dt, at.x, at.y, cat.position.x, cat.position.y, cat.heading, cat.clip.rawValue, cat.progress, cat.dot, cost, link.duration, Self.processorTime, yarn.x, yarn.y))
        if let shot = shots.first, shot <= now {
            shots.removeFirst()
            DispatchQueue.main.async { self.save("shot-\(String(format: "%.2f", shot))") }
        }
        if now > script.path.last![0] + 0.5 {
            try? log.joined(separator: "\n").write(toFile: script.out + "/log.csv", atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    /// Seconds of processor time this app has used so far.
    private static var processorTime: Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    /// Where the scripted pointer is.
    var at: CGPoint {
        let p = script.path
        guard let i = p.firstIndex(where: { $0[0] > now }), i > 0 else { return CGPoint(x: p.last![1], y: p.last![2]) }
        let (a, b) = (p[i - 1], p[i]), t = (now - a[0]) / (b[0] - a[0])
        return CGPoint(x: a[1] + (b[1] - a[1]) * t, y: a[2] + (b[2] - a[2]) * t)
    }

    private func save(_ name: String) {
        for w in NSApp.windows where w.isVisible { Self.save(w, as: "\(script.out)/\(name)-\(w.windowNumber).png") }
    }

    /// Saves a picture of one of this app's own windows. Apps may look at those without a permission.
    static func save(_ window: NSWindow, as file: String) {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { print("no capture function"); return }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        guard let id = UInt32(exactly: window.windowNumber), let image = capture(.null, 8 /* this window */, id, 1 /* without its frame */)?.takeRetainedValue() else { print("no picture of", window); return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
    }
}
#endif
