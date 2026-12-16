import AppKit
import Carbon.HIToolbox
import SwiftUI

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt // NSEvent.ModifierFlags

    static let standard = Shortcut(keyCode: UInt32(kVK_Space),
                                   modifiers: NSEvent.ModifierFlags([.control, .command]).rawValue)

    var flags: NSEvent.ModifierFlags { .init(rawValue: modifiers) }

    var carbonModifiers: UInt32 {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.shift) { m |= shiftKey }
        return UInt32(m)
    }

    /// Nom de la touche selon la disposition du clavier (AZERTY, QWERTY…).
    var key: String {
        let special: [Int: String] = [
            kVK_Space: "Espace", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
            kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        ]
        if let s = special[Int(keyCode)] { return s }
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { raw in
            _ = UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(keyCode),
                               UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
        }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }

    var isFunctionKey: Bool { key.count > 1 && key.hasPrefix("F") }

    var label: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
    }
}

/// Raccourci global. L'API Carbon ne demande pas l'autorisation d'accessibilité.
@MainActor
final class HotKey {
    static let shared = HotKey()
    var action: () -> Void = {}
    private var ref: EventHotKeyRef?

    private init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.shared.action() } }
            return noErr
        }, 1, &type, nil, nil)
    }

    @discardableResult
    func register(_ s: Shortcut) -> Bool {
        unregister()
        return RegisterEventHotKey(s.keyCode, s.carbonModifiers, EventHotKeyID(signature: 0x5452_4E53, id: 1),
                                   GetApplicationEventTarget(), 0, &ref) == noErr
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}

@MainActor
final class ShortcutRecorder: ObservableObject {
    @Published var recording = false
    @Published var error: String?
    private var monitor: Any?

    func toggle() { recording ? stop() : start() }

    private func start() {
        error = nil
        recording = true
        HotKey.shared.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            self?.handle(e)
            return nil
        }
    }

    func stop() {
        guard recording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        HotKey.shared.register(Preferences.shared.shortcut)
    }

    private func handle(_ e: NSEvent) {
        let flags = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if e.keyCode == UInt16(kVK_Escape), flags.isEmpty { return stop() }
        let new = Shortcut(keyCode: UInt32(e.keyCode), modifiers: flags.rawValue)
        guard !flags.isDisjoint(with: [.command, .option, .control]) || new.isFunctionKey else {
            error = "Ajoutez ⌘, ⌥ ou ⌃ à la touche."
            return
        }
        guard HotKey.shared.register(new) else {
            error = "\(new.label) est déjà utilisé par une autre app."
            return
        }
        Preferences.shared.shortcut = new
        error = nil
        stop()
    }
}
