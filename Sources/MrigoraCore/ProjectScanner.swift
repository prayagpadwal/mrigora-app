import Foundation

/// Walks a folder tree and finds developer projects that hold regenerable
/// junk such as `node_modules` or Rust `target` folders.
///
/// The scanner never descends into a junk folder or a hidden folder, so
/// packages vendored inside `node_modules` are not reported as projects.
public struct ProjectScanner: Sendable {
    public enum ScanError: Error, Equatable {
        case rootNotFound(URL)
    }

    public static let defaultMaxDepth = 6

    public let maxDepth: Int
    private let sizer: DirectorySizer

    public init(maxDepth: Int = ProjectScanner.defaultMaxDepth) {
        self.maxDepth = maxDepth
        self.sizer = DirectorySizer()
    }

    /// Returns projects under `root`, largest reclaimable space first.
    public func scan(root: URL) throws -> [DevProject] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else { throw ScanError.rootNotFound(root) }

        return walk(root, depth: 0)
            .sorted { $0.reclaimableBytes > $1.reclaimableBytes }
    }

    private func walk(_ folder: URL, depth: Int) -> [DevProject] {
        guard depth <= maxDepth else { return [] }
        let children = contents(of: folder)
        let names = Set(children.map(\.lastPathComponent))

        let found = detectKind(names: names).flatMap { project(at: folder, kind: $0, names: names) }
        let excluded = Set(found?.junk.map(\.url.lastPathComponent) ?? [])

        let nested = children
            .filter { isDescendable($0) && !excluded.contains($0.lastPathComponent) }
            .flatMap { walk($0, depth: depth + 1) }

        return (found.map { [$0] } ?? []) + nested
    }

    private func detectKind(names: Set<String>) -> ProjectKind? {
        ProjectKind.allCases.first { kind in
            kind.markerFiles.contains(where: names.contains)
                || names.contains { name in
                    kind.markerExtensions.contains((name as NSString).pathExtension)
                }
        }
    }

    private func project(at folder: URL, kind: ProjectKind, names: Set<String>) -> DevProject? {
        let junk = kind.junkFolders
            .filter(names.contains)
            .map { folder.appendingPathComponent($0, isDirectory: true) }
            .map { JunkItem(url: $0, bytes: sizer.allocatedBytes(of: $0)) }
        guard !junk.isEmpty else { return nil }

        let modified = try? folder.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
        return DevProject(url: folder, kind: kind, lastModified: modified, junk: junk)
    }

    private func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        )) ?? []
    }

    /// Real, non-hidden directories that are not themselves junk or bundles.
    private func isDescendable(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard !name.hasPrefix(".") else { return false }
        guard !ProjectKind.allJunkFolderNames.contains(name) else { return false }
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        return values?.isDirectory == true
            && values?.isSymbolicLink != true
            && values?.isPackage != true
    }
}

extension ProjectKind {
    static let allJunkFolderNames: Set<String> = Set(allCases.flatMap(\.junkFolders))
}
