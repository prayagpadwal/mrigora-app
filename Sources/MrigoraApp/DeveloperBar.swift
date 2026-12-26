import AppKit
import MrigoraCore
import SwiftUI

/// For the folder on screen: its git branch and changed-file count when
/// it's in a repository, and an "Open in" menu for Terminal and editors.
struct DeveloperBar: View {
    let folder: URL
    @State private var git: GitInfo?
    @State private var changes: Int?

    var body: some View {
        HStack(spacing: 8) {
            if let git {
                Label(git.branch, systemImage: "arrow.triangle.branch")
                    .lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(.quaternary.opacity(0.6), in: .capsule)
                    .help("Git branch of \(git.root.lastPathComponent)")
                if let changes {
                    Text(changes == 0 ? "No changes" : Plural.count(changes, "change"))
                        .foregroundStyle(changes == 0 ? Color.secondary : Color.orange)
                }
            }
            Menu {
                Button("Terminal") { DevApps.open(folder, with: DevApps.terminal) }
                ForEach(DevApps.installedEditors, id: \.bundleID) { editor in
                    Button(editor.name) { DevApps.open(folder, with: editor) }
                }
            } label: {
                Label("Open in", systemImage: "terminal")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Open this folder in Terminal or a code editor")
        }
        .font(.caption)
        .task(id: folder) {
            let folder = folder
            let found = await Task.detached(priority: .utility) { GitInfo.find(from: folder) }.value
            git = found
            changes = nil
            guard let found else { return }
            changes = await Task.detached(priority: .utility) { DevApps.changeCount(in: found.root) }.value
        }
    }
}

/// Terminal and the code editors Mrigora knows how to open a folder in.
enum DevApps {
    struct App: Sendable {
        let name: String
        let bundleID: String
    }

    static let terminal = App(name: "Terminal", bundleID: "com.apple.Terminal")
    private static let editors = [
        App(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode"),
        App(name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92"),
        App(name: "Zed", bundleID: "dev.zed.Zed"),
        App(name: "Sublime Text", bundleID: "com.sublimetext.4"),
        App(name: "Xcode", bundleID: "com.apple.dt.Xcode"),
        App(name: "iTerm", bundleID: "com.googlecode.iterm2"),
        App(name: "Warp", bundleID: "dev.warp.Warp-Stable"),
        App(name: "Ghostty", bundleID: "com.mitchellh.ghostty"),
    ]
    /// How long `git status` may take before the count is skipped; a huge
    /// repo on a cloud drive shouldn't keep a process running.
    private static let gitTimeout: TimeInterval = 3

    static var installedEditors: [App] {
        editors.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    static func open(_ folder: URL, with app: App) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Changed files per `git status`, or nil when there's no git program
    /// or it takes too long. Runs off the main thread.
    static func changeCount(in repo: URL) -> Int? {
        guard let git = GitInfo.gitExecutable else { return nil }
        let process = Process()
        process.executableURL = git
        process.arguments = ["-C", repo.path, "status", "--porcelain", "--untracked-files=normal"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return nil }
        // Read on its own thread, so a long listing can't fill the pipe and stall git.
        let reader = OutputReader(output.fileHandleForReading)
        guard finished.wait(timeout: .now() + gitTimeout) == .success else {
            process.terminate()
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = reader.result()
        return GitInfo.changeCount(porcelain: String(decoding: data, as: UTF8.self))
    }
}

/// Reads a pipe to the end on a background thread.
private final class OutputReader: @unchecked Sendable {
    private var data = Data()
    private let done = DispatchSemaphore(value: 0)

    init(_ handle: FileHandle) {
        DispatchQueue.global(qos: .utility).async { [self] in
            data = handle.readDataToEndOfFile()
            done.signal()
        }
    }

    /// Waits for the pipe to close; it closes when the process exits.
    func result() -> Data {
        done.wait()
        return data
    }
}
