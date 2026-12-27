import AppKit

enum ScreenshotFile {
    static func filename(at date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'в' HH.mm.ss"
        return "Снимок экрана \(formatter.string(from: date)).png"
    }

    static func write(_ image: NSBitmapImageRep, to url: URL) throws {
        let jpeg = ["jpg", "jpeg"].contains(url.pathExtension.lowercased())
        let data = jpeg
            ? image.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
            : image.representation(using: .png, properties: [:])
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
    }

    static func savePNG(_ image: NSBitmapImageRep, in folder: URL, at date: Date = Date()) throws -> URL {
        guard let png = image.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let first = folder.appendingPathComponent(filename(at: date))
        let stem = first.deletingPathExtension().lastPathComponent
        var url = first
        var number = 1
        while true {
            do {
                // Exclusive creation also protects files created by another process.
                try png.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                number += 1
                url = folder.appendingPathComponent("\(stem) (\(number)).png")
            }
        }
    }
}
