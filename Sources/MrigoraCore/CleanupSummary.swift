import Foundation

/// The Home screen's view of everything Mrigora can free up, grouped into
/// cards. Only space that is safe to trash counts toward `totalBytes`.
public struct CleanupSummary: Sendable {
    public enum CardKind: String, Sendable, CaseIterable {
        case staleProjects, activeProjects, xcode, packageManagers
    }

    public struct Card: Hashable, Sendable, Identifiable {
        public let kind: CardKind
        public let bytes: Int64
        public let itemCount: Int

        public var id: CardKind { kind }
    }

    /// Projects untouched for this long count as stale.
    public static let staleAfter: TimeInterval = 90 * 86_400

    public let cards: [Card]
    /// Space in review-only caches such as Xcode Archives, shown but not counted.
    public let reviewOnlyBytes: Int64

    public var totalBytes: Int64 { cards.reduce(0) { $0 + $1.bytes } }

    public init(projects: [DevProject], caches: [CacheEntry], now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Self.staleAfter)
        let isStale = { (project: DevProject) in project.lastModified.map { $0 < cutoff } ?? false }
        let trashable = caches.filter { $0.location.cleanup == .trash }

        let groups: [(CardKind, [Int64])] = [
            (.staleProjects, projects.filter(isStale).map(\.reclaimableBytes)),
            (.activeProjects, projects.filter { !isStale($0) }.map(\.reclaimableBytes)),
            (.xcode, trashable.filter { $0.location.group == .xcode }.map(\.bytes)),
            (.packageManagers, trashable.filter { $0.location.group == .packageManager }.map(\.bytes)),
        ]

        cards = groups
            .map { kind, sizes in Card(kind: kind, bytes: sizes.reduce(0, +), itemCount: sizes.count) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
        reviewOnlyBytes = caches.filter { $0.location.cleanup == .revealOnly }.reduce(0) { $0 + $1.bytes }
    }

    public func card(_ kind: CardKind) -> Card? {
        cards.first { $0.kind == kind }
    }
}

extension CacheLocation {
    public enum Group: Sendable {
        case xcode, packageManager
    }

    public var group: Group {
        ["Xcode", "Simulator"].contains(tool) ? .xcode : .packageManager
    }
}

/// Common places people keep code, used when Home scans without asking.
public enum ProjectRoots {
    public static let candidates = [
        "Developer", "Projects", "projects", "code", "Code", "src", "dev", "GitHub", "repos",
    ]

    /// Candidate folders that exist under `home`, in candidate order.
    /// Protected folders such as Documents are left out so Home never
    /// triggers a privacy prompt on its own.
    public static func existing(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        var seen = Set<String>()
        return candidates
            .map { home.appendingPathComponent($0, isDirectory: true) }
            .filter { url in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
            .filter { seen.insert($0.resolvingSymlinksInPath().path.lowercased()).inserted }
    }
}
