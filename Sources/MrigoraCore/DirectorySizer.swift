import Foundation

/// Totals the on-disk size of a folder, the way Finder's "Get Info" does.
struct DirectorySizer: Sendable {
    private static let keys: [URLResourceKey] = [
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey,
    ]

    /// Allocated bytes of every regular file under `url`, without following
    /// symlinks. Unreadable files count as zero rather than failing the scan.
    func allocatedBytes(of url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Self.keys, options: [], errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: Set(Self.keys)),
                  values.isRegularFile == true
            else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }
}
