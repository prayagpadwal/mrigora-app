import Foundation

/// A project page: folders and files from anywhere (Mac, cloud drives,
/// external disks) gathered in one place. Nothing is moved; it only
/// remembers where they are.
public struct Workspace: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let pinned: [URL]

    public init(id: UUID = UUID(), name: String, pinned: [URL] = []) {
        self.id = id
        self.name = name
        self.pinned = pinned
    }

    /// Adds places not already pinned, keeping their order.
    public func adding(_ urls: [URL]) -> Workspace {
        var seen = Set(pinned.map(\.standardizedFileURL.path))
        let new = urls.map(\.standardizedFileURL).filter { seen.insert($0.path).inserted }
        return Workspace(id: id, name: name, pinned: pinned + new)
    }

    public func removing(_ url: URL) -> Workspace {
        let path = url.standardizedFileURL.path
        return Workspace(id: id, name: name, pinned: pinned.filter { $0.standardizedFileURL.path != path })
    }

    /// A blank name keeps the old one.
    public func renamed(_ newName: String) -> Workspace {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        return Workspace(id: id, name: trimmed.isEmpty ? name : trimmed, pinned: pinned)
    }

    /// True for a pinned file, or anything inside a pinned folder.
    public func contains(path: String) -> Bool {
        pinned.contains { place in
            let root = place.standardizedFileURL.path
            return path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
        }
    }

    /// Library files inside the workspace, plus `loose` files read straight
    /// from disk (files Spotlight skips, or places outside the Library), once each, newest first.
    public func files(library: [FileItem], loose: [FileItem]) -> [FileItem] {
        FolderListing.merge(library: library.filter { contains(path: $0.url.path) },
                            loose: loose.filter { contains(path: $0.url.path) })
    }

    /// The workspace's own level, like a folder: pinned folders as folders
    /// to open, pinned files as files. Places that are gone are left out.
    public func contents(library: [FileItem]) -> FolderListing.Contents {
        let folders = pinned.filter { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return values?.isDirectory == true && values?.isPackage != true
        }
        let filePaths = Set(pinned.map(\.standardizedFileURL.path)).subtracting(folders.map(\.standardizedFileURL.path))
        let known = library.filter { filePaths.contains($0.url.standardizedFileURL.path) }
        let loose = FolderListing.items(at: pinned.filter { filePaths.contains($0.standardizedFileURL.path) })
        return FolderListing.Contents(folders: folders, files: FolderListing.merge(library: known, loose: loose),
                                      isReadable: true)
    }
}

/// Every workspace, in the order the sidebar shows them.
public struct WorkspaceList: Codable, Equatable, Sendable {
    public let workspaces: [Workspace]

    public init(workspaces: [Workspace] = []) {
        self.workspaces = workspaces
    }

    public func adding(_ workspace: Workspace) -> WorkspaceList {
        WorkspaceList(workspaces: workspaces + [workspace])
    }

    public func updating(_ workspace: Workspace) -> WorkspaceList {
        WorkspaceList(workspaces: workspaces.map { $0.id == workspace.id ? workspace : $0 })
    }

    public func removing(_ id: Workspace.ID) -> WorkspaceList {
        WorkspaceList(workspaces: workspaces.filter { $0.id != id })
    }

    public static func load(from url: URL) -> WorkspaceList {
        guard let data = try? Data(contentsOf: url) else { return WorkspaceList() }
        return (try? JSONDecoder().decode(WorkspaceList.self, from: data)) ?? WorkspaceList()
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
