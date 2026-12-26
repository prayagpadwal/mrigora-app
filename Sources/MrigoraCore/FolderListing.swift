import Foundation

/// Every file sitting directly in a folder, whatever its kind, so a
/// Location shows what Finder would, not only the kinds on the shelves.
public enum FolderListing {
    private static let keys: [URLResourceKey] = [
        .isRegularFileKey, .isPackageKey, .fileSizeKey, .contentTypeKey,
        .creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
    ]

    public static func files(in roots: [URL], showHidden: Bool = false) -> [FileItem] {
        roots.flatMap { root -> [FileItem] in
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: keys, options: showHidden ? [] : [.skipsHiddenFiles])) ?? []
            // Rebuild from `root`: the listing can resolve /var → /private/var.
            return items(at: contents.map { root.appendingPathComponent($0.lastPathComponent) })
        }
    }

    /// Reads each file straight from disk; folders and missing files are left out.
    public static func items(at urls: [URL]) -> [FileItem] {
        urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true || values.isPackage == true else { return nil }
            return FileItem(url: url, bytes: Int64(values.fileSize ?? 0), contentType: values.contentType?.identifier,
                            dateAdded: values.creationDate, lastUsed: nil,
                            modified: values.contentModificationDate, whereFroms: [])
        }
    }

    /// What one folder holds, the way Finder shows it.
    public struct Contents: Sendable, Equatable {
        /// Subfolders, by name. Packages such as apps count as files.
        public let folders: [URL]
        /// Files directly inside, newest first.
        public let files: [FileItem]
        /// False when macOS wouldn't let Mrigora read a folder (such as
        /// Documents before the user allows it); only Spotlight's files show.
        public let isReadable: Bool

        public static let empty = Contents(folders: [], files: [], isReadable: true)

        public init(folders: [URL], files: [FileItem], isReadable: Bool) {
            self.folders = folders
            self.files = files
            self.isReadable = isReadable
        }
    }

    /// The subfolders and files directly inside `roots` (several when a
    /// folder has a cloud copy too). `library` supplies Spotlight's details,
    /// and the folders it knows about even when a root can't be read.
    /// `showHidden` includes dot files and folders, like Finder's ⇧⌘. toggle.
    public static func contents(of roots: [URL], library: [FileItem], showHidden: Bool = false) -> Contents {
        let listings = roots.map { root in
            (root, try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: showHidden ? [] : [.skipsHiddenFiles]))
        }
        let onDisk = listings.flatMap { root, urls in
            (urls ?? []).filter { url in
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                return values?.isDirectory == true && values?.isPackage != true
            }
            .map { root.appendingPathComponent($0.lastPathComponent, isDirectory: true) }
        }
        // Spotlight's folders only stand in for a root macOS won't let us read:
        // for a readable one they can be stale (a just-renamed folder showed twice).
        let fromLibrary = listings.filter { $0.1 == nil }.flatMap { root, _ in subfolders(of: root, holding: library) }
        var seen: Set<String> = []
        let folders = (onDisk + fromLibrary)
            .filter { seen.insert($0.standardizedFileURL.path).inserted }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        let rootPaths = Set(roots.map(\.standardizedFileURL.path))
        let inside = library.filter { rootPaths.contains($0.url.deletingLastPathComponent().standardizedFileURL.path) }
        return Contents(folders: folders, files: merge(library: inside, loose: files(in: roots, showHidden: showHidden)),
                        isReadable: listings.allSatisfy { $0.1 != nil })
    }

    /// The folders directly below `root` that hold any of `library`'s files.
    private static func subfolders(of root: URL, holding library: [FileItem]) -> [URL] {
        let prefix = root.standardizedFileURL.path + "/"
        let names = Set(library.compactMap { item -> String? in
            let path = item.url.standardizedFileURL.path
            guard path.hasPrefix(prefix) else { return nil }
            let rest = path.dropFirst(prefix.count).split(separator: "/")
            return rest.count > 1 ? String(rest[0]) : nil
        })
        return names.map { root.appendingPathComponent($0, isDirectory: true) }
    }

    /// Library files first (they carry Spotlight's details), then loose
    /// files not already among them; newest first.
    public static func merge(library: [FileItem], loose: [FileItem]) -> [FileItem] {
        let known = Set(library.map(\.url.path))
        return (library + loose.filter { !known.contains($0.url.path) }).sorted(by: FileItem.newestFirst)
    }
}
