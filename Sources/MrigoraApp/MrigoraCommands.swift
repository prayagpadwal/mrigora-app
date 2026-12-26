import AppKit
import MrigoraCore
import SwiftUI

/// The File and Go menus, with Finder's keyboard shortcuts wherever Finder has one.
struct MrigoraCommands: Commands {
    let models: AppModels

    var body: some Commands {
        // SwiftUI's own Undo item never shows the action's name, so this one
        // reads it from the window's undo manager ("Undo Move to Trash").
        // Reading undoGeneration makes the menu refresh after each change.
        CommandGroup(replacing: .undoRedo) {
            let _ = models.activity.undoGeneration
            let manager = NSApp.keyWindow?.firstResponder?.undoManager
            Button(manager?.undoMenuItemTitle ?? "Undo") {
                NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
            }
            .keyboardShortcut("z")
            .disabled(manager?.canUndo != true)
            Button(manager?.redoMenuItemTitle ?? "Redo") {
                NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(manager?.canRedo != true)
        }
        // Cut, Copy, Paste and Select All act on text while typing, and on
        // files otherwise: Copy puts the selected files on the pasteboard
        // (Finder can paste them), Paste copies files into the open folder.
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") { sendToText(#selector(NSText.cut(_:))) }
                .keyboardShortcut("x")
            Button("Copy") { if !sendToText(#selector(NSText.copy(_:))) { copyFiles() } }
                .keyboardShortcut("c")
            Button("Paste") { if !sendToText(#selector(NSText.paste(_:))) { pasteFiles(moving: false) } }
                .keyboardShortcut("v")
            Button("Select All") {
                guard !sendToText(#selector(NSText.selectAll(_:))) else { return }
                if isDualPane { models.dualPane.selectAll() } else { models.selection.selectAll() }
            }
                .keyboardShortcut("a")
        }
        CommandGroup(after: .newItem) {
            Button("New Folder") { models.fileOps.newFolder(in: models.fileOps.currentFolder) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(models.fileOps.currentFolder == nil)
            Divider()
            Button("Open") {
                if isDualPane { models.dualPane.activeSelection.forEach { NSWorkspace.shared.open($0) } }
                else { selectedURLs.forEach { NSWorkspace.shared.open($0) } }
            }
                .keyboardShortcut("o")
            Button("Quick Look") { models.selection.toggleQuickLook() }
                .keyboardShortcut("y")
            Button("Show in Finder") {
                if !selectedURLs.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(selectedURLs) }
            }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Copy Path") { copy(selectedURLs.map(\.path).joined(separator: "\n")) }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Button("Copy Text") { copy(selected.compactMap { models.index.recognizedText.text(for: $0) }
                .joined(separator: "\n\n")) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            Button("Rename…") { rename() }
                .disabled((isDualPane ? models.dualPane.activeSelection.count : models.selection.selected.count) != 1)
            Button("Move Items Here") { pasteFiles(moving: true) }
            .keyboardShortcut("v", modifiers: [.command, .option])
            .disabled(!isDualPane && models.fileOps.currentFolder == nil)
            Divider()
            Button("Move to Trash") { moveToTrash() }
                .keyboardShortcut(.delete, modifiers: .command)
        }
        CommandGroup(after: .toolbar) {
            Button("Make Cards Bigger") { models.selection.cardScale = CardScale.bigger(than: models.selection.cardScale) }
                .keyboardShortcut("+")
                .disabled(models.selection.cardScale >= CardScale.largest)
            Button("Make Cards Smaller") { models.selection.cardScale = CardScale.smaller(than: models.selection.cardScale) }
                .keyboardShortcut("-")
                .disabled(models.selection.cardScale <= CardScale.smallest)
            Button("Standard Card Size") { models.selection.cardScale = CardScale.standard }
                .keyboardShortcut("0")
            Divider()
            Button(models.dualPane.showHidden ? "Hide Hidden Files" : "Show Hidden Files") {
                models.dualPane.toggleHidden()
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
        }
        CommandMenu("Go") {
            Button("Back") { models.navigation.goBack() }
                .keyboardShortcut("[")
                .disabled(!models.navigation.history.canGoBack)
            Button("Forward") { models.navigation.goForward() }
                .keyboardShortcut("]")
                .disabled(!models.navigation.history.canGoForward)
            Button("Enclosing Folder") { models.navigation.goUp() }
                .keyboardShortcut(.upArrow)
                .disabled(!models.navigation.canGoUp)
            Divider()
            go("Home", .home, "h", [.command, .shift])
            go("Health", .health, "4", .command)
            go("Recents", .recents, "f", [.command, .shift])
            go("Applications", .category(.apps), "a", [.command, .shift])
            if let desktop = location("Desktop") { go("Desktop", desktop, "d", [.command, .shift]) }
            if let documents = location("Documents") { go("Documents", documents, "o", [.command, .shift]) }
            if let downloads = location("Downloads") { go("Downloads", downloads, "l", [.command, .option]) }
            go("Dual Pane", .dualPane, "d", .command)
            Button("Go to Folder…") {
                models.navigation.query = ""
                models.navigation.screen = .dualPane
                models.dualPane.beginGoTo()
            }
            .keyboardShortcut("l")
            Divider()
            go("Download Sources", .downloadedFrom, "j", [.command, .shift])
            go("Duplicates", .duplicates, "u", [.command, .option])
            go("Activity", .activity, "5", .command)
        }
    }

    @MainActor private var isDualPane: Bool { models.navigation.screen == .dualPane }

    /// Sends an editing command to the text being typed in, if any; true when it was.
    @discardableResult
    @MainActor private func sendToText(_ action: Selector) -> Bool {
        guard NSApp.keyWindow?.firstResponder is NSText else { return false }
        return NSApp.sendAction(action, to: nil, from: nil)
    }

    @MainActor private func copyFiles() {
        if isDualPane { models.dualPane.copyToPasteboard() }
        else { models.fileOps.copy(selectedURLs) }
    }

    @MainActor private func pasteFiles(moving: Bool) {
        if isDualPane { models.dualPane.paste(FileOps.pasteboardFiles(), moving: moving) }
        else { models.fileOps.paste(into: models.fileOps.currentFolder, moving: moving) }
    }

    @MainActor private func rename() {
        if isDualPane { models.dualPane.beginRename() }
        else if let item = models.selection.selected.first { models.fileOps.beginRename(item) }
    }

    /// Everything selected, folders and files outside the Library included.
    @MainActor private var selectedURLs: [URL] {
        models.selection.selected.sorted { $0.path < $1.path }
    }

    /// The selected files in the current list, in Library order.
    @MainActor private var selected: [FileItem] {
        let urls = models.selection.selected
        return urls.isEmpty ? [] : models.index.items.filter { urls.contains($0.url) }
    }

    /// ⌘⌫ in the search field deletes the text, as everywhere on the Mac;
    /// only with a file list in focus does it move files.
    @MainActor private func moveToTrash() {
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.deleteToBeginningOfLine(nil)
            return
        }
        if isDualPane {
            let urls = models.dualPane.activeSelection.sorted { $0.path < $1.path }
            guard !urls.isEmpty else { return }
            models.activity.trash(urls, title: "Move to Trash")
            models.dualPane.setSelection([], models.dualPane.active)
            models.dualPane.refresh()
            return
        }
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        models.activity.trash(urls, title: "Move to Trash")
        models.selection.clear()
    }

    private func go(_ title: String, _ screen: Screen, _ key: KeyEquivalent, _ modifiers: EventModifiers) -> some View {
        Button(title) {
            // A search covers every screen, so going somewhere ends it.
            models.navigation.query = ""
            models.navigation.screen = screen
        }
            .keyboardShortcut(key, modifiers: modifiers)
    }

    private func location(_ name: String) -> Screen? {
        Screen.locations.first { if case .location(let location) = $0 { location.name == name } else { false } }
    }

    private func copy(_ text: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
