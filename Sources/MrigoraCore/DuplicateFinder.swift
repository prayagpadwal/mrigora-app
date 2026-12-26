import CryptoKit
import Foundation

/// Files with exactly the same content. The first file is the one to keep.
public struct DuplicateGroup: Sendable, Identifiable, Hashable {
    public let id: String
    public let files: [FileItem]

    public init(id: String, files: [FileItem]) {
        self.id = id
        self.files = files
    }

    /// The same group with `file` as the one to keep.
    public func keeping(_ file: FileItem) -> DuplicateGroup {
        DuplicateGroup(id: id, files: [file] + files.filter { $0 != file })
    }

    public var keeper: FileItem { files[0] }
    public var extras: ArraySlice<FileItem> { files.dropFirst() }
    public var bytesPerFile: Int64 { keeper.bytes }
    /// Space the Trash gets back if every file but the keeper goes.
    public var reclaimableBytes: Int64 { extras.totalBytes }
}

/// Finds identical files. Only files that share a size are read, and files
/// that can't be read without downloading them (cloud placeholders) are
/// skipped, so a scan never pulls anything down from OneDrive or iCloud.
public enum DuplicateFinder {
    private static let readChunkBytes = 1 << 20
    /// The file-system flag for a cloud file whose content isn't on this Mac.
    private static let datalessFlag: UInt32 = 0x4000_0000

    public static func groups(
        in items: [FileItem], hash: (URL) -> String? = DuplicateFinder.sha256(of:)
    ) -> [DuplicateGroup] {
        let candidates = items.filter { $0.bytes > 0 && $0.category != .apps }
        let sameSize = Dictionary(grouping: candidates, by: \.bytes).values.filter { $0.count > 1 }

        let groups = sameSize.flatMap { files in
            let hashed = files.compactMap { file in hash(file.url).map { ($0, file) } }
            return Dictionary(grouping: hashed, by: \.0).compactMap { digest, pairs -> DuplicateGroup? in
                guard pairs.count > 1 else { return nil }
                return DuplicateGroup(id: digest, files: pairs.map(\.1).sorted(by: keepFirst))
            }
        }
        return groups.sorted { ($0.reclaimableBytes, $1.keeper.name) > ($1.reclaimableBytes, $0.keeper.name) }
    }

    /// The SHA-256 of a file's content, or nil if it is missing, unreadable
    /// or only in the cloud.
    public static func sha256(of url: URL) -> String? {
        guard !isCloudOnly(url), let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: readChunkBytes), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func isCloudOnly(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_flags & datalessFlag != 0
    }

    /// The original first: not named like a copy, not in Downloads, shortest path.
    static func keepFirst(_ a: FileItem, _ b: FileItem) -> Bool {
        rank(a).lexicographicallyPrecedes(rank(b))
    }

    private static func rank(_ item: FileItem) -> [Int] {
        [looksLikeCopy(item) ? 1 : 0, item.url.path.contains("/Downloads/") ? 1 : 0, item.url.path.count]
    }

    private static func looksLikeCopy(_ item: FileItem) -> Bool {
        let stem = item.url.deletingPathExtension().lastPathComponent.lowercased()
        return stem.hasSuffix(" copy") || stem.contains(" copy ")
            || stem.range(of: #" \(\d+\)$"#, options: .regularExpression) != nil
    }
}
