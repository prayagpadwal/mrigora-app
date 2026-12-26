import AppKit
import MrigoraCore
import SwiftUI

/// Two folders side by side, like a commander-style file manager: F5 copies
/// the active pane's selection into the other pane's folder, F6 moves it.
/// Finder basics work in each pane: rename, copy and paste files (also with
/// Finder), Go to Folder (⌘L), hidden files (⇧⌘.) and folder sizes.
struct DualPaneView: View {
    @Bindable var model: DualPaneModel
    @FocusState private var focus: DualPaneModel.Side?

    /// SwiftUI has no names for function keys; AppKit's private-use characters work.
    private static let f5 = KeyEquivalent(Character(UnicodeScalar(UInt16(NSF5FunctionKey))!))
    private static let f6 = KeyEquivalent(Character(UnicodeScalar(UInt16(NSF6FunctionKey))!))

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 8) {
                pane(.left)
                pane(.right)
            }
            .padding(8)
        }
        .onAppear { focus = model.active }
        .onChange(of: model.active) { _, side in focus = side }
        .onChange(of: focus) { _, side in if let side { model.active = side } }
        .alert("Rename", isPresented: Binding(get: { model.renaming != nil }, set: { if !$0 { model.renaming = nil } })) {
            TextField("Name", text: $model.renameText)
            Button("Rename") { if let item = model.renaming { model.rename(item, to: model.renameText) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Rename “\(model.renaming?.lastPathComponent ?? "")” to:")
        }
        .alert("Go to Folder", isPresented: Binding(get: { model.isGoingToFolder }, set: { if !$0 { model.endGoTo() } })) {
            TextField("~/Documents", text: $model.goToText)
            Button("Go") { model.goTo(model.goToText) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type a path. ~ is your home folder; other paths start from this pane's folder.")
        }
        .alert("Can't Do That", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text("Dual Pane").font(.title2.weight(.semibold))
            Spacer()
            let isEmpty = model.activeSelection.isEmpty
            let arrow = model.active == .left ? "→" : "←"
            Button {
                model.transfer(copying: true)
            } label: { Label("Copy \(arrow)", systemImage: "doc.on.doc") }
                .keyboardShortcut(Self.f5, modifiers: [])
                .help("Copy the selected items into the other pane's folder (F5)")
                .disabled(isEmpty)
            Button {
                model.transfer(copying: false)
            } label: { Label("Move \(arrow)", systemImage: "arrow.right.doc.on.clipboard") }
                .keyboardShortcut(Self.f6, modifiers: [])
                .help("Move the selected items into the other pane's folder (F6)")
                .disabled(isEmpty)
            Button("Swap", action: model.swap)
                .help("Swap the two folders")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func pane(_ side: DualPaneModel.Side) -> some View {
        Pane(model: model, side: side)
            .focused($focus, equals: side)
            .simultaneousGesture(TapGesture().onEnded { model.active = side })
    }
}

/// One side: a path bar, then the folder's subfolders and files.
private struct Pane: View {
    let model: DualPaneModel
    let side: DualPaneModel.Side
    @State private var contents = FolderListing.Contents.empty
    @State private var diskChanges = DiskChanges()

    private var folder: URL { model.folder(side) }

    var body: some View {
        VStack(spacing: 0) {
            header
            DeveloperBar(folder: folder)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.bottom, 6)
            Divider()
            List(selection: Binding(get: { model.selection(side) }, set: { model.setSelection($0, side) })) {
                ForEach(contents.folders, id: \.self) { url in
                    PaneRow(url: url, icon: TypeIcon.folder, size: model.folderSizes[url], isFolder: true, date: nil)
                        .task(id: model.reload) { await model.measure(url) }
                }
                ForEach(contents.files) { item in
                    PaneRow(url: item.url, icon: TypeIcon.icon(for: item.url), size: item.bytes, isFolder: false,
                            date: item.modified)
                }
            }
            .listStyle(.inset)
            .contextMenu(forSelectionType: URL.self) { urls in
                Button("Open") { urls.forEach(open) }
                Button("Rename…") {
                    model.setSelection(urls, side)
                    model.beginRename()
                }
                .disabled(urls.count != 1)
                Button("Copy") {
                    model.setSelection(urls, side)
                    model.copyToPasteboard()
                }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(Array(urls)) }
            } primaryAction: { urls in
                urls.forEach(open)
            }
            .overlay {
                if !contents.isReadable {
                    ContentUnavailableView("Can't read this folder", systemImage: "lock.fill",
                                           description: Text("Allow Mrigora access in System Settings › Privacy & Security."))
                        .allowsHitTesting(false)
                } else if contents.folders.isEmpty && contents.files.isEmpty {
                    // Clicks pass through to the list, so the pane becomes active.
                    ContentUnavailableView("Empty folder", systemImage: "folder").allowsHitTesting(false)
                }
            }
        }
        .background(.background, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(model.active == side ? Color.accentColor : Color.primary.opacity(0.1),
                          lineWidth: model.active == side ? 2 : 1))
        .task(id: ReloadKey(folder: folder, reload: model.reload, showHidden: model.showHidden,
                            activityChanges: model.activityChanges + diskChanges.count)) {
            diskChanges.watch([folder])
            let folder = folder, showHidden = model.showHidden
            let fresh = await Task.detached(priority: .userInitiated) {
                FolderListing.contents(of: [folder], library: [], showHidden: showHidden)
            }.value
            if fresh != contents { contents = fresh }
            model.setVisible(contents.folders + contents.files.map(\.url), side)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                model.open(folder.deletingLastPathComponent(), in: side)
            } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.borderless)
                .disabled(folder.path == "/")
                .help("Enclosing folder")
            Menu {
                ForEach(ancestors, id: \.self) { url in
                    Button(url.path == "/" ? "Macintosh HD" : url.lastPathComponent) { model.open(url, in: side) }
                }
                Divider()
                ForEach(Screen.locations, id: \.self) { screen in
                    if case .location(let location) = screen, let root = location.roots.first {
                        Button(location.name) { model.open(root, in: side) }
                    }
                }
                Divider()
                Button("Go to Folder…") {
                    model.active = side
                    model.beginGoTo()
                }
            } label: {
                Label(folder.lastPathComponent.isEmpty ? "Macintosh HD" : folder.lastPathComponent,
                      systemImage: "folder")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            Text("\(contents.folders.count + contents.files.count) items")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .help(folder.path)
    }

    /// This folder and every folder above it, innermost first.
    private var ancestors: [URL] {
        var result: [URL] = []
        var current = folder
        while true {
            result.append(current)
            guard current.path != "/" else { break }
            current = current.deletingLastPathComponent()
        }
        return result
    }

    private func open(_ url: URL) {
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]))
            .map { $0.isDirectory == true && $0.isPackage != true } ?? false
        if isFolder { model.open(url, in: side) } else { NSWorkspace.shared.open(url) }
    }
}

private struct ReloadKey: Hashable {
    let folder: URL
    let reload: Int
    let showHidden: Bool
    let activityChanges: Int
}

private struct PaneRow: View {
    let url: URL
    let icon: NSImage
    let size: Int64?
    let isFolder: Bool
    let date: Date?

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                .opacity(url.lastPathComponent.hasPrefix(".") ? 0.55 : 1)
            Spacer(minLength: 8)
            if let date {
                Text(date.formatted(date: .numeric, time: .omitted))
                    .foregroundStyle(.secondary).frame(width: 72, alignment: .trailing)
            }
            Text(size.map(ByteFormat.string) ?? (isFolder ? "…" : "—"))
                .foregroundStyle(.secondary).monospacedDigit().frame(width: 64, alignment: .trailing)
        }
        .font(.callout)
        .tag(url)
        // The list's own drag (itemProvider), so clicks, double-clicks and
        // selection stay native: .onDrag, .draggable or a drag gesture on a
        // row stopped clicks from selecting it. An NSURL item hands over a
        // link to the original file; nothing is copied.
        .itemProvider { NSItemProvider(object: url as NSURL) }
    }
}
