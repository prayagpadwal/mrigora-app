import Foundation

/// A plain-English search kept in the sidebar; opening it runs it again.
public struct SavedSearch: Codable, Sendable, Identifiable, Hashable {
    public let id: UUID
    public let name: String
    public let text: String

    public init(id: UUID = UUID(), name: String, text: String) {
        self.id = id
        self.name = name
        self.text = text
    }
}

/// The saved searches, in the order they were saved.
public struct SavedSearchList: Codable, Sendable, Equatable {
    public private(set) var searches: [SavedSearch] = []

    public init() {}

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func contains(_ text: String) -> Bool {
        let key = Self.normalized(text).lowercased()
        return searches.contains { $0.text.lowercased() == key }
    }

    /// Adds `text` unless it's empty or already saved.
    public func adding(_ text: String) -> SavedSearchList {
        let trimmed = Self.normalized(text)
        guard !trimmed.isEmpty, !contains(trimmed) else { return self }
        var copy = self
        copy.searches.append(SavedSearch(name: trimmed, text: trimmed))
        return copy
    }

    public func removing(_ id: SavedSearch.ID) -> SavedSearchList {
        var copy = self
        copy.searches.removeAll { $0.id == id }
        return copy
    }

    public static func load(from url: URL) -> SavedSearchList {
        guard let data = try? Data(contentsOf: url) else { return SavedSearchList() }
        return (try? JSONDecoder().decode(SavedSearchList.self, from: data)) ?? SavedSearchList()
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
