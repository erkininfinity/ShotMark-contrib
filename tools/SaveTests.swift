import AppKit

@main
struct SaveTests {
    static func main() throws {
        let name = "ShotMark.Tests." + UUID().uuidString
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 6,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let date = Date()
        let existing = folder.appendingPathComponent(ScreenshotFile.filename(at: date))
        let sentinel = Data("keep".utf8)
        try sentinel.write(to: existing)
        let a = try ScreenshotFile.savePNG(image, in: folder, at: date)
        let b = try ScreenshotFile.savePNG(image, in: folder, at: date)
        let original = try Data(contentsOf: existing)
        precondition(original == sentinel && a != b)
        for url in [a, b] {
            let bytes = try Data(contentsOf: url)
            precondition(bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
            precondition(url.pathExtension == "png" && NSBitmapImageRep(data: bytes)?.pixelsWide == 8)
        }
        precondition(a.lastPathComponent.hasSuffix(" (2).png"))
        precondition(b.lastPathComponent.hasSuffix(" (3).png"))
        for ext in ["PNG", "jpg", "jpeg"] {
            let url = folder.appendingPathComponent("image." + ext)
            try ScreenshotFile.write(image, to: url)
            let bytes = try Data(contentsOf: url)
            precondition(bytes.starts(with: ext == "PNG" ? [137, 80, 78, 71] : [255, 216]))
            precondition(NSBitmapImageRep(data: bytes)?.pixelsHigh == 6)
        }
        precondition((try? ScreenshotFile.savePNG(image, in: existing)) == nil)
        let unchanged = try Data(contentsOf: existing)
        precondition(unchanged == sentinel)
        print("PASS: duplicate names, no overwrite, PNG/JPEG and write error")
    }
}
