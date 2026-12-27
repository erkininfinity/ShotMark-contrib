import AppKit
import Carbon
import UniformTypeIdentifiers

/// Borderless full-screen panel above everything, including the menu bar and full-screen apps.
final class OverlayWindow: NSPanel {
    weak var session: CaptureSession?

    // Handle Esc before a text view, the palette or a drawing tool consumes it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == kVK_Escape, NSApp.modalWindow == nil, let session {
            session.cancel()
            return
        }
        super.sendEvent(event)
    }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .screenSaver
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// One screenshot in progress: an overlay per screen, a single selection across them.
final class CaptureSession: NSObject, NSSharingServicePickerDelegate {
    static private(set) var current: CaptureSession?

    private var windows: [OverlayWindow] = []
    private var canvases: [CanvasView] = []
    private var previousApp: NSRunningApplication?
    private var captureTask: Task<Void, Never>?
    private let escape = HotKey(id: 0)
    private var sharePicker: NSSharingServicePicker?
    private var uploadTask: URLSessionDataTask?
    private var processing = false

    // The launcher may still have keyboard focus before the panels become key.
    // Only reserve Esc for the lifetime of a capture, never inside a system dialog.
    private func listenForEscape() {
        guard Self.current === self else { return }
        escape.register(keyCode: UInt32(kVK_Escape), modifiers: 0) { [weak self] in
            guard NSApp.modalWindow == nil, self?.sharePicker == nil else { return }
            self?.cancel()
        }
    }

    private func setProcessing(_ message: String?) {
        processing = message != nil
        canvases.forEach { $0.setProcessing(message) }
    }

    /// Modal dialogs must appear above the capture overlays.
    private func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        escape.unregister()
        windows.forEach { $0.level = .statusBar }
        defer {
            windows.forEach { $0.level = .screenSaver }
            listenForEscape()
        }
        NSApp.activate()
        alert.window.level = .popUpMenu
        return alert.runModal()
    }

    private func showFailure(_ title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        _ = present(alert)
    }

    func shareLink(_ rep: NSBitmapImageRep, screenRect: CGRect) {
        guard !processing else { return }
        let alert = NSAlert()
        alert.messageText = "Загрузить снимок на Catbox?"
        alert.informativeText = "PNG с пометками будет отправлен на catbox.moe и доступен каждому, у кого есть ссылка. Без аккаунта ShotMark не сможет удалить файл. Не публикуйте конфиденциальные данные."
        alert.addButton(withTitle: "Загрузить и скопировать ссылку")
        alert.addButton(withTitle: "Отмена")
        guard present(alert) == .alertFirstButtonReturn else { return }
        guard let png = rep.representation(using: .png, properties: [:]) else {
            showFailure("Не удалось создать PNG", message: "Попробуйте выделить область заново.")
            return
        }
        do {
            let request = try LinkUploader.request(png: png)
            setProcessing("Загрузка на Catbox… Esc — отменить")
            // Ephemeral session: no shared cookies or disk cache for screenshots.
            let network = URLSession(configuration: .ephemeral)
            uploadTask = network.dataTask(with: request) { [weak self] data, response, error in
                let result: Result<URL, Error> = Result {
                    if let error { throw error }
                    guard let data, let response else { throw LinkUploader.UploadError.invalidResponse }
                    return try LinkUploader.link(data: data, response: response)
                }
                network.finishTasksAndInvalidate()
                DispatchQueue.main.async { [weak self] in
                    guard let self, CaptureSession.current === self else { return }
                    self.uploadTask = nil
                    self.setProcessing(nil)
                    switch result {
                    case .success(let url):
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                        NSPasteboard.general.setString(url.absoluteString, forType: .URL)
                        self.close()
                        self.restoreFocus()
                        Toast.show("Ссылка скопирована в буфер обмена", around: screenRect)
                    case .failure(let error):
                        self.showFailure("Не удалось загрузить снимок", message: error.localizedDescription)
                    }
                }
            }
            uploadTask?.resume()
        } catch {
            showFailure("Не удалось загрузить снимок", message: error.localizedDescription)
        }
    }

    func recognizeText(_ image: CGImage, screenRect: CGRect) {
        guard !processing else { return }
        setProcessing("Распознавание текста… Esc — отменить")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try TextRecognizer.recognize(image) }
            DispatchQueue.main.async { [weak self] in
                guard let self, CaptureSession.current === self else { return }
                self.setProcessing(nil)
                switch result {
                case .success(let text) where !text.isEmpty:
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    self.close()
                    self.restoreFocus()
                    Toast.show("Текст скопирован в буфер обмена", around: screenRect)
                case .success:
                    self.showFailure("Текст не найден", message: "Попробуйте выделить область с более крупным и чётким текстом.")
                case .failure(let error):
                    self.showFailure("Не удалось распознать текст", message: error.localizedDescription)
                }
            }
        }
    }

    @MainActor
    static func start(waitForMenu: Bool = false, capture: @escaping @MainActor () async throws -> [Shot],
                      onError: @escaping (Error) -> Void) {
        guard current == nil, NSApp.modalWindow == nil else { return }
        let session = CaptureSession()
        current = session
        session.listenForEscape()
        session.captureTask = Task { @MainActor [weak session] in
            guard let session else { return }
            do {
                if waitForMenu { try await Task.sleep(nanoseconds: 200_000_000) }
                try Task.checkCancellation()
                guard NSApp.modalWindow == nil else { session.close(); return }
                session.previousApp = NSWorkspace.shared.frontmostApplication
                let shots = try await capture()
                // ScreenCaptureKit can complete even after the user cancelled.
                try Task.checkCancellation()
                guard !shots.isEmpty else { throw CaptureError.noDisplays }
                session.captureTask = nil
                session.prepareWindows(shots: shots)
                session.show()
            } catch {
                guard current === session else { return }
                session.close()
                onError(error)
            }
        }
    }

    private func prepareWindows(shots: [Shot]) {
        for shot in shots {
            let window = OverlayWindow(screen: shot.screen)
            window.session = self
            let size = shot.screen.frame.size
            let container = NSView(frame: NSRect(origin: .zero, size: size))
            container.wantsLayer = true

            let background = NSView(frame: container.bounds)
            background.wantsLayer = true
            background.layer?.contents = shot.image
            background.layer?.contentsGravity = .resize
            background.layerContentsRedrawPolicy = .never
            background.autoresizingMask = [.width, .height]

            let canvas = CanvasView(frame: container.bounds, image: shot.image)
            canvas.session = self
            canvas.autoresizingMask = [.width, .height]

            container.addSubview(background)
            container.addSubview(canvas)
            window.contentView = container
            windows.append(window)
            canvases.append(canvas)
        }
    }

    private func show() {
        NSApp.unhideWithoutActivation()
        let mouse = NSEvent.mouseLocation
        let keyIndex = windows.firstIndex { NSMouseInRect(mouse, $0.frame, false) } ?? 0
        for window in windows {
            window.orderFrontRegardless()
        }
        NSApp.activate()
        windows[keyIndex].makeKeyAndOrderFront(nil)
        windows[keyIndex].makeFirstResponder(canvases[keyIndex])
        NSCursor.crosshair.set()
    }

    /// A new selection on one screen drops the selection on the others.
    func canvasWillStartSelection(_ canvas: CanvasView) {
        for other in canvases where other !== canvas {
            other.reset()
        }
    }

    func cancel() {
        guard Self.current === self else { return }
        let wasVisible = !windows.isEmpty
        close()
        if wasVisible { restoreFocus() }
    }

    /// Hands focus back to the app that was active before the hotkey.
    private func restoreFocus() {
        if let previousApp, previousApp != NSRunningApplication.current, !previousApp.isTerminated,
           previousApp.activate(from: NSRunningApplication.current, options: []) {
            return
        }
        NSApp.hide(nil)
    }

    func copy(_ rep: NSBitmapImageRep, screenRect: CGRect) {
        close()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        if let png = rep.representation(using: .png, properties: [:]) {
            pasteboard.setData(png, forType: .png)
        }
        if let tiff = rep.tiffRepresentation(using: .lzw, factor: 0) {
            pasteboard.setData(tiff, forType: .tiff)
        }
        restoreFocus()
        Toast.show("Скопировано в буфер обмена", around: screenRect)
    }

    // Keep the session alive behind the system panel until the file is actually written.
    private func saveImage(_ write: () throws -> Bool) -> Bool {
        escape.unregister()
        defer { listenForEscape() }
        let active = windows.first { $0.isKeyWindow }
        windows.forEach { $0.orderOut(nil) }
        do {
            if try write() {
                close()
                restoreFocus()
                return true
            }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
        windows.forEach { $0.orderFrontRegardless() }
        active?.makeKeyAndOrderFront(nil)
        return false
    }

    func saveToDesktop(_ rep: NSBitmapImageRep, screenRect: CGRect) {
        let saved = saveImage {
            let desktop = try FileManager.default.url(for: .desktopDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: false)
            _ = try ScreenshotFile.savePNG(rep, in: desktop)
            return true
        }
        if saved { Toast.show("PNG сохранён на рабочем столе", around: screenRect) }
    }

    func saveAs(_ rep: NSBitmapImageRep) {
        _ = saveImage {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png, .jpeg]
            panel.canCreateDirectories = true
            panel.isExtensionHidden = false
            panel.nameFieldStringValue = ScreenshotFile.filename()
            if panel.directoryURL == nil {
                panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            }
            NSApp.activate()
            guard panel.runModal() == .OK, let url = panel.url else { return false }
            try ScreenshotFile.write(rep, to: url)
            return true
        }
    }

    /// Shows the system share picker under `anchor`; the overlay stays up until a service is chosen.
    func share(_ rep: NSBitmapImageRep, from anchor: NSView) {
        // A file with a readable name, not a bare image: messengers and Mail keep the name and the PNG as is.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ShotMark", isDirectory: true)
        let url = dir.appendingPathComponent(ScreenshotFile.filename())
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try rep.representation(using: .png, properties: [:])?.write(to: url)
        } catch {
            _ = present(NSAlert(error: error))
            return
        }
        // The picker is a menu/popover: it would open under a screen-saver-level window.
        escape.unregister()
        for window in windows { window.level = .statusBar }
        let picker = NSSharingServicePicker(items: [url])
        picker.delegate = self
        sharePicker = picker
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        guard Self.current === self else { return }
        sharePicker = nil
        if service == nil {
            // Dismissed: back to editing.
            for window in windows { window.level = .screenSaver }
            listenForEscape()
            return
        }
        // The service brings up its own window (AirDrop, Messages, Mail…); it must not end up under the overlay.
        close()
    }

    private func close() {
        guard Self.current === self else { return }
        CaptureSession.current = nil
        escape.unregister()
        captureTask?.cancel()
        captureTask = nil
        uploadTask?.cancel()
        uploadTask = nil
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows.removeAll()
        canvases.removeAll()
    }
}

/// Small "copied" bubble that fades out by itself.
enum Toast {
    private static var window: NSPanel?

    static func show(_ text: String, around rect: CGRect) {
        window?.orderOut(nil)
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 28, height: label.frame.height + 14)

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .hudWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .darkAqua)
        effect.maskImage = ToolbarView.roundedMask(radius: size.height / 2)
        label.frame.origin = NSPoint(x: 14, y: 7)
        effect.addSubview(label)

        let origin = NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        let panel = NSPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = effect
        panel.orderFrontRegardless()
        window = panel

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                if window === panel { window = nil }
            })
        }
    }
}
