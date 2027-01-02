import AppKit
import CatKit
import IOKit.pwr_mgt

/// What is on the screen at the moment, as far as the cat has to know: where windows are and which apps they belong to. Not what they are called or what is in them.
struct Desk: Sendable {
    private let windows: [(app: pid_t, name: String, layer: Int, frame: CGRect)]

    /// Takes a few milliseconds, and now and then more than a frame lasts, so call it in the background.
    init() {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        windows = all.compactMap { w in
            guard let app = w[kCGWindowOwnerPID as String] as? pid_t, let layer = w[kCGWindowLayer as String] as? Int, let bounds = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (app, w[kCGWindowOwnerName as String] as? String ?? "", layer, frame)
        }
    }

    /// Everything that macOS shows above one of the app's own windows. Call it in the background as well.
    static func windows(above window: CGWindowID) -> [Covers.Window] {
        autoreleasepool {
            let all = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow], window) as? [[String: Any]] ?? []
            return all.compactMap { w in
                guard let layer = w[kCGWindowLayer as String] as? Int, let bounds = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
                return .init(layer: layer, alpha: w[kCGWindowAlpha as String] as? Double ?? 1, frame: frame, isOurs: w[kCGWindowOwnerPID as String] as? pid_t == getpid())
            }
        }
    }

    /// The answers to all questions at once.
    struct Findings: Sendable { let isWatching: Bool, hasMenu: Bool, hasCamera: Bool, isStuck: Bool }

    /// - Parameters:
    ///   - p: where the pointer is.
    ///   - screen: the display that a film might fill, or nil if nobody could be watching one.
    static func look(at p: CGPoint, filmOn screen: CGRect?) -> Findings {
        autoreleasepool {
            let desk = Desk()
            #if DEBUG
            if screen != nil { let summary = desk.summary; DispatchQueue.main.async { MainActor.assumeIsolated { Rehearsal.note("desk: \(summary)") } } }
            #endif
            return Findings(isWatching: screen.map(desk.isWatching) ?? false, hasMenu: desk.hasMenu, hasCamera: desk.hasCamera, isStuck: desk.isStuck(at: p))
        }
    }

    /// Whether any app has a menu open. macOS announces when one closes, but an app that crashes meanwhile says nothing.
    var hasMenu: Bool { windows.contains { $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) } }

    /// Whether the Mac's own tool for screenshots covers the screen.
    var hasCamera: Bool { windows.contains { $0.name == "screencapture" } }

    /// True while the app under the pointer does not respond. This is when a Mac turns the pointer into a spinning ball.
    func isStuck(at p: CGPoint) -> Bool {
        guard let connection = Self.connection, let isUnresponsive = Self.isUnresponsive, let serialNumber = Self.serialNumber,
              let app = windows.first(where: { $0.layer == 0 && $0.frame.contains(p) })?.app else { return false }
        var number = ProcessSerialNumber()
        return serialNumber(app, &number) == 0 && isUnresponsive(connection, &number)
    }

    /// True while the app in front fills a screen and keeps it awake: a film, a call or a presentation.
    ///
    /// Tools whose only job is to keep a Mac awake do not count, and neither does a window that is merely large.
    func isWatching(on screen: CGRect) -> Bool {
        guard let front = windows.first(where: { $0.layer == 0 })?.app else { return false }
        // In full screen the frontmost window can be a thin toolbar, so look at all of the app's windows.
        let fills = windows.contains { $0.app == front && $0.layer == 0 && $0.frame.width >= screen.width && $0.frame.height >= screen.height && $0.frame.intersects(screen) }
        guard fills else { return false }
        var all: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess, let processes = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let kinds = [kIOPMAssertPreventUserIdleDisplaySleep as String, kIOPMAssertionTypeNoDisplaySleep as String]
        return processes.contains { process, assertions in
            assertions.contains { a in
                guard kinds.contains(a[kIOPMAssertionTypeKey as String] as? String ?? "") else { return false }
                // Safari's films are played by a helper.
                return process.int32Value == front || a["AssertionOnBehalfOfPID"] as? pid_t == front || (a["Process Name"] as? String ?? "").hasPrefix("com.apple.WebKit")
            }
        }
    }

    #if DEBUG
    /// What `isWatching` goes by, for the log.
    var summary: String {
        let front = windows.first { $0.layer == 0 }?.app ?? 0
        var all: Unmanaged<CFDictionary>?
        IOPMCopyAssertionsByProcess(&all)
        let awake = (all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] ?? [:]).flatMap { process, list in list.map { "\(process) \($0[kIOPMAssertionTypeKey as String] ?? "") \($0["AssertName"] ?? "")" } }.filter { $0.contains("Display") }
        return "front \(front), its windows \(windows.filter { $0.app == front }.map { "\($0.layer): \($0.frame)" }), awake \(awake)"
    }
    #endif

    // Not in Apple's documentation. Without them the cat just doesn't notice stuck apps.
    private typealias Connection = @convention(c) () -> UInt32
    private typealias IsUnresponsive = @convention(c) (UInt32, UnsafePointer<ProcessSerialNumber>) -> Bool
    private typealias SerialNumber = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private static let connection = SystemPointer.find("CGSMainConnectionID", as: Connection.self)?()
    private static let isUnresponsive = SystemPointer.find("CGSEventIsAppUnresponsive", as: IsUnresponsive.self)
    private static let serialNumber = SystemPointer.find("GetProcessForPID", as: SerialNumber.self)
}
