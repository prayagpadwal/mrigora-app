import Foundation

/// The git repository a folder is in, read from the files in `.git`, so
/// showing the branch never needs the git program.
public struct GitInfo: Sendable, Equatable {
    public let root: URL
    /// The branch name, or the short commit when HEAD is detached.
    public let branch: String

    private static let shortCommitLength = 7

    /// Real git programs only. `/usr/bin/git` is left out on purpose: on a
    /// Mac without developer tools it pops up an "install tools" dialog.
    public static let gitCandidates = [
        "/opt/homebrew/bin/git",
        "/usr/local/bin/git",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
        "/Library/Developer/CommandLineTools/usr/bin/git",
    ]

    /// The first git program that exists on this Mac, if any.
    public static var gitExecutable: URL? {
        gitCandidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map(URL.init(fileURLWithPath:))
    }

    /// Walks up from `folder` to the nearest repository.
    public static func find(from folder: URL) -> GitInfo? {
        var current = folder.standardizedFileURL
        while true {
            if let gitDir = gitDirectory(in: current),
               let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8) {
                return GitInfo(root: current, branch: branch(fromHEAD: head))
            }
            // "/".deletingLastPathComponent() is "/..", so stop at the top explicitly.
            guard current.path != "/" else { return nil }
            current = current.deletingLastPathComponent().standardizedFileURL
        }
    }

    /// `.git` is a folder, or in a worktree a file saying "gitdir: <path>".
    private static func gitDirectory(in folder: URL) -> URL? {
        let dotGit = folder.appendingPathComponent(".git")
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isFolder) else { return nil }
        if isFolder.boolValue { return dotGit }
        guard let text = try? String(contentsOf: dotGit, encoding: .utf8),
              let line = text.split(separator: "\n").first, line.hasPrefix("gitdir: ") else { return nil }
        let path = String(line.dropFirst("gitdir: ".count))
        return path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path)
    }

    private static func branch(fromHEAD head: String) -> String {
        let text = head.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "ref: refs/heads/"
        return text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : String(text.prefix(shortCommitLength))
    }

    /// How many files `git status --porcelain` lists as changed.
    public static func changeCount(porcelain: String) -> Int {
        porcelain.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }
}
