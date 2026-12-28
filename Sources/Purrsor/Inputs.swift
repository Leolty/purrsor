import AppKit
import AudioToolbox
import CatKit
import CoreAudio

/// Notices what the person at the Mac is doing. Nothing here needs a permission, and nothing is recorded or sent anywhere.
@MainActor final class Inputs {
    var onEvent: (Cat.Event) -> Void = { _ in }
    /// A menu opened or closed in any app.
    var onMenu: (Bool) -> Void = { _ in }
    /// Apps are starting, or all have started.
    var onLaunch: (Bool) -> Void = { _ in }
    /// Keys were pressed. Which ones is none of this app's business, only whether Command or Control was held.
    var onKey: (_ isShortcut: Bool) -> Void = { _ in }

    // MARK: Buttons, wheel and keys

    // macOS keeps running totals of input events that any app may read. Comparing them once per frame catches every click, and there is no event tap that could slow anything down.
    private struct Totals {
        var left = Totals.read(.leftMouseDown), right = Totals.read(.rightMouseDown), other = Totals.read(.otherMouseDown)
        var scroll = Totals.read(.scrollWheel), key = Totals.read(.keyDown)
        static func read(_ type: CGEventType) -> UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: type) }
    }
    private var totals = Totals()
    private var isDown = false

    /// Call once per frame.
    func poll() {
        let t = Totals()
        let left = t.left != totals.left, right = t.right != totals.right, other = t.other != totals.other
        if left { onEvent(.press(.left)) }
        if right { onEvent(.press(.right)) }
        if other { onEvent(.press(.both)) }

        // A click can begin and end between polls. Pair it with a release even if we never saw the button down.
        let down = [CGMouseButton.left, .right, .center].contains { CGEventSource.buttonState(.combinedSessionState, button: $0) }
        if !down && (isDown || left || right || other) { onEvent(.release) }
        isDown = down

        if t.scroll != totals.scroll { onEvent(.scroll) }
        if t.key != totals.key { onKey(!NSEvent.modifierFlags.isDisjoint(with: [.command, .control])) }
        totals = t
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
            launchTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.launching = [:]; self?.onLaunch(false) } }
        }
        if before != launching.isEmpty { onLaunch(!launching.isEmpty) }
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
}
