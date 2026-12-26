import AppKit
import Carbon.HIToolbox

/// Listens for one key combination.
@MainActor
final class Recorder: ObservableObject {
    /// True while any recorder listens. Key monitors run in no fixed order, so the
    /// app's own shortcuts check this and stay out of the way.
    private(set) static var isActive = false
    @Published private(set) var recording = false { didSet { Self.isActive = recording } }
    private var monitor: Any?
    private var resign: NSObjectProtocol?

    func start(_ done: @escaping (Hotkey) -> Void) {
        guard !recording else { return }
        recording = true
        // skhd taps the keyboard before any app does, so keys that are already taken would
        // fire instead of being recorded. Secure input hides them from it for a moment.
        EnableSecureEventInput()
        resign = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == kVK_Escape, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty { self.stop(); return nil }
            if let hk = Self.hotkey(event) { self.stop(); done(hk) } else { NSSound.beep() }
            return nil
        }
    }

    func stop() {
        guard recording else { return }
        recording = false
        DisableSecureEventInput()
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resign { NotificationCenter.default.removeObserver(resign) }
        monitor = nil; resign = nil
    }

    private static let named: [Int: String] = [
        kVK_Return: "return", kVK_Tab: "tab", kVK_Space: "space", kVK_Delete: "backspace", kVK_Escape: "escape",
        kVK_ForwardDelete: "delete", kVK_Home: "home", kVK_End: "end", kVK_PageUp: "pageup", kVK_PageDown: "pagedown",
        kVK_LeftArrow: "left", kVK_RightArrow: "right", kVK_UpArrow: "up", kVK_DownArrow: "down",
        kVK_F1: "f1", kVK_F2: "f2", kVK_F3: "f3", kVK_F4: "f4", kVK_F5: "f5", kVK_F6: "f6", kVK_F7: "f7", kVK_F8: "f8",
        kVK_F9: "f9", kVK_F10: "f10", kVK_F11: "f11", kVK_F12: "f12",
    ]

    static func hotkey(_ e: NSEvent) -> Hotkey? {
        var mods = Set<Hotkey.Mod>()
        if e.modifierFlags.contains(.command) { mods.insert(.cmd) }
        if e.modifierFlags.contains(.option) { mods.insert(.alt) }
        if e.modifierFlags.contains(.control) { mods.insert(.ctrl) }
        if e.modifierFlags.contains(.shift) { mods.insert(.shift) }
        let key: String
        if let n = named[Int(e.keyCode)] { key = n }
        else if let c = e.characters(byApplyingModifiers: [])?.lowercased(), c.wholeMatch(of: #/[a-z0-9]/#) != nil { key = c }
        else { key = String(format: "0x%02X", e.keyCode) }        // how skhd spells punctuation
        // A bare letter would swallow ordinary typing everywhere.
        let isFunctionKey = key.wholeMatch(of: #/f\d+/#) != nil
        guard isFunctionKey || !mods.subtracting([.shift]).isEmpty else { return nil }
        return Hotkey(mods: mods, key: key)
    }
}
