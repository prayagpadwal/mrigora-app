import AppKit
import MrigoraCore
import SwiftUI
import UniformTypeIdentifiers

/// A file or folder name that turns into a text field while it's being
/// renamed, like Finder: Return saves, Esc cancels, clicking away saves.
/// (Clicking the one selected item again starts it: see `FileOps.slowClick`.)
struct RenamableName: View {
    let url: URL
    var font: Font = .callout
    @Environment(FileOps.self) private var fileOps: FileOps?
    @FocusState private var isEditing: Bool

    var body: some View {
        if let fileOps, fileOps.renaming == url {
            @Bindable var ops = fileOps
            TextField("Name", text: $ops.renameText)
                .textFieldStyle(.roundedBorder)
                .font(font)
                .focused($isEditing)
                .onAppear {
                    isEditing = true
                    selectBaseName()
                }
                .onSubmit { commit() }
                .onExitCommand { fileOps.cancelRename() }
                .onChange(of: isEditing) { _, editing in if !editing { commit() } }
        } else {
            // No gesture of its own: one on the name swallowed the item's click.
            Text(url.lastPathComponent)
                .font(font)
                .lineLimit(1).truncationMode(.middle)
        }
    }

    private func commit() {
        guard let fileOps, fileOps.renaming == url else { return }
        fileOps.rename(url, to: fileOps.renameText)
        fileOps.cancelRename()
    }

    /// Finder selects the name without its extension, so typing keeps ".pdf".
    private func selectBaseName() {
        DispatchQueue.main.async {
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
            let name = url.lastPathComponent as NSString
            let base = url.hasDirectoryPath || url.pathExtension.isEmpty
                ? name.length : name.deletingPathExtension.utf16.count
            editor.setSelectedRange(NSRange(location: 0, length: base))
        }
    }
}

/// The right-click menu for files and folders, in Finder's order and with
/// its items. `targets` is the selection when the clicked item is part of it.
struct ItemMenu: View {
    let targets: [URL]
    let clicked: URL
    let isFolder: Bool
    let open: () -> Void
    @Environment(Selection.self) private var selection
    @Environment(ActivityModel.self) private var activity
    @Environment(FileOps.self) private var fileOps: FileOps?
    @Environment(Navigation.self) private var navigation: Navigation?

    private var suffix: String { targets.count > 1 ? " \(targets.count) Items" : "" }
    private var isImage: Bool {
        !isFolder && (UTType(filenameExtension: clicked.pathExtension)?.conforms(to: .image) ?? false)
    }

    var body: some View {
        Button("Open\(suffix)", systemImage: "arrow.up.forward.app", action: open)
        if !isFolder { openWith }
        if navigation != nil {
            Button("Show in Enclosing Folder", systemImage: "folder") { showInEnclosingFolder() }
        }
        Divider()
        Button("Move\(suffix) to Trash", systemImage: "trash", role: .destructive) {
            activity.trash(targets, title: "Move to Trash")
            selection.clear()
        }
        Divider()
        Button("Get Info", systemImage: "info.circle") {
            selection.select(clicked)
            selection.showsInspector = true
        }
        if let fileOps {
            if targets.count == 1 {
                Button("Rename", systemImage: "pencil") { selection.select(clicked); fileOps.beginRename(clicked) }
            }
            Button(targets.count == 1 ? "Compress “\(clicked.lastPathComponent)”" : "Compress\(suffix)",
                   systemImage: "doc.zipper") { fileOps.compress(targets) }
            Button("Duplicate\(suffix)", systemImage: "plus.square.on.square") { fileOps.duplicate(targets) }
            Button("Make Alias", systemImage: "arrowshape.turn.up.right") { fileOps.makeAlias(of: targets) }
        }
        Button("Quick Look", systemImage: "eye") { selection.select(clicked); selection.quickLookURL = clicked }
        Divider()
        if let fileOps {
            Button("Copy\(suffix)", systemImage: "doc.on.doc") { fileOps.copy(targets) }
        }
        Button("Copy Path", systemImage: "link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(targets.map(\.path).joined(separator: "\n"), forType: .string)
        }
        ShareLink(items: targets) { Label("Share…", systemImage: "square.and.arrow.up") }
        Divider()
        tags
        Divider()
        Button("Show in Finder", systemImage: "macwindow") { NSWorkspace.shared.activateFileViewerSelecting(targets) }
        if isFolder {
            Button("Open in Terminal", systemImage: "terminal") { DevApps.open(clicked, with: DevApps.terminal) }
        }
        if isImage {
            Button("Set Desktop Picture", systemImage: "photo") { setDesktopPicture() }
        }
    }

    /// The apps that can open the file, the default one first.
    private var openWith: some View {
        Menu("Open With") {
            let apps = NSWorkspace.shared.urlsForApplications(toOpen: clicked)
            let preferred = NSWorkspace.shared.urlForApplication(toOpen: clicked)
            ForEach(apps, id: \.self) { app in
                Button {
                    NSWorkspace.shared.open(targets, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                } label: {
                    Text(FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
                         + (app == preferred ? " (default)" : ""))
                }
            }
        }
    }

    /// Finder's coloured tags; ticked when the clicked item has it.
    private var tags: some View {
        Menu("Tags") {
            let current = FinderTags.tags(of: clicked)
            ForEach(FinderTags.colors, id: \.self) { tag in
                Button {
                    FinderTags.toggle(tag, on: targets)
                } label: {
                    Label { Text(tag) } icon: { Image(nsImage: Self.dot(tag, ticked: current.contains(tag))) }
                }
            }
        }
    }

    /// A coloured dot (with a tick when set). Menus tint symbol images
    /// black, so the dot is drawn as a non-template image.
    private static func dot(_ tag: String, ticked: Bool) -> NSImage {
        let color: NSColor = switch tag {
        case "Red": .systemRed
        case "Orange": .systemOrange
        case "Yellow": .systemYellow
        case "Green": .systemGreen
        case "Blue": .systemBlue
        case "Purple": .systemPurple
        default: .systemGray
        }
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            if ticked {
                NSColor.white.setStroke()
                let tick = NSBezierPath()
                tick.lineWidth = 1.6
                tick.move(to: NSPoint(x: 3.5, y: 6))
                tick.line(to: NSPoint(x: 5.3, y: 4))
                tick.line(to: NSPoint(x: 8.7, y: 8.2))
                tick.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Opens the item's folder in Mrigora with the item selected.
    private func showInEnclosingFolder() {
        navigation?.selectOnArrival = clicked
        navigation?.screen = .folder(clicked.deletingLastPathComponent())
    }

    private func setDesktopPicture() {
        for screen in NSScreen.screens {
            try? NSWorkspace.shared.setDesktopImageURL(clicked, for: screen, options: [:])
        }
    }
}
