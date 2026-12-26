import Foundation

/// Renaming a file or folder in place, with Finder's rules.
public enum Rename {
    public enum Problem: Error, Equatable, Sendable {
        case empty, slash, startsWithDot, unchanged
        case taken(String)

        /// What to tell the user.
        public var message: String {
            switch self {
            case .empty: "Type a name."
            case .slash: "A name can't contain “/”."
            case .startsWithDot: "Names starting with “.” are hidden. Pick another name."
            case .unchanged: "That's the current name."
            case .taken(let name): "“\(name)” is already taken in this folder."
            }
        }
    }

    public static func plan(_ item: URL, to newName: String) -> Result<FileMove, Problem> {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.empty) }
        guard !name.contains("/") else { return .failure(.slash) }
        guard !name.hasPrefix(".") else { return .failure(.startsWithDot) }
        guard name != item.lastPathComponent else { return .failure(.unchanged) }
        let target = item.deletingLastPathComponent().appendingPathComponent(name)
        // On a case-insensitive disk "OLD.pdf" exists because it *is* old.pdf: that's a case change, allowed.
        let isCaseChange = name.lowercased() == item.lastPathComponent.lowercased()
        if !isCaseChange && FileManager.default.fileExists(atPath: target.path) {
            return .failure(.taken(name))
        }
        return .success(FileMove(from: item, to: target))
    }
}

/// The "Go to Folder" field (⌘L): turns typed text into a folder to open.
public enum GoToFolder {
    /// Expands `~` and paths relative to `current`. A file opens its folder;
    /// a path that doesn't exist gives nil.
    public static func resolve(_ text: String, from current: URL,
                               home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        var path = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        if path == "~" { path = home.path } else if path.hasPrefix("~/") { path = home.path + path.dropFirst(1) }
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : current.appendingPathComponent(path)
        let resolved = url.standardizedFileURL
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isFolder) else { return nil }
        return isFolder.boolValue ? resolved : resolved.deletingLastPathComponent()
    }
}
