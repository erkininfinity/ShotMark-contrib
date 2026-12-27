import AppKit
import Carbon

@main
struct LaunchTests {
    static func main() {
        let open = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEOpenApplication,
                                          targetDescriptor: nil, returnID: -1, transactionID: 0)
        precondition(CaptureLaunch.isManual(open, isDefault: true))
        precondition(!CaptureLaunch.isManual(open, isDefault: false))
        precondition(!CaptureLaunch.isManual(nil, isDefault: true))
        for reason in [keyAELaunchedAsLogInItem, keyAELaunchedAsServiceItem] {
            open.setParam(NSAppleEventDescriptor(enumCode: reason), forKeyword: keyAEPropData)
            precondition(!CaptureLaunch.isManual(open, isDefault: true))
            open.removeParamDescriptor(withKeyword: keyAEPropData)
            open.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: reason)
            precondition(!CaptureLaunch.isManual(open, isDefault: true))
            open.removeParamDescriptor(withKeyword: reason)
        }
        print("PASS: manual open, login, service and session restore")
    }
}
