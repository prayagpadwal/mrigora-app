import AppKit
import MrigoraCore
import Observation

/// Drives the Duplicates screen: find identical Library files, trash the copies.
@MainActor @Observable
final class DuplicatesModel {
    enum Phase: Equatable {
        case idle, scanning, done
    }

    private(set) var groups: [DuplicateGroup] = []
    /// Photos that look the same but aren't identical; never trashed in bulk.
    private(set) var similarGroups: [DuplicateGroup] = []
    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private let activity: ActivityModel

    init(activity: ActivityModel) {
        self.activity = activity
    }

    var reclaimableBytes: Int64 { groups.reduce(0) { $0 + $1.reclaimableBytes } }
    var extraCount: Int { groups.reduce(0) { $0 + $1.extras.count } }

    /// Rescans when the Library changes; a newer scan replaces a running one.
    func scan(_ items: [FileItem]) {
        scanTask?.cancel()
        phase = .scanning
        scanTask = Task {
            let (exact, similar) = await Task.detached(priority: .utility) {
                let exact = DuplicateFinder.groups(in: items)
                return (exact, SimilarPhotos.groups(in: items, excluding: exact))
            }.value
            guard !Task.isCancelled else { return }
            groups = exact
            similarGroups = similar
            phase = .done
        }
    }

    /// Makes `file` the one its group keeps.
    func keep(_ file: FileItem, in group: DuplicateGroup) {
        groups = groups.map { $0.id == group.id ? $0.keeping(file) : $0 }
        similarGroups = similarGroups.map { $0.id == group.id ? $0.keeping(file) : $0 }
    }

    /// Moves every copy in a group to the Trash and keeps the first file.
    func trashExtras(of group: DuplicateGroup) {
        trash(Array(group.extras), title: "Duplicates of \(group.keeper.name)")
    }

    func trashAllExtras() {
        trash(groups.flatMap(\.extras), title: "Duplicates")
    }

    private func trash(_ files: [FileItem], title: String) {
        let entry = activity.trash(files.map(\.url), title: title)
        let trashed = Set(entry.items.map(\.original))
        groups = Self.removing(trashed, from: groups)
        similarGroups = Self.removing(trashed, from: similarGroups)
        errorMessage = entry.failures.isEmpty ? nil
            : "Couldn't move \(Plural.count(entry.failures.count, "file")) to the Trash."
    }

    private static func removing(_ trashed: Set<URL>, from groups: [DuplicateGroup]) -> [DuplicateGroup] {
        groups.compactMap { group in
            let left = group.files.filter { !trashed.contains($0.url) }
            return left.count > 1 ? DuplicateGroup(id: group.id, files: left) : nil
        }
    }

    func load(groups fixture: [DuplicateGroup], similar: [DuplicateGroup] = []) {
        groups = fixture
        similarGroups = similar
        phase = .done
    }
}
