import AppKit
import MrigoraCore

/// Generates throwaway files so snapshots show real Quick Look thumbnails
/// and believable totals without reading anyone's own files.
enum SampleFiles {
    private static let day: TimeInterval = 86_400
    private static let mb: Int64 = 1_000_000
    private static let gb: Int64 = 1_000_000_000

    private struct Spec {
        let name: String
        let type: String
        let daysAgo: Double
        var colors: (NSColor, NSColor)?
        var bytes: Int64?
        var from: [String] = []
    }

    private static let specs: [Spec] = [
        Spec(name: "Beach sunset.png", type: "public.png", daysAgo: 0.2, colors: (.systemOrange, .systemPink)),
        Spec(name: "Screenshot 2026-10-21 at 09.14.png", type: "public.png", daysAgo: 1,
             colors: (.systemBlue, .systemTeal)),
        Spec(name: "Mountains.png", type: "public.png", daysAgo: 2, colors: (.systemIndigo, .systemPurple),
             from: ["https://images.unsplash.com/photo-1", "https://unsplash.com/photos/mountains"]),
        Spec(name: "Team offsite.png", type: "public.png", daysAgo: 4, colors: (.systemGreen, .systemYellow),
             from: ["https://files.slack.com/files-pri/T1/offsite.png"]),
        Spec(name: "Screenshot 2026-08-02 at 18.40.png", type: "public.png", daysAgo: 80,
             colors: (.systemGray, .white)),
        Spec(name: "Invoice October.pdf", type: "com.adobe.pdf", daysAgo: 3, bytes: 240_000,
             from: ["https://mail-attachment.googleusercontent.com/a", "https://mail.google.com/mail/u/0"]),
        Spec(name: "Pitch deck.pdf", type: "com.adobe.pdf", daysAgo: 6, bytes: 8 * mb,
             from: ["https://drive.usercontent.google.com/download?id=1"]),
        Spec(name: "Meeting notes.txt", type: "public.plain-text", daysAgo: 2.5),
        Spec(name: "Logo ideas.png", type: "public.png", daysAgo: 9, colors: (.systemPink, .systemPurple),
             from: ["https://files.oaiusercontent.com/file-abc", "https://chatgpt.com/c/1"]),
        Spec(name: "Launch video.mov", type: "com.apple.quicktime-movie", daysAgo: 12, bytes: 2 * gb + 400 * mb),
        Spec(name: "Old installer.dmg", type: "com.apple.disk-image-udif", daysAgo: 140, bytes: 620 * mb,
             from: ["https://download.example.com/app.dmg", "https://www.example.com/download"]),
        Spec(name: "Podcast episode.mp3", type: "public.mp3", daysAgo: 20, bytes: 48 * mb),
        Spec(name: "Archive 2025.zip", type: "public.zip-archive", daysAgo: 200, bytes: 900 * mb,
             from: ["https://objects.githubusercontent.com/a", "https://github.com/org/repo/releases"]),
    ]

    @MainActor
    static func make() throws -> [FileItem] {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrigora-sample-files", isDirectory: true)
        let downloads = folder.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)

        var items = try specs.map { spec -> FileItem in
            // Downloaded files live in a Downloads folder so "forgotten downloads" has something to find.
            let url = (spec.from.isEmpty ? folder : downloads).appendingPathComponent(spec.name)
            if let colors = spec.colors {
                try gradientPNG(from: colors.0, to: colors.1, label: String(spec.name.prefix(1))).write(to: url)
            } else {
                try Data("Sample \(spec.name)\n".utf8).write(to: url)
            }
            let size = spec.bytes ?? Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0)
            return FileItem(url: url, bytes: size, contentType: spec.type,
                            dateAdded: Date().addingTimeInterval(-spec.daysAgo * day), lastUsed: nil,
                            modified: nil, whereFroms: spec.from)
        }

        for app in ["/System/Applications/Notes.app", "/System/Applications/Calendar.app"]
        where FileManager.default.fileExists(atPath: app) {
            items.append(FileItem(url: URL(fileURLWithPath: app), bytes: 0,
                                  contentType: "com.apple.application-bundle",
                                  dateAdded: Date().addingTimeInterval(-6 * day), lastUsed: nil, modified: nil,
                                  whereFroms: []))
        }
        return items.sorted(by: FileItem.newestFirst)
    }

    private static func gradientPNG(from start: NSColor, to end: NSColor, label: String) throws -> Data {
        let size = NSSize(width: 640, height: 420)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(starting: start, ending: end)?.draw(in: rect, angle: 35)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 160, weight: .heavy),
                .foregroundColor: NSColor.white.withAlphaComponent(0.85),
            ]
            let text = NSAttributedString(string: label, attributes: attributes)
            text.draw(at: NSPoint(x: rect.midX - text.size().width / 2, y: rect.midY - text.size().height / 2))
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else { throw Snapshots.SnapshotError.noPNG }
        return png
    }
}
