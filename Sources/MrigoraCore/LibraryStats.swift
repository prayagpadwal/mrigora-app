import Foundation
import UniformTypeIdentifiers

extension FileItem {
    public static let largeFileThreshold: Int64 = 500_000_000
    public static let forgottenAfterDays = 60
    public static let oldScreenshotAfterDays = 30
    public static let oldInstallerAfterDays = 7
    public static let bigVideoBytes: Int64 = 100_000_000
    public static let oldVideoAfterDays = 180
    public static let unusedAppAfterDays = 90
    private static let installerTypes = [UTType("com.apple.disk-image"), UTType("com.apple.installer-package-archive")]
        .compactMap { $0 }

    public var isScreenshot: Bool {
        category == .images && ScreenshotName.matches(name)
    }

    public var isLarge: Bool { bytes >= Self.largeFileThreshold }

    public var downloadSource: DownloadSource? { DownloadSource(whereFroms: whereFroms) }

    /// A file sitting in Downloads that hasn't been touched for a while.
    public func isForgottenDownload(now: Date = Date()) -> Bool {
        url.path.contains("/Downloads/") && isOlder(than: Self.forgottenAfterDays, now: now)
    }

    public func isOldScreenshot(now: Date = Date()) -> Bool {
        isScreenshot && isOlder(than: Self.oldScreenshotAfterDays, now: now)
    }

    /// A .dmg or .pkg that has sat for over a week: the app is usually installed by then.
    public func isOldInstaller(now: Date = Date()) -> Bool {
        guard let type = contentType.flatMap(UTType.init),
              Self.installerTypes.contains(where: type.conforms) else { return false }
        return Self.date(dateAdded ?? relevantDate, isOlderThan: Self.oldInstallerAfterDays, now: now)
    }

    /// A video over 100 MB not opened for six months (or never opened and
    /// not changed for that long).
    public func isBigOldVideo(now: Date = Date()) -> Bool {
        category == .videos && bytes >= Self.bigVideoBytes
            && Self.date(lastUsed ?? relevantDate, isOlderThan: Self.oldVideoAfterDays, now: now)
    }

    /// An app in /Applications not opened for three months, or never opened
    /// since it arrived over three months ago.
    public func isUnusedApp(now: Date = Date()) -> Bool {
        category == .apps && url.deletingLastPathComponent().path == "/Applications"
            && Self.date(lastUsed ?? dateAdded, isOlderThan: Self.unusedAppAfterDays, now: now)
    }

    private func isOlder(than days: Int, now: Date) -> Bool {
        Self.date(relevantDate, isOlderThan: days, now: now)
    }

    private static func date(_ date: Date?, isOlderThan days: Int, now: Date) -> Bool {
        guard let date else { return false }
        return now.timeIntervalSince(date) > TimeInterval(days) * 86_400
    }
}

/// Totals for the Home dashboard and the sidebar, computed in one pass
/// over the Library.
public struct LibraryStats: Sendable {
    public static let previewCount = 3

    public struct Shelf: Sendable, Identifiable {
        public let category: FileCategory
        public let count: Int
        public let bytes: Int64
        /// Newest files, for the thumbnails on the shelf's card.
        public let previews: [FileItem]

        public var id: FileCategory { category }
    }

    public struct SourceSummary: Sendable, Identifiable {
        public let source: DownloadSource
        public let count: Int
        public let bytes: Int64
        public let previews: [FileItem]

        public var id: String { source.id }
    }

    public let fileCount: Int
    public let totalBytes: Int64
    public let shelves: [Shelf]
    public let sources: [SourceSummary]
    public let largeFiles: [FileItem]
    public let screenshots: [FileItem]
    public let oldScreenshots: [FileItem]
    public let forgottenDownloads: [FileItem]
    public let oldInstallers: [FileItem]
    /// Largest first.
    public let bigOldVideos: [FileItem]
    public let unusedApps: [FileItem]

    public init(items: [FileItem], now: Date = Date()) {
        let newest = items.sorted(by: FileItem.newestFirst)
        fileCount = items.count
        totalBytes = items.reduce(0) { $0 + $1.bytes }

        let byCategory = Dictionary(grouping: newest) { $0.category }
        shelves = FileCategory.allCases.map { category in
            let files = byCategory[category] ?? []
            return Shelf(category: category, count: files.count, bytes: files.totalBytes,
                         previews: Array(files.prefix(Self.previewCount)))
        }

        let bySource = Dictionary(grouping: newest.compactMap { item in item.downloadSource.map { ($0, item) } },
                                  by: \.0)
        sources = bySource.map { source, pairs in
            let files = pairs.map(\.1)
            return SourceSummary(source: source, count: files.count, bytes: files.totalBytes,
                                 previews: Array(files.prefix(Self.previewCount)))
        }
        .sorted { ($0.count, $1.source.name) > ($1.count, $0.source.name) }

        largeFiles = newest.filter(\.isLarge).sorted { $0.bytes > $1.bytes }
        screenshots = newest.filter(\.isScreenshot)
        oldScreenshots = screenshots.filter { $0.isOldScreenshot(now: now) }
        forgottenDownloads = newest.filter { $0.isForgottenDownload(now: now) }
        oldInstallers = newest.filter { $0.isOldInstaller(now: now) }
        bigOldVideos = newest.filter { $0.isBigOldVideo(now: now) }.sorted { $0.bytes > $1.bytes }
        unusedApps = newest.filter { $0.isUnusedApp(now: now) }
    }

    /// What every Make Space list together could free, plus `extra` files
    /// (such as duplicate copies), counting each file once.
    public func reclaimableBytes(including extra: [FileItem] = []) -> Int64 {
        let lists = [forgottenDownloads, oldScreenshots, oldInstallers, bigOldVideos, unusedApps, extra]
        var seen: Set<URL> = []
        return lists.joined().reduce(0) { total, item in seen.insert(item.url).inserted ? total + item.bytes : total }
    }

    /// The part of the Library that `bytes` takes, 0 to 1, for Home's bars.
    public func share(ofBytes bytes: Int64) -> Double {
        totalBytes > 0 ? min(1, Double(bytes) / Double(totalBytes)) : 0
    }

    public func shelf(_ category: FileCategory) -> Shelf? {
        shelves.first { $0.category == category }
    }
}

extension Collection where Element == FileItem {
    public var totalBytes: Int64 { reduce(0) { $0 + $1.bytes } }
}
