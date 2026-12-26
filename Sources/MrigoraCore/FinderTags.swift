import Foundation

/// Finder's colour tags, read and written the way Finder stores them.
public enum FinderTags {
    /// Finder's seven colour tags, in its order.
    public static let colors = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]

    public static func tags(of url: URL) -> [String] {
        (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
    }

    /// Adds `tag` to every item, or removes it from all if the first already has it, like Finder.
    public static func toggle(_ tag: String, on items: [URL]) {
        guard let first = items.first else { return }
        let removing = tags(of: first).contains(tag)
        for item in items {
            var names = tags(of: item).filter { $0 != tag }
            if !removing { names.append(tag) }
            try? (item as NSURL).setResourceValue(names, forKey: .tagNamesKey)
        }
    }
}
