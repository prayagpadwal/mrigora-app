import AppKit
import MrigoraCore
import Observation

/// Drives the Projects screen: scan code folders, trash their junk.
@MainActor @Observable
final class DevCleanModel {
    enum Phase: Equatable {
        case idle, scanning, done
    }

    private(set) var roots: [URL] = []
    private(set) var projects: [DevProject] = []
    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    var selection: Set<DevProject.ID> = []
    @ObservationIgnored private let activity: ActivityModel

    init(activity: ActivityModel) {
        self.activity = activity
    }

    var totalReclaimable: Int64 { projects.reduce(0) { $0 + $1.reclaimableBytes } }

    var selectedReclaimable: Int64 {
        projects.filter { selection.contains($0.id) }.reduce(0) { $0 + $1.reclaimableBytes }
    }

    var rootsDescription: String? {
        roots.isEmpty ? nil : roots.map { ($0.path as NSString).abbreviatingWithTildeInPath }
            .joined(separator: ", ")
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Scan"
        panel.message = "Choose a folder that holds your code projects."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await scan(roots: [url]) }
    }

    func rescan() {
        Task { await scan(roots: roots) }
    }

    /// Scans every root and merges the results, largest first.
    /// A root that fails is reported and the others still count.
    func scan(roots newRoots: [URL]) async {
        roots = newRoots
        phase = .scanning
        selection = []
        errorMessage = nil

        let (found, failed) = await Task.detached(priority: .userInitiated) {
            Self.scanAll(newRoots)
        }.value

        projects = found
        if !failed.isEmpty {
            errorMessage = "Couldn't scan \(failed.joined(separator: ", "))."
        }
        phase = .done
    }

    nonisolated private static func scanAll(_ roots: [URL]) -> ([DevProject], [String]) {
        var projects: [URL: DevProject] = [:]
        var failed: [String] = []
        for root in roots {
            do {
                for project in try ProjectScanner().scan(root: root) {
                    projects[project.url.standardizedFileURL] = project
                }
            } catch {
                failed.append(root.lastPathComponent)
            }
        }
        return (projects.values.sorted { $0.reclaimableBytes > $1.reclaimableBytes }, failed)
    }

    /// Moves the junk folders of the selected projects to the Trash.
    /// Nothing is deleted outright, so every item can be put back.
    func trashSelected() {
        let chosen = projects.filter { selection.contains($0.id) }
        let failures = activity.trash(chosen.flatMap(\.junk).map(\.url), title: "Developer Junk").failures
        Task {
            await scan(roots: roots)
            if !failures.isEmpty {
                errorMessage = "Couldn't move \(failures.count) folder(s) to the Trash."
            }
        }
    }

    /// Shows results without scanning, for snapshots.
    func load(projects fixture: [DevProject], roots fixtureRoots: [URL]) {
        roots = fixtureRoots
        projects = fixture
        phase = .done
    }

    func reveal(_ project: DevProject) {
        NSWorkspace.shared.activateFileViewerSelecting([project.url])
    }
}
