import AppKit

/// Pictures and pages drawn in code for `SampleFiles`, so sample screens look
/// like a real Mac without using anyone's photos or documents.
enum SampleArt {
    enum Scene {
        case sunset, mountains, forest, night, desert, sea
        case window(NSColor)
        case logo(NSColor, NSColor)
    }

    private static let pictureSize = NSSize(width: 960, height: 640)
    private static let pageSize = NSSize(width: 612, height: 792)

    static func png(_ scene: Scene) throws -> Data {
        let image = NSImage(size: pictureSize, flipped: false) { rect in
            draw(scene, in: rect)
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else { throw Snapshots.SnapshotError.noPNG }
        return png
    }

    /// One page with a title, a colour band and lines of grey "text".
    static func pdf(title: String, tint: NSColor) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { throw Snapshots.SnapshotError.noBitmap }
        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.beginPDFPage(nil)
        drawPage(title: title, tint: tint)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    // MARK: Pictures

    private static func draw(_ scene: Scene, in rect: NSRect) {
        switch scene {
        case .sunset:
            landscape(in: rect, sky: [0x2B2A5E, 0xE4576B, 0xFFC36B], sun: 0xFFF1C9, hills: [0x7A3B69, 0x4A2850, 0x241A38])
        case .mountains:
            landscape(in: rect, sky: [0x3E7CB8, 0xA9D3EE, 0xF3F7F5], sun: 0xFFFFFF, hills: [0x8FB0C8, 0x54789A, 0x27445F])
        case .forest:
            landscape(in: rect, sky: [0x79B8A4, 0xCFE8C9, 0xFBF4D0], sun: 0xFFFBE0, hills: [0x7FB08A, 0x3F7F62, 0x1C4A3D])
        case .night:
            landscape(in: rect, sky: [0x0B1033, 0x27306F, 0x6A5BA8], sun: 0xF4F1FF, hills: [0x3A3A7C, 0x222457, 0x101230])
        case .desert:
            landscape(in: rect, sky: [0x4FA3C7, 0xF6D8A8, 0xFBE9C6], sun: 0xFFFFFF, hills: [0xE7A866, 0xC9743F, 0x8C4427])
        case .sea:
            landscape(in: rect, sky: [0x2D8BC9, 0x9ADBE8, 0xEAFBF7], sun: 0xFFFDE8, hills: [0x4CB9C4, 0x2389A8, 0x125C82])
        case .window(let tint):
            appWindow(in: rect, tint: tint)
        case .logo(let start, let end):
            logo(in: rect, start: start, end: end)
        }
    }

    private static func landscape(in rect: NSRect, sky: [Int], sun: Int, hills: [Int]) {
        NSGradient(colors: sky.map(color))?.draw(in: rect, angle: -90)
        let disc = NSRect(x: rect.width * 0.62, y: rect.height * 0.48, width: 130, height: 130)
        color(sun).withAlphaComponent(0.25).setFill()
        NSBezierPath(ovalIn: disc.insetBy(dx: -35, dy: -35)).fill()
        color(sun).setFill()
        NSBezierPath(ovalIn: disc).fill()
        for (index, hill) in hills.enumerated() {
            let base = rect.height * (0.50 - 0.15 * Double(index))
            let phase = Double(index) * 2.1
            let ridge = NSBezierPath()
            ridge.move(to: .zero)
            for x in stride(from: 0.0, through: rect.width, by: 6) {
                let t = x / rect.width * 2 * .pi
                ridge.line(to: NSPoint(x: x, y: base + 55 * sin(t * 1.3 + phase) + 22 * sin(t * 3.1 + phase * 2)))
            }
            ridge.line(to: NSPoint(x: rect.width, y: 0))
            ridge.close()
            color(hill).setFill()
            ridge.fill()
        }
    }

    private static func appWindow(in rect: NSRect, tint: NSColor) {
        NSGradient(starting: tint.withAlphaComponent(0.9), ending: tint.blended(withFraction: 0.5, of: .white) ?? tint)?
            .draw(in: rect, angle: 40)
        let window = rect.insetBy(dx: 110, dy: 80)
        fill(window, .white, radius: 20)
        fill(NSRect(x: window.minX, y: window.minY, width: 180, height: window.height), color(0xEEF1F5), radius: 20)
        for row in 0..<5 {
            fill(NSRect(x: window.minX + 26, y: window.maxY - 90 - Double(row) * 48, width: 120, height: 16),
                 row == 0 ? tint : color(0xCBD2DB), radius: 8)
        }
        for (column, height) in [150.0, 230, 180, 290, 250].enumerated() {
            fill(NSRect(x: window.minX + 230 + Double(column) * 96, y: window.minY + 50, width: 62, height: height),
                 tint.withAlphaComponent(0.35 + 0.15 * Double(column)), radius: 10)
        }
    }

    private static func logo(in rect: NSRect, start: NSColor, end: NSColor) {
        fill(rect, color(0xF7F5F2), radius: 0)
        for (index, x) in [0.36, 0.5, 0.64].enumerated() {
            let shape = NSRect(x: rect.width * x - 130, y: rect.midY - 130, width: 260, height: 260)
            let tint = index == 0 ? start : index == 1 ? end : (start.blended(withFraction: 0.5, of: end) ?? end)
            tint.withAlphaComponent(0.72).setFill()
            NSBezierPath(ovalIn: shape).fill()
        }
    }

    // MARK: Pages

    private static func drawPage(title: String, tint: NSColor) {
        fill(NSRect(origin: .zero, size: pageSize), .white, radius: 0)
        fill(NSRect(x: 0, y: 640, width: pageSize.width, height: 152), tint, radius: 0)
        NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 44, weight: .bold), .foregroundColor: NSColor.white,
        ]).draw(at: NSPoint(x: 48, y: 688))
        for (index, width) in [420.0, 500, 470, 300].enumerated() {
            fill(NSRect(x: 48, y: 580 - Double(index) * 32, width: width, height: 13), color(0xD5DAE1), radius: 6)
        }
        for (index, height) in [90.0, 150, 120, 200, 170].enumerated() {
            fill(NSRect(x: 48 + Double(index) * 104, y: 200, width: 76, height: height),
                 tint.withAlphaComponent(0.3 + 0.14 * Double(index)), radius: 6)
        }
        for (index, width) in [500.0, 440, 260].enumerated() {
            fill(NSRect(x: 48, y: 140 - Double(index) * 32, width: width, height: 13), color(0xD5DAE1), radius: 6)
        }
    }

    private static func fill(_ rect: NSRect, _ color: NSColor, radius: Double) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    private static func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255, alpha: 1)
    }
}
