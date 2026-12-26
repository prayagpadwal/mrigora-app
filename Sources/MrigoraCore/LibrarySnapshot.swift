import Foundation

/// The Library as Spotlight last reported it, saved so the next launch can
/// show it at once instead of starting empty while Spotlight gathers.
public enum LibrarySnapshot {
    public static func load(from url: URL) -> [FileItem]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([FileItem].self, from: data)
    }

    public static func save(_ items: [FileItem], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: url, options: .atomic)
    }
}
