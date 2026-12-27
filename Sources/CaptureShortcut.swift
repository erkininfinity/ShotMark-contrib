import AppKit
import Carbon

enum CaptureShortcut: String, CaseIterable {
    case shiftCommand9, option9, optionS, f6

    static let preference = "captureShortcut"

    static func load(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: preference).flatMap(Self.init(rawValue:)) ?? .shiftCommand9
    }

    var title: String {
        switch self {
        case .option9: return "⌥9"
        case .optionS: return "⌥S"
        case .f6: return "F6"
        case .shiftCommand9: return "⇧⌘9"
        }
    }

    var code: UInt32 {
        switch self {
        case .option9, .shiftCommand9: return UInt32(kVK_ANSI_9)
        case .optionS: return UInt32(kVK_ANSI_S)
        case .f6: return UInt32(kVK_F6)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .option9, .optionS: return UInt32(optionKey)
        case .f6: return 0
        case .shiftCommand9: return UInt32(shiftKey | cmdKey)
        }
    }
}
