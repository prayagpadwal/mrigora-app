import Foundation

/// One file Mrigora moved to the Trash, and where it went, so it can go back.
public struct TrashRecord: Codable, Sendable, Equatable, Hashable {
    public let original: URL
    public let trashed: URL
    public let bytes: Int64

    public init(original: URL, trashed: URL, bytes: Int64) {
        self.original = original
        self.trashed = trashed
        self.bytes = bytes
    }
}

/// One file to move from one place to another.
public struct FileMove: Codable, Sendable, Equatable, Hashable {
    public let from: URL
    public let to: URL

    public init(from: URL, to: URL) {
        self.from = from
        self.to = to
    }
}

/// One change Mrigora made, as the Activity list shows it.
public struct ActivityEntry: Codable, Sendable, Identifiable, Equatable {
    public enum Kind: String, Codable, Sendable {
        /// Files went to the Trash; `TrashRecord.trashed` is where in the Trash.
        case trash
        /// Files went to new places; `TrashRecord.trashed` is the new place.
        case move
        /// Files were copied; `TrashRecord.trashed` is the copy, which Undo trashes.
        case copy
    }

    public let id: UUID
    public let kind: Kind
    /// Folders the change made, removed again by Undo if they're left empty.
    public let createdFolders: [URL]
    public let date: Date
    public let title: String
    public let items: [TrashRecord]
    /// Files that couldn't be moved; nothing happened to them.
    public let failures: [URL]
    public var undoneAt: Date?
    /// True when Cancel stopped the copy or move part way; not saved.
    public var wasCancelled = false

    private enum CodingKeys: String, CodingKey {
        case id, kind, createdFolders, date, title, items, failures, undoneAt
    }

    /// Activity saved before moves existed has no kind or folders: those were all trash.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .trash
        createdFolders = try container.decodeIfPresent([URL].self, forKey: .createdFolders) ?? []
        date = try container.decode(Date.self, forKey: .date)
        title = try container.decode(String.self, forKey: .title)
        items = try container.decode([TrashRecord].self, forKey: .items)
        failures = try container.decode([URL].self, forKey: .failures)
        undoneAt = try container.decodeIfPresent(Date.self, forKey: .undoneAt)
    }

    public var isUndone: Bool { undoneAt != nil }
    public var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    public init(id: UUID = UUID(), date: Date = Date(), kind: Kind = .trash, title: String,
                items: [TrashRecord], failures: [URL] = [], createdFolders: [URL] = [], undoneAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.createdFolders = createdFolders
        self.date = date
        self.title = title
        self.items = items
        self.failures = failures
        self.undoneAt = undoneAt
    }
}

/// Everything Mrigora changed, newest first, kept on this Mac.
public struct ActivityLog: Codable, Sendable, Equatable {
    public static let limit = 200

    public private(set) var entries: [ActivityEntry] = []

    public init() {}

    /// The newest change that can still be undone.
    public var lastUndoable: ActivityEntry? {
        entries.first { !$0.isUndone && !$0.items.isEmpty }
    }

    public func adding(_ entry: ActivityEntry) -> ActivityLog {
        var copy = self
        copy.entries = Array(([entry] + entries).prefix(Self.limit))
        return copy
    }

    public func markingUndone(_ id: UUID, at date: Date = Date()) -> ActivityLog {
        var copy = self
        copy.entries = entries.map { entry in
            guard entry.id == id else { return entry }
            var undone = entry
            undone.undoneAt = date
            return undone
        }
        return copy
    }

    public static func load(from url: URL) -> ActivityLog {
        guard let data = try? Data(contentsOf: url) else { return ActivityLog() }
        return (try? JSONDecoder().decode(ActivityLog.self, from: data)) ?? ActivityLog()
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

/// Moves files to the Trash, never deleting them, and puts them back.
public enum FileMover {
    /// Moves a file to the Trash like Finder does; returns where it went.
    public static func systemTrash(_ url: URL) throws -> URL {
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        guard let trashed = result as URL? else { throw CocoaError(.fileNoSuchFile) }
        return trashed
    }

    public static func trash(
        _ urls: [URL], title: String, trash: (URL) throws -> URL = FileMover.systemTrash
    ) -> ActivityEntry {
        var items: [TrashRecord] = []
        var failures: [URL] = []
        for url in urls {
            let bytes = size(of: url)
            do {
                items.append(TrashRecord(original: url, trashed: try trash(url), bytes: bytes))
            } catch {
                failures.append(url)
            }
        }
        return ActivityEntry(title: title, items: items, failures: failures)
    }

    /// Moves files to new places, making folders as needed. A file whose
    /// new place is already taken stays where it is and is reported.
    /// `progress` gets the bytes moved so far; return false to stop after
    /// the item in hand (a move to another disk stops part way).
    public static func move(_ moves: [FileMove], title: String,
                            progress: FileCopier.Progress = { _ in true }) -> ActivityEntry {
        let fileManager = FileManager.default
        var items: [TrashRecord] = []
        var failures: [URL] = []
        var created: [URL] = []
        var done: Int64 = 0
        var cancelled = false
        for move in moves {
            guard progress(done) else { cancelled = true; break }
            do {
                guard !isTaken(move.to, by: move.from) else { throw CocoaError(.fileWriteFileExists) }
                created += try makeFolders(for: move.to.deletingLastPathComponent())
                let bytes = size(of: move.from)
                if isSameDisk(move.from, move.to.deletingLastPathComponent()) {
                    try fileManager.moveItem(at: move.from, to: move.to)
                } else {
                    // Another disk: copy with progress, then remove the original, as Finder does.
                    let start = done
                    try FileCopier.copy(from: move.from, to: move.to) { progress(start + $0) }
                    try fileManager.removeItem(at: move.from)
                }
                done += bytes
                items.append(TrashRecord(original: move.from, trashed: move.to, bytes: bytes))
            } catch is CancellationError {
                cancelled = true
                break
            } catch {
                failures.append(move.from)
            }
        }
        _ = progress(done)
        var entry = ActivityEntry(kind: .move, title: title, items: items, failures: failures, createdFolders: created)
        entry.wasCancelled = cancelled
        return entry
    }

    /// Copies files to new places. A copy whose place is already taken
    /// isn't made and is reported; nothing is ever overwritten.
    /// `progress` gets the bytes copied so far; return false to stop, and the
    /// half-made copy is removed.
    public static func copy(_ moves: [FileMove], title: String,
                            progress: FileCopier.Progress = { _ in true }) -> ActivityEntry {
        var items: [TrashRecord] = []
        var failures: [URL] = []
        var done: Int64 = 0
        var cancelled = false
        for move in moves {
            let start = done
            do {
                try FileCopier.copy(from: move.from, to: move.to) { progress(start + $0) }
                let bytes = size(of: move.from)
                done = start + bytes
                items.append(TrashRecord(original: move.from, trashed: move.to, bytes: bytes))
            } catch is CancellationError {
                cancelled = true
                break
            } catch {
                failures.append(move.from)
            }
        }
        var entry = ActivityEntry(kind: .copy, title: title, items: items, failures: failures)
        entry.wasCancelled = cancelled
        return entry
    }

    private static func isSameDisk(_ a: URL, _ b: URL) -> Bool {
        let key: URLResourceKey = .volumeIdentifierKey
        guard let first = try? a.resourceValues(forKeys: [key]).volumeIdentifier as? NSObject,
              let second = try? b.resourceValues(forKeys: [key]).volumeIdentifier as? NSObject else { return true }
        return first.isEqual(second)
    }

    /// True when something other than `item` is at `place`. On a
    /// case-insensitive disk "OLD.txt" exists because it is old.txt itself:
    /// renaming only the case is allowed.
    private static func isTaken(_ place: URL, by item: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: place.path) else { return false }
        let samePlace = place.deletingLastPathComponent().standardizedFileURL == item.deletingLastPathComponent().standardizedFileURL
        let sameName = place.lastPathComponent.lowercased() == item.lastPathComponent.lowercased()
        return !(samePlace && sameName)
    }

    /// Does an undone change again, as a new entry: trashes, moves or
    /// copies the same files to the same places. Anything now in the way is
    /// left alone and reported, as in the first run.
    public static func redo(
        _ entry: ActivityEntry, trash: (URL) throws -> URL = FileMover.systemTrash
    ) -> ActivityEntry {
        let moves = entry.items.map { FileMove(from: $0.original, to: $0.trashed) }
        switch entry.kind {
        case .trash: return self.trash(entry.items.map(\.original), title: entry.title, trash: trash)
        case .move: return move(moves, title: entry.title)
        case .copy: return copy(moves, title: entry.title)
        }
    }

    /// Finder's New Folder: "untitled folder" (or "untitled folder 2"…) in
    /// `parent`. Recorded like a copy, so Undo sends the new folder to the Trash.
    public static func makeFolder(in parent: URL, title: String) -> ActivityEntry {
        var name = "untitled folder"
        var number = 1
        while FileManager.default.fileExists(atPath: parent.appendingPathComponent(name).path) {
            number += 1
            name = "untitled folder \(number)"
        }
        let folder = parent.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        } catch {
            return ActivityEntry(kind: .copy, title: title, items: [], failures: [folder])
        }
        return ActivityEntry(kind: .copy, title: title, items: [TrashRecord(original: folder, trashed: folder, bytes: 0)])
    }

    /// Finder's Compress: "report.pdf.zip" for one item, "Archive.zip" for
    /// several, next to them. Undo sends the zip to the Trash.
    public static func compress(_ items: [URL], title: String) -> ActivityEntry {
        guard let parent = items.first?.deletingLastPathComponent() else {
            return ActivityEntry(kind: .copy, title: title, items: [])
        }
        let base = items.count == 1 ? items[0].lastPathComponent : "Archive"
        let zip = freeName(base, extension: "zip", in: parent)
        let fileManager = FileManager.default
        do {
            if items.count == 1 {
                // --keepParent keeps a folder's name inside the zip; for a file it
                // would wrap it in its parent folder instead.
                let isFolder = (try? items[0].resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                try ditto(["-c", "-k", "--sequesterRsrc"] + (isFolder ? ["--keepParent"] : []) + [items[0].path, zip.path])
            } else {
                // Several items go into one zip at its top level: stage clones
                // (free on APFS) in a temporary folder and zip its contents.
                let staging = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
                defer { try? fileManager.removeItem(at: staging) }
                for item in items {
                    try fileManager.copyItem(at: item, to: staging.appendingPathComponent(item.lastPathComponent))
                }
                try ditto(["-c", "-k", "--sequesterRsrc", staging.path, zip.path])
            }
        } catch {
            return ActivityEntry(kind: .copy, title: title, items: [], failures: items)
        }
        return ActivityEntry(kind: .copy, title: title, items: [TrashRecord(original: zip, trashed: zip, bytes: size(of: zip))])
    }

    /// Finder's Make Alias: "report.pdf alias" next to each item, a real
    /// Finder alias that still finds the item after it moves.
    public static func makeAlias(of items: [URL], title: String) -> ActivityEntry {
        var made: [TrashRecord] = []
        var failures: [URL] = []
        for item in items {
            let alias = freeName("\(item.lastPathComponent) alias", extension: nil, in: item.deletingLastPathComponent())
            do {
                let data = try item.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil,
                                                 relativeTo: nil)
                try URL.writeBookmarkData(data, to: alias)
                made.append(TrashRecord(original: alias, trashed: alias, bytes: size(of: alias)))
            } catch {
                failures.append(item)
            }
        }
        return ActivityEntry(kind: .copy, title: title, items: made, failures: failures)
    }

    /// `base.ext` in `folder`, or `base 2.ext`… if taken.
    private static func freeName(_ base: String, extension ext: String?, in folder: URL) -> URL {
        let suffix = ext.map { "." + $0 } ?? ""
        var candidate = folder.appendingPathComponent(base + suffix)
        var number = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            number += 1
            candidate = folder.appendingPathComponent("\(base) \(number)\(suffix)")
        }
        return candidate
    }

    private static func ditto(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Creates `folder` and any missing parents; returns those it made, outermost first.
    private static func makeFolders(for folder: URL) throws -> [URL] {
        var missing: [URL] = []
        var current = folder
        while !FileManager.default.fileExists(atPath: current.path) {
            missing.insert(current, at: 0)
            current = current.deletingLastPathComponent()
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return missing
    }

    /// Removes folders a change made if nothing but Finder's .DS_Store is left in them.
    private static func removeEmpty(_ folders: [URL]) {
        let fileManager = FileManager.default
        for folder in folders.sorted(by: { $0.path.count > $1.path.count }) {
            let contents = (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? ["?"]
            guard contents.allSatisfy({ $0 == ".DS_Store" }) else { continue }
            try? fileManager.removeItem(at: folder)
        }
    }

    /// Moves each file back. A file whose old place is taken again, or
    /// that is no longer in the Trash, is left alone and reported.
    /// Undoing a copy sends the copies to the Trash; the originals never moved.
    public static func undo(
        _ entry: ActivityEntry, trash: (URL) throws -> URL = FileMover.systemTrash
    ) -> (restored: [URL], failed: [URL]) {
        var restored: [URL] = []
        var failed: [URL] = []
        if entry.kind == .copy {
            for item in entry.items {
                do {
                    _ = try trash(item.trashed)
                    restored.append(item.original)
                } catch {
                    failed.append(item.original)
                }
            }
            return (restored, failed)
        }
        let fileManager = FileManager.default
        for item in entry.items {
            do {
                guard !isTaken(item.original, by: item.trashed) else { throw CocoaError(.fileWriteFileExists) }
                try fileManager.createDirectory(at: item.original.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
                try fileManager.moveItem(at: item.trashed, to: item.original)
                restored.append(item.original)
            } catch {
                failed.append(item.original)
            }
        }
        removeEmpty(entry.createdFolders)
        return (restored, failed)
    }

    public static func size(of url: URL) -> Int64 {
        // A file's own size, as every list shows it; folders count what they hold on disk.
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if values?.isDirectory == true { return DirectorySizer().allocatedBytes(of: url) }
        return Int64(values?.fileSize ?? 0)
    }
}
