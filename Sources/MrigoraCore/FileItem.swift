import Foundation

/// One file as the Library shows it, built from Spotlight metadata.
public struct FileItem: Hashable, Sendable, Identifiable, Codable {
    public let url: URL
    public let bytes: Int64
    public let contentType: String?
    public let dateAdded: Date?
    public let lastUsed: Date?
    public let modified: Date?
    /// Download sources macOS recorded, most specific first.
    public let whereFroms: [String]
    /// The camera or phone that took a photo or video, such as "iPhone 14 Pro".
    public let cameraModel: String?

    public var id: URL { url }

    private enum CodingKeys: String, CodingKey {
        case url, bytes, contentType, dateAdded, lastUsed, modified, whereFroms, cameraModel
    }

    public var name: String { url.lastPathComponent }
    public var category: FileCategory? {
        if contentType == Self.macBinaryType { return nil }
        if contentType == Self.transportStreamType, bytes < Self.minimumTransportStreamBytes { return nil }
        return FileCategory(contentTypeIdentifier: contentType)
    }

    /// Spotlight types every `.bin` file as MacBinary, an archive format
    /// nobody uses any more; in practice they are app and game data.
    private static let macBinaryType = "com.apple.macbinary-archive"
    /// Spotlight types every `.ts` file as video, TypeScript source included.
    /// Real transport-stream recordings are megabytes; source files are not.
    private static let transportStreamType = "public.mpeg-2-transport-stream"
    private static let minimumTransportStreamBytes: Int64 = 1_000_000

    /// The date that best answers "when did I last deal with this?": the
    /// later of last opened and last changed. The added date only counts
    /// when neither is known, because cloud drives such as OneDrive reset
    /// it every time they sync a file down.
    public var relevantDate: Date? {
        [lastUsed, modified].compactMap { $0 }.max() ?? dateAdded
    }

    /// True for files in OneDrive, Google Drive, Dropbox (CloudStorage) or iCloud Drive.
    public var isInCloudDrive: Bool {
        let path = url.path
        return path.contains("/Library/CloudStorage/")
            || path.contains("/Library/Mobile Documents/com~apple~CloudDocs/")
    }

    /// The added date, or nil when it is only the cloud drive's last sync time.
    public var meaningfulDateAdded: Date? {
        isInCloudDrive ? nil : dateAdded
    }

    public init(
        url: URL, bytes: Int64, contentType: String?, dateAdded: Date?,
        lastUsed: Date?, modified: Date?, whereFroms: [String], cameraModel: String? = nil
    ) {
        self.url = url
        self.bytes = bytes
        self.contentType = contentType
        self.dateAdded = dateAdded
        self.lastUsed = lastUsed
        self.modified = modified
        self.whereFroms = whereFroms
        self.cameraModel = cameraModel
    }

    /// Builds an item from Spotlight attribute values keyed by attribute name.
    public init?(attributes: [String: Any]) {
        guard let path = attributes[SpotlightKey.path] as? String else { return nil }
        self.init(
            url: URL(fileURLWithPath: Self.userFacingPath(path)),
            bytes: (attributes[SpotlightKey.size] as? NSNumber)?.int64Value ?? 0,
            contentType: attributes[SpotlightKey.contentType] as? String,
            dateAdded: attributes[SpotlightKey.dateAdded] as? Date,
            lastUsed: attributes[SpotlightKey.lastUsed] as? Date,
            modified: attributes[SpotlightKey.modified] as? Date,
            whereFroms: attributes[SpotlightKey.whereFroms] as? [String] ?? [],
            cameraModel: attributes[SpotlightKey.cameraModel] as? String)
    }

    /// Spotlight can report files by their location on the data volume,
    /// "/System/Volumes/Data/Users/…", which is the same file as "/Users/…".
    public static func userFacingPath(_ path: String) -> String {
        let dataVolume = "/System/Volumes/Data"
        guard path.hasPrefix(dataVolume + "/") else { return path }
        return String(path.dropFirst(dataVolume.count))
    }

    public static func newestFirst(_ lhs: FileItem, _ rhs: FileItem) -> Bool {
        (lhs.relevantDate ?? .distantPast) > (rhs.relevantDate ?? .distantPast)
    }
}

/// Spotlight attribute names the Library reads.
public enum SpotlightKey {
    public static let path = "kMDItemPath"
    public static let size = "kMDItemFSSize"
    public static let contentType = "kMDItemContentType"
    public static let contentTypeTree = "kMDItemContentTypeTree"
    public static let dateAdded = "kMDItemDateAdded"
    public static let lastUsed = "kMDItemLastUsedDate"
    public static let modified = "kMDItemContentModificationDate"
    public static let whereFroms = "kMDItemWhereFroms"
    public static let cameraModel = "kMDItemAcquisitionModel"

    public static let all = [path, size, contentType, dateAdded, lastUsed, modified, whereFroms, cameraModel]
}

/// Decides which Spotlight results belong in the Library: the user's own
/// files and apps, not caches, hidden folders or the insides of packages.
public enum LibraryFilter {
    private static let packageExtensions: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "bundle", "framework", "plugin", "appex",
        "xcodeproj", "xcworkspace", "xcassets", "pkg", "rtfd", "pages", "numbers", "key",
    ]
    private static let skippedFolders: Set<String> = ["node_modules", "DerivedData", "Pods"]

    public static func isUserVisible(
        path: String, home: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> Bool {
        if path.hasPrefix("/Applications/") {
            return !hasPackageAncestor(Array(path.split(separator: "/").dropFirst()))
        }
        let homePrefix = home.hasSuffix("/") ? home : home + "/"
        guard path.hasPrefix(homePrefix) else { return false }

        let components = path.dropFirst(homePrefix.count).split(separator: "/").map(String.init)
        guard let first = components.first else { return false }
        if first == "Library", !isCloudDrive(components) { return false }
        if components.contains(where: { $0.hasPrefix(".") || skippedFolders.contains($0) }) {
            return false
        }
        return !hasPackageAncestor(components.map { Substring($0) })
    }

    /// OneDrive, Google Drive, Dropbox and iCloud Drive keep the user's own
    /// files inside ~/Library, so those folders count as theirs.
    private static func isCloudDrive(_ components: [String]) -> Bool {
        guard components.count > 2 else { return false }
        return components[1] == "CloudStorage"
            || (components[1] == "Mobile Documents" && components[2] == "com~apple~CloudDocs")
    }

    /// True when any folder above the last component is a package.
    private static func hasPackageAncestor(_ components: [Substring]) -> Bool {
        components.dropLast().contains { component in
            packageExtensions.contains((String(component) as NSString).pathExtension.lowercased())
        }
    }
}
