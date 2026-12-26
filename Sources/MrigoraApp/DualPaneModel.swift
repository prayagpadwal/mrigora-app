import AppKit
import MrigoraCore
import Observation

/// Dual Pane's state, shared with the menus so File, Go and View commands
/// act on the active pane. Every change to files goes through Activity.
@MainActor @Observable
final class DualPaneModel {
    enum Side: Hashable { case left, right }

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let leftKey = "dualPane.left", rightKey = "dualPane.right", hiddenKey = "dualPane.showHidden"

    private(set) var left: URL
    private(set) var right: URL
    private(set) var leftSelection: Set<URL> = []
    private(set) var rightSelection: Set<URL> = []
    var active: Side = .left
    private(set) var showHidden: Bool
    /// Bumped after every change so both panes read their folders again.
    private(set) var reload = 0
    /// The item being renamed, and the folder prompt (⌘L), shown as alerts.
    var renaming: URL?
    private(set) var isGoingToFolder = false
    /// What the rename and Go to Folder fields hold; filled when they open.
    var renameText = ""
    var goToText = ""
    /// Why the last rename or Go to Folder didn't happen.
    var problem: String?
    /// Folder sizes measured so far; cleared on reload.
    private(set) var folderSizes: [URL: Int64] = [:]

    @ObservationIgnored private let activity: ActivityModel
    @ObservationIgnored private let transfers: TransferQueue
    @ObservationIgnored private let defaults = UserDefaults.standard

    init(activity: ActivityModel, transfers: TransferQueue) {
        self.activity = activity
        self.transfers = transfers
        left = Self.folder(defaults: .standard, key: Self.leftKey, fallback: Self.home.appendingPathComponent("Desktop"))
        right = Self.folder(defaults: .standard, key: Self.rightKey, fallback: Self.home.appendingPathComponent("Downloads"))
        showHidden = UserDefaults.standard.bool(forKey: Self.hiddenKey)
    }

    private static func folder(defaults: UserDefaults, key: String, fallback: URL) -> URL {
        URL(fileURLWithPath: defaults.string(forKey: key) ?? fallback.path, isDirectory: true)
    }

    // MARK: Reading

    func folder(_ side: Side) -> URL { side == .left ? left : right }
    /// Changes whenever Activity moves anything, including Undo and Redo.
    var activityChanges: Int { activity.changes }
    func selection(_ side: Side) -> Set<URL> { side == .left ? leftSelection : rightSelection }
    var activeSelection: Set<URL> { selection(active) }
    var other: Side { active == .left ? .right : .left }

    // MARK: Navigation

    func open(_ folder: URL, in side: Side) {
        if side == .left { left = folder } else { right = folder }
        defaults.set(folder.path, forKey: side == .left ? Self.leftKey : Self.rightKey)
        setSelection([], side)
        active = side
    }

    /// What each pane lists, in order, for Select All (⌘A).
    @ObservationIgnored private var visible: [Side: [URL]] = [:]

    func setVisible(_ urls: [URL], _ side: Side) { visible[side] = urls }

    func selectAll() { setSelection(Set(visible[active] ?? []), active) }

    /// Selecting anything in a pane makes it the active one, whether by
    /// click, keyboard or accessibility.
    func setSelection(_ urls: Set<URL>, _ side: Side) {
        if side == .left { leftSelection = urls } else { rightSelection = urls }
        guard !urls.isEmpty else { return }
        active = side
        if side == .left { rightSelection = [] } else { leftSelection = [] }
    }

    func swap() {
        let (oldLeft, oldRight) = (left, right)
        open(oldRight, in: .left)
        open(oldLeft, in: .right)
        active = .left
    }

    /// ⌘L: false (with a problem to show) when the path doesn't exist.
    @discardableResult
    func goTo(_ text: String) -> Bool {
        guard let folder = GoToFolder.resolve(text, from: folder(active)) else {
            problem = "There's no folder at “\(text.trimmingCharacters(in: .whitespaces))”."
            return false
        }
        open(folder, in: active)
        return true
    }

    func toggleHidden() {
        showHidden.toggle()
        defaults.set(showHidden, forKey: Self.hiddenKey)
        refresh()
    }

    func refresh() {
        folderSizes = [:]
        reload += 1
    }

    // MARK: Changing files

    /// F5 / F6: the active selection into the other pane's folder.
    func transfer(copying: Bool) {
        let items = activeSelection.sorted { $0.path < $1.path }
        put(items, into: folder(other), copying: copying)
        setSelection([], active)
    }

    /// Edit ▸ Paste copies; Move Items Here (⌥⌘V) moves, like Finder.
    func paste(_ items: [URL], moving: Bool) {
        put(items, into: folder(active), copying: !moving)
    }

    /// Runs in the background with progress; both panes read their folders
    /// again when Activity records it.
    private func put(_ items: [URL], into destination: URL, copying: Bool) {
        transfers.transfer(items, into: destination, copying: copying)
    }

    /// Puts the active selection on the pasteboard as files, so Finder and other apps can paste them.
    func copyToPasteboard() {
        guard !activeSelection.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(activeSelection.sorted { $0.path < $1.path } as [NSURL])
    }

    func beginRename() {
        guard activeSelection.count == 1, let item = activeSelection.first else { return }
        renameText = item.lastPathComponent
        renaming = item
    }

    func beginGoTo() {
        goToText = folder(active).path
        isGoingToFolder = true
    }

    func endGoTo() {
        isGoingToFolder = false
    }

    func rename(_ item: URL, to name: String) {
        switch Rename.plan(item, to: name) {
        case .success(let move):
            activity.move([move], title: "Rename to \(move.to.lastPathComponent)")
            refresh()
            setSelection([move.to], active)
        case .failure(.unchanged):
            break
        case .failure(let problem):
            self.problem = problem.message
        }
    }

    // MARK: Folder sizes

    /// Measures a folder once, off the main thread.
    func measure(_ folder: URL) async {
        guard folderSizes[folder] == nil else { return }
        let bytes = await Task.detached(priority: .utility) { FileMover.size(of: folder) }.value
        folderSizes[folder] = bytes
    }
}
