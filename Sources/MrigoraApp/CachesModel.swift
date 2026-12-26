import AppKit
import MrigoraCore
import Observation

/// Drives the Caches screen: measure toolchain caches, trash the safe ones.
@MainActor @Observable
final class CachesModel {
    enum Phase: Equatable {
        case idle, scanning, done
    }

    private(set) var entries: [CacheEntry] = []
    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    var selection: Set<CacheEntry.ID> = []
    @ObservationIgnored private let activity: ActivityModel

    init(activity: ActivityModel) {
        self.activity = activity
    }

    var totalBytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }

    var selectedTrashable: [CacheEntry] {
        entries.filter { selection.contains($0.id) && $0.location.cleanup == .trash }
    }

    var selectedBytes: Int64 { selectedTrashable.reduce(0) { $0 + $1.bytes } }

    func scan() {
        Task { await refresh() }
    }

    func refresh() async {
        phase = .scanning
        selection = []
        entries = await Task.detached(priority: .userInitiated) { CacheScanner().scan() }.value
        phase = .done
    }

    /// Moves the contents of each selected cache to the Trash, keeping the
    /// folder itself so the tool that owns it finds it where it expects.
    func trashSelected() {
        let children = selectedTrashable.flatMap { entry in
            (try? FileManager.default.contentsOfDirectory(at: entry.url, includingPropertiesForKeys: nil)) ?? []
        }
        let failureCount = activity.trash(children, title: "Caches").failures.count
        Task {
            await refresh()
            errorMessage = failureCount == 0 ? nil : "Couldn't move \(failureCount) item(s) to the Trash."
        }
    }

    /// Shows results without scanning, for snapshots.
    func load(entries fixture: [CacheEntry]) {
        entries = fixture
        phase = .done
    }

    func reveal(_ entry: CacheEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }
}
