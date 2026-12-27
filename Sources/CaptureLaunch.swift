import AppKit
import Carbon

// A login item, a restored session and an explicit open are different launches.
enum CaptureLaunch {
    static func isManual(_ event: NSAppleEventDescriptor?, isDefault: Bool) -> Bool {
        guard isDefault, let event, event.eventID == kAEOpenApplication else { return false }
        let reason = event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        return reason != keyAELaunchedAsLogInItem && reason != keyAELaunchedAsServiceItem
            && event.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem) == nil
            && event.paramDescriptor(forKeyword: keyAELaunchedAsServiceItem) == nil
    }
}
