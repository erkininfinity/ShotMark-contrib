import AppKit
import Carbon

@main
@MainActor
struct SelectAllTests {
    static func main() {
        _ = NSApplication.shared
        for shot in ScreenCapturer.demoShots() { check(shot) }
    }

    private static func check(_ shot: Shot) {
        let window = OverlayWindow(screen: shot.screen)
        let canvas = CanvasView(frame: CGRect(origin: .zero, size: shot.screen.frame.size), image: shot.image)
        window.contentView = canvas
        window.makeFirstResponder(canvas)
        defer { window.contentView = nil }

        func key(_ code: Int, _ text: String, flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                             windowNumber: window.windowNumber, context: nil, characters: text,
                             charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code))!
        }
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        func commandA(_ character: String) {
            let event = key(kVK_ANSI_A, character, flags: .command)
            precondition(window.performKeyEquivalent(with: event), "⌘A was not handled")
        }

        commandA("a")
        precondition(canvas.selection == canvas.bounds)
        let bars = canvas.subviews.compactMap { $0 as? ToolbarView }
        precondition(bars.count == 2 && bars.allSatisfy { !$0.isHidden && canvas.bounds.contains($0.frame) })
        let blank = canvas.render(canvas.bounds)!
        precondition(blank.pixelsWide == shot.image.width && blank.pixelsHigh == shot.image.height)

        canvas.debugShowEditorState()
        let region = canvas.selection!
        let marked = canvas.render(region)!.tiffRepresentation!
        commandA("ф")
        precondition(canvas.selection == canvas.bounds && canvas.render(region)!.tiffRepresentation == marked)
        let full = canvas.render(canvas.bounds)!
        precondition(full.size == canvas.bounds.size && full.tiffRepresentation != blank.tiffRepresentation)
        commandA("a")
        precondition(canvas.render(canvas.bounds)!.tiffRepresentation == full.tiffRepresentation)
        print("PASS: ⌘A on EN/RU events, unchanged marks, repeated selection, \(full.pixelsWide)×\(full.pixelsHigh)")

        canvas.reset()
        let start = CGPoint(x: region.minX, y: region.minY)
        let end = CGPoint(x: region.maxX, y: region.maxY)
        canvas.mouseDown(with: mouse(.leftMouseDown, start))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, end))
        commandA("a")
        canvas.mouseDragged(with: mouse(.leftMouseDragged, start))
        canvas.mouseUp(with: mouse(.leftMouseUp, start))
        precondition(canvas.selection == canvas.bounds)
        canvas.keyDown(with: key(kVK_ANSI_A, "a"))
        canvas.mouseDown(with: mouse(.leftMouseDown, start))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, end))
        commandA("ф")
        canvas.mouseUp(with: mouse(.leftMouseUp, end))
        precondition(canvas.render(canvas.bounds)!.tiffRepresentation != blank.tiffRepresentation)
        precondition(window.performKeyEquivalent(with: key(kVK_ANSI_Z, "z", flags: .command)))
        precondition(canvas.render(canvas.bounds)!.tiffRepresentation == blank.tiffRepresentation)
        print("PASS: selection drag, unfinished arrow, single undo")

        canvas.reset()
        canvas.debugShowEditorState()
        canvas.keyDown(with: key(kVK_ANSI_T, "t"))
        canvas.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: region.midX, y: region.midY)))
        let text = window.firstResponder as! NSTextView
        text.string = "Тест"
        commandA("ф")
        precondition(text.selectedRange() == NSRange(location: 0, length: 4) && canvas.selection == region)
        canvas.setProcessing("Test")
        commandA("a")
        precondition(canvas.selection == region)
        print("PASS: ⌘A respects text editing and processing")
    }
}
