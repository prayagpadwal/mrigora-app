import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Caches Quick Look thumbnails by file and size so scrolling stays smooth.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()

    func image(for url: URL, side: CGFloat) async -> NSImage {
        let key = "\(url.path)#\(Int(side))" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: side, height: side), scale: scale, representationTypes: .thumbnail)
        let image: NSImage
        if let thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            image = thumbnail.nsImage
        } else {
            image = NSWorkspace.shared.icon(forFile: url.path)
        }
        cache.setObject(image, forKey: key)
        return image
    }
}

/// Finder icons by file type, cached. Asking for a specific file's icon
/// reads that file (and can wake a cloud drive), which stalled the app
/// when a long list first appeared.
@MainActor
enum TypeIcon {
    private static var cache: [String: NSImage] = [:]

    static func icon(for url: URL) -> NSImage {
        let ext = url.pathExtension.lowercased()
        let key = url.hasDirectoryPath && ext.isEmpty ? "/folder" : ext
        if let cached = cache[key] { return cached }
        let type: UTType = key == "/folder" ? .folder : UTType(filenameExtension: ext) ?? .data
        let image = NSWorkspace.shared.icon(for: type)
        cache[key] = image
        return image
    }

    static var folder: NSImage { icon(for: URL(fileURLWithPath: "/", isDirectory: true)) }
}

/// A file's Quick Look thumbnail, falling back to its Finder icon.
struct ThumbnailView: View {
    let url: URL
    let side: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: TypeIcon.icon(for: url))
                    .resizable().aspectRatio(contentMode: .fit).opacity(0.4)
            }
        }
        .frame(width: side, height: side)
        .task(id: url) { image = await ThumbnailCache.shared.image(for: url, side: side) }
    }
}
