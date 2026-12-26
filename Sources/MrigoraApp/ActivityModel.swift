import AppKit
import MrigoraCore
import Observation

/// Every file Mrigora moves goes through here: it is moved to the Trash,
/// recorded in Activity, and can be put back with Undo or ⌘Z.
@MainActor @Observable
final class ActivityModel {
    static let storeURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mrigora/activity.json")

    private(set) var log: ActivityLog
    /// The latest change, shown in a banner with Undo.
    private(set) var banner: ActivityEntry?
    /// Why the last undo couldn't put everything back.
    private(set) var problem: String?
    /// True when the problem is macOS's App Management setting, which the
    /// notice can open.
    private(set) var problemNeedsAppManagement = false
    /// The window's undo manager, so ⌘Z and Edit ▸ Undo work.
    @ObservationIgnored weak var undoManager: UndoManager?
    /// Changes after every undo, redo or new action, so Edit ▸ Undo
    /// re-reads its title once the undo manager has settled.
    private(set) var undoGeneration = 0
    /// Bumped after every change, undo or redo, so folder views read the
    /// disk again (Undo from the banner never goes through the undo manager).
    private(set) var changes = 0
    @ObservationIgnored private var undoObservers: [NSObjectProtocol] = []
    @ObservationIgnored private let persists: Bool
    /// Told which files just left their place, so lists drop them at once
    /// instead of waiting for Spotlight to notice.
    @ObservationIgnored var onRemoved: (([URL]) -> Void)?

    /// - Parameter persists: false for snapshots and reports, so they never touch the saved Activity.
    init(persists: Bool = true) {
        self.persists = persists
        log = persists ? ActivityLog.load(from: Self.storeURL) : ActivityLog()
        let names: [Notification.Name] = [.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
                                          .NSUndoManagerDidCloseUndoGroup]
        undoObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.undoGeneration += 1 }
            }
        }
    }

    /// - Parameter asksForPassword: false for automatic rules, which must
    ///   never pop up a password prompt the user didn't ask for.
    @discardableResult
    func trash(_ urls: [URL], title: String, asksForPassword: Bool = true) -> ActivityEntry {
        let entry = record(FileMover.trash(urls, title: title))
        if asksForPassword && !entry.failures.isEmpty {
            problem = nil  // Not yet: the password prompt gets a chance first.
            trashWithPassword(entry.failures, title: title)
        }
        return entry
    }

    /// Files owned by the system, such as App Store apps, can't be moved by
    /// Mrigora alone. Finder can: it asks for the password, moves them to the
    /// Trash, and its Put Back still works.
    private func trashWithPassword(_ urls: [URL], title: String) {
        let sizes = Dictionary(uniqueKeysWithValues: urls.map { ($0, FileMover.size(of: $0)) })
        Task {
            let moved = await Self.trashWithFinder(urls)
            let items = urls.compactMap { url in
                moved[url].map { TrashRecord(original: url, trashed: $0, bytes: sizes[url] ?? 0) }
            }
            let left = urls.filter { moved[$0] == nil }
            record(ActivityEntry(title: title, items: items, failures: left))
            if !left.isEmpty {
                // macOS blocks every app from changing other apps unless the
                // user turns on App Management for it, password or not.
                if left.allSatisfy({ $0.pathExtension == "app" }) {
                    problem = "macOS blocked Mrigora from removing \(left.count == 1 ? left[0].deletingPathExtension().lastPathComponent : Plural.count(left.count, "app")). Turn on Mrigora under App Management, then try again."
                    problemNeedsAppManagement = true
                    return
                }
                problem = left.count == 1
                    ? "“\(left[0].lastPathComponent)” wasn't moved to the Trash. macOS needs your password to remove it."
                    : "\(Plural.count(left.count, "item")) weren't moved to the Trash. macOS needs your password to remove them."
            }
        }
    }

    /// Moves files into new places, such as folders on the Desktop.
    @discardableResult
    func move(_ moves: [FileMove], title: String) -> ActivityEntry {
        record(FileMover.move(moves, title: title))
    }

    /// Makes "untitled folder" in `parent`; Undo sends it to the Trash.
    /// Returns the new folder, or nil if it couldn't be made.
    func makeFolder(in parent: URL) -> URL? {
        record(FileMover.makeFolder(in: parent, title: "New Folder")).items.first?.trashed
    }

    /// Finder's Compress and Make Alias; Undo sends what they made to the Trash.
    func compress(_ items: [URL]) {
        record(FileMover.compress(items, title: "Compress"))
    }

    func makeAlias(of items: [URL]) {
        record(FileMover.makeAlias(of: items, title: "Make Alias"))
    }

    /// Copies files into new places; Undo sends the copies to the Trash.
    @discardableResult
    func copy(_ moves: [FileMove], title: String) -> ActivityEntry {
        record(FileMover.copy(moves, title: title))
    }

    /// Items in the way of a Replace go to the Trash first. Undo of the copy
    /// or move that replaced them brings them back too, so there's no undo
    /// of their own.
    func trashReplaced(_ urls: [URL], title: String) -> ActivityEntry? {
        guard !urls.isEmpty else { return nil }
        return record(FileMover.trash(urls, title: title), registersUndo: false)
    }

    /// A copy or move run in the background by `TransferQueue`. `replaced`
    /// is what it trashed first, put back when this is undone, or at once if
    /// nothing was copied or moved after all.
    func recordTransfer(_ entry: ActivityEntry, replaced: ActivityEntry?) {
        if let replaced, !replaced.items.isEmpty {
            guard !entry.items.isEmpty else {
                undo(replaced)
                return
            }
            linkedUndo[entry.id] = replaced
        }
        record(entry)
    }

    /// What else to undo with an entry: the items a Replace trashed.
    @ObservationIgnored private var linkedUndo: [UUID: ActivityEntry] = [:]

    @discardableResult
    private func record(_ entry: ActivityEntry, registersUndo: Bool = true) -> ActivityEntry {
        problemNeedsAppManagement = false
        problem = entry.failures.isEmpty ? nil
            : "Couldn't \(entry.kind == .copy ? "copy" : "move") \(Plural.count(entry.failures.count, "item"))\(entry.kind == .trash ? " to the Trash" : "")."
        guard !entry.items.isEmpty else { return entry }
        changes += 1
        if entry.kind != .copy { onRemoved?(entry.items.map(\.original)) }
        log = log.adding(entry)
        banner = entry
        save()
        guard registersUndo else { return entry }
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.undo(entry) }
        }
        undoManager?.setActionName(entry.title)
        return entry
    }

    func undo(_ entry: ActivityEntry) {
        guard log.entries.first(where: { $0.id == entry.id })?.isUndone == false else { return }
        let result = FileMover.undo(entry)
        log = log.markingUndone(entry.id)
        changes += 1
        if let replaced = linkedUndo.removeValue(forKey: entry.id) {
            // The copies are in the Trash now; the replaced items go back.
            let back = FileMover.undo(replaced)
            log = log.markingUndone(replaced.id)
            if !back.failed.isEmpty {
                problem = "Couldn't put back \(Plural.count(back.failed.count, "replaced item"))."
                save()
                return
            }
        } else {
            registerRedo(of: entry)
        }
        if banner?.id == entry.id { banner = nil }
        problem = result.failed.isEmpty ? nil
            : "Couldn't put back \(Plural.count(result.failed.count, "item")): something else is in its place, or it's no longer in the Trash."
        save()
    }

    /// Edit ▸ Redo after ⌘Z: does the change again as a new Activity entry.
    /// Only an undo from the undo manager can be redone; the banner's and
    /// Activity's Undo buttons aren't part of the Edit menu's history.
    private func registerRedo(of entry: ActivityEntry) {
        guard let undoManager, undoManager.isUndoing else { return }
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.redo(entry) }
        }
        undoManager.setActionName(entry.title)
    }

    private func redo(_ entry: ActivityEntry) {
        let redone = record(FileMover.redo(entry))
        if !redone.failures.isEmpty {
            problem = "Couldn't redo \(Plural.count(redone.failures.count, "item")): something is in the way."
        }
    }

    func undoLast() {
        if let entry = log.lastUndoable { undo(entry) }
    }

    func dismissBanner() {
        banner = nil
    }

    /// Asks Finder to move items to the Trash, all in one request so macOS
    /// asks for the password once, and returns where each one went. An item
    /// counts as moved when it's gone from its place: Finder's own reply
    /// isn't reliable. Runs `osascript` in its own process, so the password
    /// prompt can take as long as the user needs without holding up Mrigora.
    private static func trashWithFinder(_ urls: [URL]) async -> [URL: URL] {
        let quoted = urls.map { url in
            let path = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "POSIX file \"\(path)\" as alias"
        }
        let script = "tell application \"Finder\" to delete {\(quoted.joined(separator: ", "))}"
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            process.terminationHandler = { _ in continuation.resume() }
            do { try process.run() } catch { continuation.resume() }
        }
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        return Dictionary(uniqueKeysWithValues: urls
            .filter { !FileManager.default.fileExists(atPath: $0.path) }
            .map { ($0, trash.appendingPathComponent($0.lastPathComponent)) })
    }

    func dismissProblem() {
        problem = nil
        problemNeedsAppManagement = false
    }

    func openAppManagementSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!)
    }

    private func save() {
        guard persists else { return }
        do {
            try log.save(to: Self.storeURL)
        } catch {
            NSLog("Mrigora: couldn't save Activity: \(error)")
        }
    }
}
