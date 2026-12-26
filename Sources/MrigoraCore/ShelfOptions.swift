import Foundation

/// How a file list is ordered: shelves and search share these.
public enum FileSort: String, CaseIterable, Sendable, Identifiable {
    case newest = "Newest", oldest = "Oldest", largest = "Largest", name = "Name"

    public var id: Self { self }

    public func apply(_ items: [FileItem]) -> [FileItem] {
        switch self {
        case .newest: items.sorted(by: FileItem.newestFirst)
        case .oldest: items.sorted { FileItem.newestFirst($1, $0) }
        case .largest: items.sorted { $0.bytes > $1.bytes }
        case .name: items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}

/// Narrowing a shelf to one kind of file, by extension ("PDF", "DOCX").
public enum KindFilter {
    public struct Kind: Sendable, Equatable, Identifiable {
        public let name: String
        public let count: Int
        public var id: String { name }
    }

    /// Files with no extension are grouped as this.
    public static let other = "Other"

    public static func kind(of item: FileItem) -> String {
        let ext = item.url.pathExtension.uppercased()
        return ext.isEmpty ? other : ext
    }

    /// Kinds present in `items`, most common first, then by name.
    public static func kinds(in items: [FileItem]) -> [Kind] {
        Dictionary(grouping: items, by: kind(of:))
            .map { Kind(name: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    /// Only files of `kind`; nil keeps everything.
    public static func apply(_ kind: String?, to items: [FileItem]) -> [FileItem] {
        guard let kind else { return items }
        return items.filter { self.kind(of: $0) == kind }
    }
}
