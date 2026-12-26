import Foundation

/// The floating Quick Search panel and the menu bar list.
public enum QuickSearch {
    public static let limit = 8
    public static let recentDownloadCount = 10

    /// The best few matches for `text`, which is parsed like the main search:
    /// names starting with a search word first, then names containing one,
    /// then files that only match by the text inside them; newest first
    /// within each.
    public static func results(
        for text: String, in items: [FileItem], text recognized: (FileItem) -> String?
    ) -> [FileItem] {
        let query = SearchQuery(parsing: text)
        guard !query.isEmpty else { return [] }
        let ranked = items.compactMap { item -> (Int, FileItem)? in
            let content = recognized(item)
            guard query.matches(item, text: content) else { return nil }
            return (rank(item, terms: query.terms), item)
        }
        return ranked
            .sorted { a, b in a.0 != b.0 ? a.0 < b.0 : FileItem.newestFirst(a.1, b.1) }
            .prefix(limit)
            .map(\.1)
    }

    /// The newest files in Downloads, by when they arrived.
    public static func recentDownloads(
        in items: [FileItem], downloads: FolderLocation, limit: Int = recentDownloadCount
    ) -> [FileItem] {
        let arrived: (FileItem) -> Date = { $0.dateAdded ?? $0.relevantDate ?? .distantPast }
        return Array(items.filter { downloads.contains(path: $0.url.path) }
            .sorted { arrived($0) > arrived($1) }
            .prefix(limit))
    }

    private static func rank(_ item: FileItem, terms: [String]) -> Int {
        guard !terms.isEmpty else { return 1 }
        let name = item.name.lowercased()
        if terms.contains(where: name.hasPrefix) { return 0 }
        return terms.allSatisfy(name.contains) ? 1 : 2
    }
}
