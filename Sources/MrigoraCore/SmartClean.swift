import Foundation

/// One Make Space page in two groups: files that are safe to clear (ticked)
/// and files only the user can judge (unticked), each with a reason.
/// A file is listed once, under its safest reason.
public struct SmartClean: Sendable {
    public enum Reason: Hashable, Sendable {
        case duplicate(of: String)
        case installerForInstalledApp(String)
        case oldInstaller, bigOldVideo, oldScreenshot, forgottenDownload, unusedApp

        public var isSafe: Bool {
            switch self {
            case .duplicate, .installerForInstalledApp: true
            default: false
            }
        }

        public var explanation: String {
            switch self {
            case .duplicate(let keeper): "An exact copy of “\(keeper)”, which stays."
            case .installerForInstalledApp(let app): "\(app) is already installed."
            case .oldInstaller: "An installer older than a week. Keep it if you still need to install it."
            case .bigOldVideo: "A big video you haven't opened in \(FileItem.oldVideoAfterDays / 30) months."
            case .oldScreenshot: "A screenshot older than \(FileItem.oldScreenshotAfterDays) days."
            case .forgottenDownload: "Untouched in Downloads for \(FileItem.forgottenAfterDays) days."
            case .unusedApp: "Not opened in \(FileItem.unusedAppAfterDays / 30) months."
            }
        }
    }

    public struct Item: Hashable, Sendable, Identifiable {
        public let file: FileItem
        public let reason: Reason
        public var id: URL { file.url }
    }

    public let safe: [Item]
    public let yourCall: [Item]

    public var safeBytes: Int64 { safe.map(\.file).totalBytes }
    public var yourCallBytes: Int64 { yourCall.map(\.file).totalBytes }

    /// `items` is the whole Library, used to know which apps are installed.
    public init(stats: LibraryStats, duplicates: [DuplicateGroup], items: [FileItem]) {
        let apps = InstallerMatch.installedAppNames(in: items)
        let installerReason = { (file: FileItem) -> Reason in
            InstallerMatch.installedApp(for: file.name, among: apps).map(Reason.installerForInstalledApp)
                ?? .oldInstaller
        }
        // Safest reasons first, so a file in several lists keeps the first.
        let candidates: [(FileItem, Reason)] =
            duplicates.flatMap { group in group.extras.map { ($0, Reason.duplicate(of: group.keeper.name)) } }
            + stats.oldInstallers.map { ($0, installerReason($0)) }.sorted { $0.1.isSafe && !$1.1.isSafe }
            + stats.bigOldVideos.map { ($0, .bigOldVideo) }
            + stats.oldScreenshots.map { ($0, .oldScreenshot) }
            + stats.forgottenDownloads.map { ($0, .forgottenDownload) }
            + stats.unusedApps.map { ($0, .unusedApp) }

        var seen: Set<URL> = []
        let unique = candidates
            .filter { seen.insert($0.0.url).inserted }
            .map { Item(file: $0.0, reason: $0.1) }
            .sorted { $0.file.bytes > $1.file.bytes }
        safe = unique.filter(\.reason.isSafe)
        yourCall = unique.filter { !$0.reason.isSafe }
    }
}

/// Guesses which installed app an installer file is for, from names alone:
/// "googlechrome.dmg" is Google Chrome, "Figma-124.1.dmg" is Figma.
public enum InstallerMatch {
    private static let minimumKeyLength = 4
    private static let noiseSuffixes = ["installer", "install", "setup", "full", "universal", "darwin",
                                        "macos", "mac", "osx", "arm", "intel", "x"]

    /// Names of the apps in the Library, without ".app".
    public static func installedAppNames(in items: [FileItem]) -> [String] {
        items.filter { $0.category == .apps }.map { ($0.name as NSString).deletingPathExtension }
    }

    public static func installedApp(for installerName: String, among apps: [String]) -> String? {
        let key = installerKey(installerName)
        guard key.count >= minimumKeyLength else { return nil }
        return apps.first { app in
            let appKey = letters(app)
            guard appKey.count >= minimumKeyLength else { return false }
            return appKey.hasPrefix(key) || key.hasPrefix(appKey)
        }
    }

    /// The letters of the name before any version number, without words
    /// like "installer" or "universal".
    private static func installerKey(_ name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        let beforeVersion = base.prefix { !$0.isNumber }
        var key = letters(String(beforeVersion))
        while let suffix = noiseSuffixes.first(where: { key.hasSuffix($0) && key.count > $0.count }) {
            key.removeLast(suffix.count)
        }
        return key
    }

    private static func letters(_ text: String) -> String {
        String(text.lowercased().filter(\.isLetter))
    }
}
