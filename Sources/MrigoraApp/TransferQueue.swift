import Foundation
import MrigoraCore
import Observation
import os

/// Copies and moves into a folder (Dual Pane, Paste), run one after another
/// off the main thread with progress and Cancel, like Finder's copy window.
/// A name that's already taken asks first: keep both, replace or skip.
/// Every finished copy or move is recorded in Activity and undoable.
@MainActor @Observable
final class TransferQueue {
    struct Job: Identifiable {
        let id = UUID()
        let title: String
        let isCopy: Bool
        let count: Int
        var totalBytes: Int64 = 0
        var doneBytes: Int64 = 0
        var isRunning = false
        /// Shown once it has run a moment, so quick copies don't flash a panel.
        var isShown = false
        var isCancelling = false

        var fraction: Double { totalBytes > 0 ? min(1, Double(doneBytes) / Double(totalBytes)) : 0 }
    }

    /// A transfer waiting for the user to say what to do with taken names.
    struct Clash: Identifiable {
        let id = UUID()
        let items: [URL]
        let destination: URL
        let isCopy: Bool
        let taken: [URL]
    }

    private(set) var jobs: [Job] = []
    var clash: Clash?

    @ObservationIgnored private let activity: ActivityModel
    @ObservationIgnored private var waiting: [(Job, () async -> Void)] = []
    @ObservationIgnored private var cancelFlags: [UUID: CancelFlag] = [:]
    private static let showAfter: Duration = .milliseconds(500)
    private static let pollEvery: Duration = .milliseconds(150)

    init(activity: ActivityModel) {
        self.activity = activity
    }

    /// Copies (or moves) `items` into `destination`, asking first when a
    /// name is taken there.
    func transfer(_ items: [URL], into destination: URL, copying: Bool) {
        let plan = Transfer.plan(items, into: destination)
        guard plan.clashes.isEmpty else {
            clash = Clash(items: items, destination: destination, isCopy: copying, taken: plan.clashes)
            return
        }
        enqueue(plan, into: destination, copying: copying)
    }

    /// The answer to the clash question; nil stops the whole transfer.
    func resolve(_ choice: Transfer.ClashChoice?) {
        guard let pending = clash else { return }
        clash = nil
        guard let choice else { return }
        enqueue(Transfer.plan(pending.items, into: pending.destination, onClash: choice),
                into: pending.destination, copying: pending.isCopy)
    }

    func cancel(_ id: UUID) {
        cancelFlags[id]?.set()
        if let index = jobs.firstIndex(where: { $0.id == id }) {
            jobs[index].isCancelling = true
            if !jobs[index].isRunning {
                jobs.remove(at: index)
                waiting.removeAll { $0.0.id == id }
            }
        }
    }

    private func enqueue(_ plan: Transfer.Plan, into destination: URL, copying: Bool) {
        guard !plan.moves.isEmpty else { return }
        let title = "\(copying ? "Copy" : "Move") to \(destination.lastPathComponent)"
        let job = Job(title: title, isCopy: copying, count: plan.moves.count)
        let flag = CancelFlag()
        cancelFlags[job.id] = flag
        jobs.append(job)
        waiting.append((job, { [weak self] in
            await self?.run(job.id, plan: plan, title: title, copying: copying, flag: flag)
        }))
        if jobs.count(where: \.isRunning) == 0 { startNext() }
    }

    private func startNext() {
        guard !waiting.isEmpty else { return }
        let (job, work) = waiting.removeFirst()
        update(job.id) { $0.isRunning = true }
        Task {
            await work()
            cancelFlags[job.id] = nil
            jobs.removeAll { $0.id == job.id }
            startNext()
        }
    }

    private func run(_ id: UUID, plan: Transfer.Plan, title: String, copying: Bool, flag: CancelFlag) async {
        // Replace: what's in the way goes to the Trash first.
        let replaced = activity.trashReplaced(plan.replaced, title: "Replace in \(plan.moves[0].to.deletingLastPathComponent().lastPathComponent)")
        let moves = plan.moves.filter { move in
            // Anything that couldn't be trashed is still in the way: leave its item alone.
            !(replaced?.failures.contains(move.to) ?? false)
        }
        let done = DoneBytes()
        let show = Task {
            try? await Task.sleep(for: Self.showAfter)
            update(id) { $0.isShown = true }
        }
        let poll = Task {
            while !Task.isCancelled {
                update(id) { $0.doneBytes = done.value }
                try? await Task.sleep(for: Self.pollEvery)
            }
        }
        let entry = await Task.detached(priority: .userInitiated) { [weak self] in
            let total = moves.reduce(Int64(0)) { $0 + FileMover.size(of: $1.from) }
            await self?.update(id) { $0.totalBytes = total }
            let progress: FileCopier.Progress = { bytes in
                done.value = bytes
                return !flag.isSet
            }
            return copying ? FileMover.copy(moves, title: title, progress: progress)
                           : FileMover.move(moves, title: title, progress: progress)
        }.value
        show.cancel()
        poll.cancel()
        if entry.wasCancelled { Self.log.info("\(title, privacy: .public) stopped after \(entry.items.count) item(s)") }
        activity.recordTransfer(entry, replaced: replaced)
    }

    private func update(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
    }

    private static let log = Logger(subsystem: "app.mrigora.mac", category: "transfer")
}

/// Set from the main thread, read by the copy on its own thread.
private final class CancelFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)
    var isSet: Bool { state.withLock { $0 } }
    func set() { state.withLock { $0 = true } }
}

/// Bytes copied so far, written by the copy and read by the progress bar.
private final class DoneBytes: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: Int64(0))
    var value: Int64 {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}

/// Counts changes on disk in the folders a view shows, so it can read them
/// again at once: a download landing, Finder renaming something, a copy finishing.
@MainActor @Observable
final class DiskChanges {
    private(set) var count = 0
    @ObservationIgnored private var watchers: [FolderWatcher] = []
    @ObservationIgnored private var watched: [URL] = []

    func watch(_ folders: [URL]) {
        guard folders != watched else { return }
        watched = folders
        watchers = folders.map { folder in
            FolderWatcher(folder: folder) { [weak self] in
                MainActor.assumeIsolated { self?.count += 1 }
            }
        }
    }
}
