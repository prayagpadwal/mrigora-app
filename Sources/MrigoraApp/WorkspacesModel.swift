import AppKit
import MrigoraCore
import Observation

/// The user's workspaces, saved in Application Support.
@MainActor @Observable
final class WorkspacesModel {
    static let storeURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mrigora/workspaces.json")

    private(set) var list: WorkspaceList
    @ObservationIgnored private let persists: Bool

    /// - Parameter persists: false for snapshots and reports, so they never touch saved workspaces.
    init(persists: Bool = true) {
        self.persists = persists
        list = persists ? WorkspaceList.load(from: Self.storeURL) : WorkspaceList()
    }

    var workspaces: [Workspace] { list.workspaces }

    func workspace(_ id: Workspace.ID) -> Workspace? {
        workspaces.first { $0.id == id }
    }

    /// Creates a workspace named "Workspace", "Workspace 2"… and returns it.
    @discardableResult
    func create(pinning urls: [URL] = []) -> Workspace {
        let names = Set(workspaces.map(\.name))
        let name = (1...).lazy.map { $0 == 1 ? "Workspace" : "Workspace \($0)" }.first { !names.contains($0) }!
        let workspace = Workspace(name: name).adding(urls)
        update(list.adding(workspace))
        return workspace
    }

    func save(_ workspace: Workspace) {
        update(list.updating(workspace))
    }

    func delete(_ id: Workspace.ID) {
        update(list.removing(id))
    }

    /// Asks for folders or files to add to `workspace`.
    func choosePlaces(for workspace: Workspace) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to \(workspace.name)"
        guard panel.runModal() == .OK else { return }
        save(workspace.adding(panel.urls))
    }

    func load(_ fixture: WorkspaceList) {
        list = fixture
    }

    private func update(_ newList: WorkspaceList) {
        list = newList
        guard persists else { return }
        do {
            try newList.save(to: Self.storeURL)
        } catch {
            NSLog("Mrigora: couldn't save workspaces: \(error)")
        }
    }
}
