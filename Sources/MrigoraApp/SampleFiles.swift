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
        var scene: SampleArt.Scene?
        var page: NSColor?
        var bytes: Int64?
        var from: [String] = []
    }

    private static let specs: [Spec] = [
        Spec(name: "Beach sunset.png", type: "public.png", daysAgo: 0.2, scene: .sunset),
        Spec(name: "Pitch deck.pdf", type: "com.adobe.pdf", daysAgo: 0.4, page: .systemIndigo, bytes: 8 * mb,
             from: ["https://drive.usercontent.google.com/download?id=1"]),
        Spec(name: "Mountains.png", type: "public.png", daysAgo: 0.6, scene: .mountains,
             from: ["https://images.unsplash.com/photo-1", "https://unsplash.com/photos/a"]),
        Spec(name: "Screenshot 2026-10-21 at 09.14.png", type: "public.png", daysAgo: 1, scene: .window(.systemBlue)),
        Spec(name: "Invoice October.pdf", type: "com.adobe.pdf", daysAgo: 1.5, page: .systemTeal, bytes: 240_000,
             from: ["https://mail-attachment.googleusercontent.com/a", "https://mail.google.com/mail/u/0"]),
        Spec(name: "Logo ideas.png", type: "public.png", daysAgo: 2, scene: .logo(.systemPink, .systemOrange),
             from: ["https://files.oaiusercontent.com/file-abc", "https://chatgpt.com/c/1"]),
        Spec(name: "Forest walk.png", type: "public.png", daysAgo: 2.5, scene: .forest),
        Spec(name: "Travel plan.pdf", type: "com.adobe.pdf", daysAgo: 3, page: .systemOrange, bytes: 1_200_000,
             from: ["https://mail-attachment.googleusercontent.com/a", "https://mail.google.com/mail/u/0"]),
        Spec(name: "Night sky.png", type: "public.png", daysAgo: 3.5, scene: .night,
             from: ["https://images.unsplash.com/photo-1", "https://unsplash.com/photos/a"]),
        Spec(name: "Dashboard mockup.png", type: "public.png", daysAgo: 4, scene: .window(.systemPurple),
             from: ["https://files.slack.com/files-pri/T1/a.png"]),
        Spec(name: "Desert road.png", type: "public.png", daysAgo: 5, scene: .desert,
             from: ["https://images.unsplash.com/photo-1", "https://unsplash.com/photos/a"]),
        Spec(name: "Quarterly report.pdf", type: "com.adobe.pdf", daysAgo: 5.5, page: .systemPink, bytes: 3 * mb,
             from: ["https://mail-attachment.googleusercontent.com/a", "https://mail.google.com/mail/u/0"]),
        Spec(name: "Sea view.png", type: "public.png", daysAgo: 7, scene: .sea),
        Spec(name: "Launch video.mov", type: "com.apple.quicktime-movie", daysAgo: 12, bytes: 2 * gb + 400 * mb),
        Spec(name: "Demo recording.mp4", type: "public.mpeg-4", daysAgo: 16, bytes: 1 * gb + 100 * mb,
             from: ["https://files.slack.com/files-pri/T1/a.png"]),
        Spec(name: "Podcast episode.mp3", type: "public.mp3", daysAgo: 20, bytes: 48 * mb),
        Spec(name: "Interview.m4a", type: "com.apple.m4a-audio", daysAgo: 24, bytes: 92 * mb),
        Spec(name: "Conference talk.mov", type: "com.apple.quicktime-movie", daysAgo: 420, bytes: 3 * gb + 600 * mb),
        Spec(name: "Screenshot 2026-08-02 at 18.40.png", type: "public.png", daysAgo: 80, scene: .window(.systemGreen)),
        Spec(name: "Old installer.dmg", type: "com.apple.disk-image-udif", daysAgo: 140, bytes: 620 * mb,
             from: ["https://download.example.com/app.dmg", "https://www.example.com/download"]),
        Spec(name: "Archive 2025.zip", type: "public.zip-archive", daysAgo: 200, bytes: 900 * mb,
             from: ["https://objects.githubusercontent.com/a", "https://github.com/org/repo/releases"]),
    ]

    @MainActor
    static func make() throws -> [FileItem] {
        // Not the per-user temporary folder: its path is unique to a Mac and shows in the Inspector.
        let folder = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent("mrigora-sample-files", isDirectory: true)
        let downloads = folder.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)

        var items = try specs.map { spec -> FileItem in
            // Downloaded files live in a Downloads folder so "forgotten downloads" has something to find.
            let url = (spec.from.isEmpty ? folder : downloads).appendingPathComponent(spec.name)
            if let scene = spec.scene {
                try SampleArt.png(scene).write(to: url)
            } else if let tint = spec.page {
                try SampleArt.pdf(title: url.deletingPathExtension().lastPathComponent, tint: tint).write(to: url)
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
}
