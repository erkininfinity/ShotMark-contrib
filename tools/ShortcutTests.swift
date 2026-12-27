import AppKit
import Carbon

@main
struct ShortcutTests {
    static func main() {
        let name = "ShotMark.Tests." + UUID().uuidString
        let prefs = UserDefaults(suiteName: name)!
        defer { prefs.removePersistentDomain(forName: name) }
        precondition(CaptureShortcut.load(from: prefs) == .shiftCommand9)
        prefs.set("unknown", forKey: CaptureShortcut.preference)
        precondition(CaptureShortcut.load(from: prefs) == .shiftCommand9)
        let expected: [(CaptureShortcut, Int, Int)] = [
            (.shiftCommand9, kVK_ANSI_9, shiftKey | cmdKey),
            (.option9, kVK_ANSI_9, optionKey),
            (.optionS, kVK_ANSI_S, optionKey),
            (.f6, kVK_F6, 0)
        ]
        for (key, code, modifiers) in expected {
            precondition(key.code == UInt32(code) && key.modifiers == UInt32(modifiers))
            prefs.set(key.rawValue, forKey: CaptureShortcut.preference)
            let reopened = UserDefaults(suiteName: name)!
            precondition(CaptureShortcut.load(from: reopened) == key)
        }
        print("PASS: ⇧⌘9 fallback, four physical shortcuts and saved selection")
    }
}
