import Foundation

/// A place in the sidebar's Locations section. Standard folders such as
/// Documents also cover their copies in cloud drives, because OneDrive and
/// iCloud can keep the user's real Desktop and Documents there. Downloads
/// is the exception: it means what arrived on this Mac, so a cloud drive's
/// Downloads (filled from a phone or another computer) stays under that drive.
public struct FolderLocation: Hashable, Sendable, Identifiable {
    public let name: String
    public let symbol: String
    public let roots: [URL]

    public var id: String { name }

    public init(name: String, symbol: String, roots: [URL]) {
        self.name = name
        self.symbol = symbol
        self.roots = roots
    }

    public func contains(path: String) -> Bool {
        roots.contains { root in path.hasPrefix(root.path.hasSuffix("/") ? root.path : root.path + "/") }
    }

    private static let thisMacOnly = "Downloads"

    private static let standardFolders: [(name: String, symbol: String)] = [
        ("Desktop", "menubar.dock.rectangle"), ("Documents", "folder"), ("Downloads", "arrow.down.circle"),
        ("Pictures", "photo.on.rectangle"), ("Movies", "film.stack"), ("Music", "music.note.list"),
    ]

    /// Desktop, Documents and the rest, each with any same-named folder at
    /// the top of a cloud drive.
    public static func standard(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [FolderLocation] {
        let drives = cloudDrives(home: home)
        return standardFolders.map { folder in
            let local = home.appendingPathComponent(folder.name, isDirectory: true)
            let cloud = folder.name == Self.thisMacOnly ? [] : drives.flatMap(\.roots)
                .map { $0.appendingPathComponent(folder.name, isDirectory: true) }
                .filter(isDirectory)
            return FolderLocation(name: folder.name, symbol: folder.symbol, roots: [local] + cloud)
        }
    }

    /// OneDrive, Google Drive, Dropbox and others in ~/Library/CloudStorage,
    /// plus iCloud Drive, sorted by name.
    public static func cloudDrives(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [FolderLocation] {
        let storage = home.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        let providers = (try? FileManager.default.contentsOfDirectory(
            at: storage, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        // Rebuild each URL from `storage`: the listing can resolve symlinks
        // (such as /var → /private/var), and paths must match Spotlight's.
        var drives = providers.map { storage.appendingPathComponent($0.lastPathComponent, isDirectory: true) }
            .filter(isDirectory)
            .map { FolderLocation(name: friendlyName($0.lastPathComponent), symbol: "cloud", roots: [$0]) }
        let iCloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if isDirectory(iCloud) {
            drives.append(FolderLocation(name: "iCloud Drive", symbol: "icloud", roots: [iCloud]))
        }
        return drives.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// "OneDrive-Personal" → "OneDrive", "GoogleDrive-you@example.com" → "Google Drive".
    static func friendlyName(_ folder: String) -> String {
        let provider = folder.split(separator: "-", maxSplits: 1).first.map(String.init) ?? folder
        return switch provider {
        case "GoogleDrive": "Google Drive"
        case "OneDrive": "OneDrive"
        case "Dropbox": "Dropbox"
        case "Box": "Box"
        default: provider
        }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
