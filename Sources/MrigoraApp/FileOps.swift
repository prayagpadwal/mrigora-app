import AppKit
import MrigoraCore
import Observation
import SwiftUI

/// Rename, copy and paste for every file list outside Dual Pane. The rename
/// prompt lives in RootView, so any screen can ask for it. Every change
/// goes through Activity.
@MainActor @Observable
final class FileOps {
    /// The item being renamed; RootView shows the prompt while it's set.
    var renaming: URL?
    var renameText = ""
    /// Why the last rename or paste didn't happen.
    var problem: String?
    /// The folder a Location or Workspace is showing, where Paste puts files.
    var currentFolder: URL?
    /// Selects an item: after a rename, and a new folder while it's named.
    @ObservationIgnored var selectItem: ((URL) -> Void)?
    /// Bumped after each change so folder views read the disk again
    /// without waiting for Spotlight.
    private(set) var generation = 0

    @ObservationIgnored private let activity: ActivityModel
    @ObservationIgnored private let transfers: TransferQueue

    init(activity: ActivityModel, transfers: TransferQueue) {
        self.activity = activity
        self.transfers = transfers
    }

    func beginRename(_ item: URL) {
        cancelScheduledRename()
        renameText = item.lastPathComponent
        renaming = item
    }

    func cancelRename() {
        renaming = nil
    }

    /// Finder's slow click: clicking the name of the one selected item starts
    /// renaming it a moment later, unless a double-click opens it first.
    @ObservationIgnored private var scheduledRename: Task<Void, Never>?
    private static let renameDelay: Duration = .milliseconds(600)

    func scheduleRename(_ item: URL, stillSelected: @escaping @MainActor () -> Bool) {
        cancelScheduledRename()
        scheduledRename = Task { [weak self] in
            try? await Task.sleep(for: Self.renameDelay)
            guard !Task.isCancelled, stillSelected() else { return }
            self?.beginRename(item)
        }
    }

    /// Call from an item's single click: if it was already the one selected
    /// item, Finder starts renaming it after a pause.
    func slowClick(_ item: URL, selection: Selection, wasOnlySelection: Bool) {
        guard wasOnlySelection, renaming == nil else { return }
        scheduleRename(item) { selection.selected == [item] }
    }

    func cancelScheduledRename() {
        scheduledRename?.cancel()
        scheduledRename = nil
    }

    func compress(_ items: [URL]) {
        guard !items.isEmpty else { return }
        activity.compress(items)
        generation += 1
    }

    func makeAlias(of items: [URL]) {
        guard !items.isEmpty else { return }
        activity.makeAlias(of: items)
        generation += 1
    }

    /// Finder's Duplicate: "name copy" next to each item.
    func duplicate(_ items: [URL]) {
        let moves = Transfer.duplicates(of: items)
        guard !moves.isEmpty else { return }
        activity.copy(moves, title: "Duplicate")
        generation += 1
    }

    /// Finder's New Folder, then renaming it in place, as Finder does.
    func newFolder(in folder: URL?) {
        guard let folder else {
            problem = "Open a folder in a Location or Workspace to make a new folder there."
            return
        }
        guard let made = activity.makeFolder(in: folder) else {
            problem = "Couldn't make a folder in “\(folder.lastPathComponent)”."
            return
        }
        generation += 1
        selectItem?(made)
        beginRename(made)
    }

    func rename(_ item: URL, to name: String) {
        switch Rename.plan(item, to: name) {
        case .success(let move):
            activity.move([move], title: "Rename to \(move.to.lastPathComponent)")
            generation += 1
            selectItem?(move.to)
        case .failure(.unchanged):
            break
        case .failure(let problem):
            self.problem = problem.message
        }
    }

    /// Puts files on the pasteboard so Mrigora, Finder or any app can paste them.
    func copy(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
    }

    /// Files on the pasteboard, from Mrigora, Finder or any app.
    static func pasteboardFiles() -> [URL] {
        NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            as? [URL] ?? []
    }

    /// Paste copies; Move Items Here moves, like Finder.
    func paste(into folder: URL?, moving: Bool) {
        guard let folder else {
            problem = "Open a folder in a Location or Workspace to paste files there."
            return
        }
        transfers.transfer(Self.pasteboardFiles(), into: folder, copying: !moving)
    }
}

/// Problems from rename, paste, duplicate or new folder, shown over any screen.
/// (Renaming itself happens in place, in `RenamableName`.)
struct RenamePrompt: ViewModifier {
    @Bindable var fileOps: FileOps

    func body(content: Content) -> some View {
        content
            .alert("Can't Do That", isPresented: Binding(get: { fileOps.problem != nil },
                                                        set: { if !$0 { fileOps.problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(fileOps.problem ?? "")
            }
    }
}
