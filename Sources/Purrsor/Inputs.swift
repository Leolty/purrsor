import AppKit
import AudioToolbox
import CatKit
import CoreAudio
import IOKit.pwr_mgt

/// Notices what the person at the Mac is doing. Nothing here needs a permission, and nothing is recorded or sent anywhere.
@MainActor final class Inputs {
    var onEvent: (Cat.Event) -> Void = { _ in }
    /// A menu opened or closed in any app.
    var onMenu: (Bool) -> Void = { _ in }
    /// Keys were pressed. Which ones is none of this app's business, only whether Command or Control was held.
    var onKey: (_ isShortcut: Bool) -> Void = { _ in }

    // MARK: Buttons, wheel and keys

    // macOS keeps running totals of input events that any app may read. Comparing them once per frame catches every click, and there is no event tap that could slow anything down.
    private struct Totals: Equatable {
        var left = Totals.read(.leftMouseDown), right = Totals.read(.rightMouseDown), other = Totals.read(.otherMouseDown)
        var scroll = Totals.read(.scrollWheel), key = Totals.read(.keyDown)
        static func read(_ type: CGEventType) -> UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: type) }
    }
    private var totals = Totals()
    private var isDown = false

    /// Call once per frame.
    func poll() {
        let t = Totals()
        if t != totals {
            if t.left != totals.left { onEvent(.press(.left)) }
            if t.right != totals.right { onEvent(.press(.right)) }
            if t.other != totals.other { onEvent(.press(.both)) }
            if t.scroll != totals.scroll { onEvent(.scroll) }
            if t.key != totals.key { onKey(!CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: [.maskCommand, .maskControl])) }
            totals = t
        }
        let down = [CGMouseButton.left, .right, .center].contains { CGEventSource.buttonState(.combinedSessionState, button: $0) }
        if isDown, !down { onEvent(.release) }
        isDown = down
    }

    /// Forgets what happened while nobody was looking.
    func skip() { totals = Totals(); isDown = false }

    // MARK: Menus and launching apps

    private var tokens: [NSObjectProtocol] = []
    private var launching: [pid_t: Date] = [:]
    private var launchTimer: Timer?

    init() {
        let distributed = DistributedNotificationCenter.default()
        for (name, open) in [("com.apple.HIToolbox.beginMenuTrackingNotification", true), ("com.apple.HIToolbox.endMenuTrackingNotification", false)] {
            tokens.append(distributed.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.onMenu(open) } })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        func watch(_ name: Notification.Name, _ body: @escaping @MainActor (Inputs, pid_t) -> Void) {
            tokens.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated { if let self, let pid { body(self, pid) } }
            })
        }
        watch(NSWorkspace.willLaunchApplicationNotification) { $0.launch($1, begins: true) }
        watch(NSWorkspace.didLaunchApplicationNotification) { $0.launch($1, begins: false) }
        watch(NSWorkspace.didTerminateApplicationNotification) { $0.launch($1, begins: false) }
        watchVolume()
    }

    private func launch(_ pid: pid_t, begins: Bool) {
        let before = launching.isEmpty
        launching[pid] = begins ? Date() : nil
        launchTimer?.invalidate()
        if !launching.isEmpty {
            // Some apps never say that they are done.
            launchTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.launching = [:]; self?.onEvent(.loading(false)) } }
        }
        if before != launching.isEmpty { onEvent(.loading(!launching.isEmpty)) }
    }

    /// Whether a menu is really on the screen. macOS announces when one closes, but an app that crashes meanwhile says nothing.
    static func isMenuOnScreen() -> Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)) }
    }

    // MARK: Volume

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var level: [Float32] = []
    private lazy var levelListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.volumeMayHaveChanged() } }
    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.followDefaultDevice() } }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let watched = [address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput), address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)]

    private func watchVolume() {
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, deviceListener)
        followDefaultDevice()
    }

    private func followDefaultDevice() {
        for var a in Self.watched where device != kAudioObjectUnknown { AudioObjectRemovePropertyListenerBlock(device, &a, .main, levelListener) }
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice), size = UInt32(MemoryLayout<AudioObjectID>.size), id = AudioObjectID(kAudioObjectUnknown)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr else { return }
        device = id
        for var a in Self.watched where AudioObjectHasProperty(device, &a) { AudioObjectAddPropertyListenerBlock(device, &a, .main, levelListener) }
        level = readLevel()  // plugging in headphones is not a volume change
    }

    private func readLevel() -> [Float32] {
        var volume: Float32 = -1, mute: UInt32 = 0, size = UInt32(4)
        var a = Self.watched[0]
        if AudioObjectHasProperty(device, &a) { AudioObjectGetPropertyData(device, &a, 0, nil, &size, &volume) }
        size = 4
        a = Self.watched[1]
        if AudioObjectHasProperty(device, &a) { AudioObjectGetPropertyData(device, &a, 0, nil, &size, &mute) }
        return [volume, Float32(mute)]
    }

    private func volumeMayHaveChanged() {
        let now = readLevel()
        guard zip(now, level).contains(where: { abs($0 - $1) > 0.004 }) else { return }
        level = now
        onEvent(.volume)
    }

    // MARK: Watching a film

    /// True while the app in front fills the screen and keeps the display awake: a film, a call or a presentation. A pointer should not sit on top of that.
    ///
    /// Tools whose only job is to keep a Mac awake do not count, and neither does a full-screen window that is just large.
    static func isWatching(on display: CGRect) -> Bool {
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowLayer as String] as? Int == 0 }
        guard let front = windows.first?[kCGWindowOwnerPID as String] as? pid_t else { return false }
        // In full screen the frontmost window can be a thin toolbar, so look at all of the app's windows.
        let fills = windows.contains { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == front, let bounds = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            return frame.width >= display.width && frame.height >= display.height && frame.intersects(display)
        }
        guard fills else { return false }
        var all: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess, let processes = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        return processes.contains { process, assertions in
            assertions.contains { a in
                guard [kIOPMAssertPreventUserIdleDisplaySleep as String, kIOPMAssertionTypeNoDisplaySleep as String].contains(a[kIOPMAssertionTypeKey as String] as? String ?? "") else { return false }
                // Safari's films are played by a helper.
                return process.int32Value == front || a["AssertionOnBehalfOfPID"] as? pid_t == front || (a["Process Name"] as? String ?? "").hasPrefix("com.apple.WebKit")
            }
        }
    }
}
