import AppKit
import MrigoraCore
import Observation

/// One live Spotlight query over every file type the Library knows,
/// shared by the dashboard, the sidebar counts and every file list.
@MainActor @Observable
final class LibraryIndex {
    static let recentDays = 30

    private(set) var items: [FileItem] = []
    private(set) var stats = LibraryStats(items: [])
    private(set) var isLoading = false
    /// Goes up every time the Library changes, so derived lists know when to recompute.
    private(set) var generation = 0
    /// Text read from images, so search finds words inside screenshots.
    var recognizedText = TextIndex()

    @ObservationIgnored private var reader: SpotlightReader?
    @ObservationIgnored private var isFixture = false

    /// Folders macOS privacy protection hides from apps until the user allows them.
    nonisolated private static let protectedFolders = ["Desktop", "Documents", "Downloads"]

    nonisolated static let snapshotURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mrigora/library.json")

    /// - Parameter requestingAccess: false only for unattended reports, where
    ///   macOS's folder prompt would wait for a click that never comes.
    /// - Parameter remembers: false for reports, which must read Spotlight
    ///   fresh and never overwrite the saved Library.
    func start(requestingAccess: Bool = true, remembers: Bool = true) {
        guard reader == nil, !isFixture else { return }
        isLoading = true
        if remembers { showSavedLibrary() }
        let reader = SpotlightReader(predicate: Self.anyLibraryType) { [weak self] sorted, stats in
            if remembers { try? LibrarySnapshot.save(sorted, to: LibraryIndex.snapshotURL) }
            Task { @MainActor in self?.publish(sorted, stats: stats) }
        }
        self.reader = reader
        // The folder prompt can wait for a click, so it never runs on the main thread.
        Task.detached(priority: .userInitiated) {
            if requestingAccess { Self.requestProtectedFolderAccess() }
            reader.start()
        }
    }

    /// Shows the Library as it was last time, so launch isn't an empty
    /// window while Spotlight gathers. `isLoading` stays true until Spotlight answers.
    private func showSavedLibrary() {
        Task {
            let saved = await Task.detached(priority: .userInitiated) { () -> ([FileItem], LibraryStats)? in
                guard let items = LibrarySnapshot.load(from: LibraryIndex.snapshotURL) else { return nil }
                return (items, LibraryStats(items: items))
            }.value
            guard let (items, stats) = saved, self.items.isEmpty else { return }
            self.items = items
            self.stats = stats
            generation += 1
        }
    }

    /// Spotlight silently leaves out files in Desktop, Documents and Downloads
    /// for an app the user hasn't allowed, and never asks. Reading each folder
    /// once makes macOS show its "allow access" prompt; after that, Spotlight
    /// includes their files.
    nonisolated private static func requestProtectedFolderAccess() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        for folder in protectedFolders {
            _ = try? FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent(folder).path)
        }
    }

    /// Shows fixed items without Spotlight, for snapshots.
    func load(items fixture: [FileItem]) {
        isFixture = true
        apply(fixture)
    }

    /// Files for a Library destination, newest first.
    func items(for destination: Screen) -> [FileItem] {
        switch destination {
        case .recents:
            let since = Date().addingTimeInterval(-Double(Self.recentDays) * 86_400)
            return items.filter { ($0.relevantDate ?? .distantPast) >= since }
        case .category(let category): return items.filter { $0.category == category }
        case .largeFiles: return stats.largeFiles
        case .screenshots: return stats.screenshots
        case .source(let name): return items.filter { $0.downloadSource?.name == name }
        case .location(let location):
            return items.filter { location.contains(path: $0.url.path) }
        case .folder(let folder):
            let prefix = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
            return items.filter { $0.url.path.hasPrefix(prefix) }
        default: return []
        }
    }

    /// Files matching a parsed query, newest first.
    /// `contentPaths` are files Spotlight found the search words inside.
    func search(_ query: SearchQuery, contentPaths: Set<String> = []) -> [FileItem] {
        query.isEmpty ? [] : items.filter {
            query.matches($0, text: recognizedText.text(for: $0), contentMatches: contentPaths.contains($0.url.path))
        }
    }

    /// Drops files that just moved away; Spotlight confirms a moment later.
    func forget(_ urls: [URL]) {
        let gone = Set(urls.map(\.path))
        apply(items.filter { !gone.contains($0.url.path) })
    }

    /// Stops live updates, so a one-off report reads a stable Library.
    func stopUpdates() {
        reader?.stop()
    }

    private func apply(_ found: [FileItem]) {
        let sorted = found.sorted(by: FileItem.newestFirst)
        publish(sorted, stats: LibraryStats(items: sorted))
    }

    private func publish(_ sorted: [FileItem], stats newStats: LibraryStats) {
        items = sorted
        stats = newStats
        generation += 1
        isLoading = false
    }

    private static let anyLibraryType = NSCompoundPredicate(
        orPredicateWithSubpredicates: FileCategory.allCases.flatMap(\.contentTypeTrees).map {
            NSPredicate(format: "%K == %@", SpotlightKey.contentTypeTree, $0)
        })
}

/// File actions shared by every file list.
@MainActor
enum FileActions {
    static func open(_ item: FileItem) { NSWorkspace.shared.open(item.url) }

    static func reveal(_ item: FileItem) { reveal([item]) }

    static func reveal(_ items: [FileItem]) { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }

    static func copyPath(_ item: FileItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.path, forType: .string)
    }
}

/// Runs the Library's Spotlight query on its own queue. Reading results asks
/// Spotlight for each file's details one message at a time, which held the
/// main thread for two seconds whenever a cloud drive synced.
private final class SpotlightReader: @unchecked Sendable {
    typealias Delivery = @Sendable ([FileItem], LibraryStats) -> Void

    /// Spotlight can post updates many times a second while a cloud drive
    /// syncs; reading once per burst is enough.
    private static let updateCoalescing: TimeInterval = 2

    private let query = NSMetadataQuery()
    private let queue: OperationQueue
    private let deliver: Delivery
    private var observers: [NSObjectProtocol] = []
    /// Only touched on `queue`.
    private var isCollectPending = false

    init(predicate: NSPredicate, deliver: @escaping Delivery) {
        queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        queue.name = "Mrigora Spotlight"
        self.deliver = deliver
        query.searchScopes = [NSMetadataQueryUserHomeScope, "/Applications"]
        query.predicate = predicate
        query.operationQueue = queue
    }

    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query,
                                            queue: queue) { [weak self] _ in self?.collect() })
        observers.append(center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query,
                                            queue: queue) { [weak self] _ in self?.scheduleCollect() })
        queue.addOperation { [self] in query.start() }
    }

    func stop() {
        queue.addOperations([BlockOperation { [self] in query.stop() }], waitUntilFinished: true)
    }

    private func scheduleCollect() {
        guard !isCollectPending else { return }
        isCollectPending = true
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.updateCoalescing) { [weak self] in
            guard let self else { return }
            queue.addOperation { [weak self] in
                self?.isCollectPending = false
                self?.collect()
            }
        }
    }

    private func collect() {
        query.disableUpdates()
        let read = (query.results as? [NSMetadataItem] ?? [])
            .compactMap { FileItem(attributes: $0.values(forAttributes: SpotlightKey.all) ?? [:]) }
        query.enableUpdates()
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let found = read
            .filter { $0.category != nil && LibraryFilter.isUserVisible(path: $0.url.path, home: home) }
            .sorted(by: FileItem.newestFirst)
        deliver(found, LibraryStats(items: found))
    }
}
