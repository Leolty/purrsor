import AppKit
import CatKit

/// Notices when somebody takes a screenshot with the Mac's own tool.
@MainActor struct Camera {
    private var shyness = Shyness()
    /// The special pointer that was there before the keys were pressed, if any, and the one that came with the tool.
    private var before: String?, crosshair: String?
    private var isOpen = false, lastCheck: CFTimeInterval = 0

    func isUnseen(at now: CFTimeInterval) -> Bool { shyness.isUnseen(at: now) }
    func isGone(at now: CFTimeInterval) -> Bool { shyness.isGone(at: now) }

    /// Call once per frame, and a few times a second while the cat is gone.
    mutating func watch(_ look: SystemPointer.Look, at now: CFTimeInterval) {
        let isNear = isUnseen(at: now) || isGone(at: now), special = look.special
        if !isNear { before = special; crosshair = nil }
        // While a region is chosen, only the pointer gives the tool away. A new shape right after the keys is its crosshair.
        if crosshair == nil, special != before, isUnseen(at: now) { crosshair = special }
        if isNear, now - lastCheck > 0.15 { check(Desk().hasCamera, at: now) }
        shyness.notice(keys: NSEvent.modifierFlags.isSuperset(of: [.command, .shift]), tool: isOpen || (crosshair != nil && special == crosshair), at: now)
    }

    /// The tool can also be opened like any other app, so call this now and then.
    mutating func check(_ hasCamera: Bool, at now: CFTimeInterval) {
        isOpen = hasCamera
        lastCheck = now
    }

    /// Whether the person wants the pointer in their screenshots: "Show Mouse Pointer" in the options of ⇧⌘5.
    static var wantsPointer: Bool {
        let tool = "com.apple.screencapture" as CFString
        CFPreferencesAppSynchronize(tool)
        return CFPreferencesCopyAppValue("showsCursor" as CFString, tool) as? Bool ?? false
    }
}
