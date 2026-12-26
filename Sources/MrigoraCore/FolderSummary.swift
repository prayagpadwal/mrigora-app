import Foundation

/// What the Inspector shows for a folder, read from disk.
public struct FolderSummary: Sendable, Equatable {
    /// Visible items directly inside, as Finder's "12 items".
    public let itemCount: Int
    /// Space on disk of everything inside.
    public let bytes: Int64
    public let created: Date?
    public let modified: Date?

    /// Reads the folder; the size walks everything inside, so call it off the main thread.
    public static func read(_ folder: URL) -> FolderSummary {
        let children = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let values = try? folder.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return FolderSummary(itemCount: children.count, bytes: DirectorySizer().allocatedBytes(of: folder),
                             created: values?.creationDate, modified: values?.contentModificationDate)
    }
}
