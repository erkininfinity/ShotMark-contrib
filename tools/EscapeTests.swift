import AppKit
import Carbon

// The panels stay offscreen. No desktop capture or input is posted to macOS.
@main
@MainActor
struct EscapeTests {
    static func main() async throws {
        _ = NSApplication.shared
        let screen = NSScreen.main!
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.cgImage!
        let unexpectedError: (Error) -> Void = { fatalError("Cancelled capture reported an error: \($0)") }
        func pending() -> CaptureSession {
            CaptureSession.start(waitForMenu: true, capture: { fatalError("Cancelled request ran") },
                                 onError: unexpectedError)
            return CaptureSession.current!
        }

        // Keep a cancelled request alive until its simulated, non-cancellable result arrives.
        var reply: CheckedContinuation<[Shot], Never>?
        CaptureSession.start(capture: { await withCheckedContinuation { reply = $0 } }, onError: unexpectedError)
        while reply == nil { await Task.yield() }
        let first = CaptureSession.current!
        first.cancel()
        let second = pending()
        CaptureSession.start(capture: { fatalError("Duplicate capture ran") }, onError: unexpectedError)
        precondition(CaptureSession.current === second)
        precondition(second !== first)
        reply!.resume(returning: [Shot(screen: screen, image: image)])
        first.cancel()
        await Task.yield()
        precondition(CaptureSession.current === second)
        second.cancel()
        try await Task.sleep(nanoseconds: 240_000_000)
        precondition(CaptureSession.current == nil)
        print("PASS: cancelled launch, late capture result and immediate restart")

        var receivedError = false
        CaptureSession.start(capture: { throw CaptureError.noDisplays }, onError: { _ in receivedError = true })
        while CaptureSession.current != nil { await Task.yield() }
        precondition(receivedError)
        print("PASS: failed capture releases the session")

        let window = OverlayWindow(screen: screen)
        func key(_ code: Int, _ characters: String) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                             windowNumber: window.windowNumber, context: nil, characters: characters,
                             charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
        }
        let escape = key(kVK_Escape, "\u{1b}")
        for state in ["empty", "selecting", "selection", "palette", "drawing", "text", "processing"] {
            let session = pending()
            window.session = session
            let canvas = CanvasView(frame: window.frame, image: image)
            canvas.session = session
            window.contentView = canvas
            window.makeFirstResponder(canvas)
            func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: 1)!
            }
            if state == "selecting" || state == "selection" {
                canvas.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 40, y: 40)))
                let end = CGPoint(x: 360, y: 260)
                canvas.mouseDragged(with: mouse(.leftMouseDragged, end))
                if state == "selection" { canvas.mouseUp(with: mouse(.leftMouseUp, end)) }
                precondition(canvas.selection != nil)
            } else if state != "empty" {
                canvas.debugShowEditorState()
                precondition(canvas.subviews.filter { $0 is ToolbarView && !$0.isHidden }.count == 3)
                if state == "text" || state == "drawing" {
                    if state == "text" { canvas.keyDown(with: key(kVK_ANSI_T, "t")) }
                    let r = canvas.selection!
                    canvas.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: r.midX, y: r.midY)))
                    if state == "text" {
                        let field = window.firstResponder as! NSTextView
                        field.string = "Тест"
                    }
                }
                if state == "processing" { canvas.setProcessing("Test") }
            }
            precondition(!window.isVisible && CaptureSession.current === session)
            window.sendEvent(escape)
            precondition(CaptureSession.current == nil, "Esc failed in \(state)")
            window.contentView = nil
            print("PASS: one Esc in \(state)")
        }
    }
}
