import AppKit
import MrigoraCore
import Observation

/// What the user has selected in the current file list, shared by the
/// grid, the list, Quick Look and the Inspector.
@MainActor @Observable
final class Selection {
    enum ViewMode: String {
        case grid, list
    }

    private static let viewModeKey = "fileViewMode"
    private static let cardScaleKey = "cardScale"

    var selected: Set<URL> = []
    /// The last file clicked or moved to with the keyboard.
    var focused: URL?
    /// Where a Shift-click range starts: the last plain or ⌘-click.
    private var anchor: URL?
    /// The files the current list shows, in order, for Select All (⌘A).
    @ObservationIgnored var visible: [URL] = []
    /// The file Quick Look is showing, or nil when it is closed.
    var quickLookURL: URL?
    var showsInspector = false
    var viewMode: ViewMode {
        didSet { if persists { UserDefaults.standard.set(viewMode.rawValue, forKey: Self.viewModeKey) } }
    }
    /// Grid card size, ⌘+ and ⌘−; remembered.
    var cardScale: Double {
        didSet { if persists { UserDefaults.standard.set(cardScale, forKey: Self.cardScaleKey) } }
    }
    @ObservationIgnored private let persists: Bool

    /// - Parameter persists: false for snapshots, so they never change the user's saved view mode.
    init(persists: Bool = true) {
        self.persists = persists
        let saved = persists ? UserDefaults.standard.string(forKey: Self.viewModeKey) : nil
        viewMode = saved.flatMap(ViewMode.init) ?? .grid
        let savedScale = persists ? UserDefaults.standard.double(forKey: Self.cardScaleKey) : 0
        cardScale = savedScale > 0 ? CardScale.clamped(savedScale) : CardScale.standard
    }

    func clear() {
        selected = []
        focused = nil
        anchor = nil
        quickLookURL = nil
    }

    /// A plain click selects one file; ⌘-click adds or removes it;
    /// Shift-click selects everything from the last click to this one, in `order`.
    func click(_ url: URL, in order: [URL]) {
        // The click's own modifiers; the keyboard's live state can differ
        // by the time the handler runs.
        let modifiers = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        if modifiers.contains(.shift) {
            selected = Set(GridNavigation.range(from: anchor, to: url, in: order))
            focused = url
            return
        }
        anchor = url
        if modifiers.contains(.command) {
            if selected.contains(url) { selected.remove(url) } else { selected.insert(url) }
        } else {
            selected = [url]
        }
        focused = url
    }

    func selectAll() {
        selected = Set(visible)
        focused = visible.first
        anchor = visible.first
    }

    func select(_ url: URL) {
        selected = [url]
        focused = url
        anchor = url
    }

    /// The files an action should apply to: the selection when the clicked
    /// file is part of it, otherwise just the clicked file.
    func targets(for item: FileItem, in items: [FileItem]) -> [FileItem] {
        guard selected.contains(item.url), selected.count > 1 else { return [item] }
        return items.filter { selected.contains($0.url) }
    }

    func toggleQuickLook() {
        quickLookURL = quickLookURL == nil ? (focused ?? selected.first) : nil
    }
}
