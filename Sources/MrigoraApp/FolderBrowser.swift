import MrigoraCore
import SwiftUI

/// Browses folders the way Finder does: folders first, then the files
/// directly inside. Double-click a folder to go in; the path bar and ⌘[ go
/// back. Used by Locations and Workspaces.
struct FolderBrowser<Accessory: View, Extra: View>: View {
    let rootName: String
    let emptySymbol: String
    let library: [FileItem]
    let isLoading: Bool
    /// Changes whenever the top level should be read again.
    let reloadKey: AnyHashable
    /// What the top level holds; deeper levels are read from disk.
    let topLevel: @Sendable ([FileItem]) -> FolderListing.Contents
    /// Where Paste puts files at the top level; nil where there's no one folder.
    var pasteRoot: URL? = nil
    /// Folders to watch at the top level, so changes on disk show at once.
    var watchedRoots: [URL] = []
    @ViewBuilder let accessory: () -> Accessory
    /// Shown under the title at the top level only.
    @ViewBuilder let extra: () -> Extra

    @Environment(Navigation.self) private var navigation
    /// The folders opened inside this place; kept in Navigation for Back and Forward.
    private var path: [URL] {
        get { navigation.folderPath }
        nonmutating set { navigation.folderPath = newValue }
    }
    @State private var contents = FolderListing.Contents.empty
    @State private var diskChanges = DiskChanges()
    @Environment(Selection.self) private var selection
    @Environment(FileOps.self) private var fileOps: FileOps?
    @Environment(ActivityModel.self) private var activity: ActivityModel?

    /// The folder on screen, where Paste puts files.
    private var currentFolder: URL? { path.last ?? pasteRoot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if path.isEmpty { extra() }
                if !contents.isReadable { accessNotice }
                if !contents.folders.isEmpty { folderGrid }
                if !contents.files.isEmpty || contents.folders.isEmpty {
                    FileGrid(items: contents.files, isLoading: isLoading, emptySymbol: emptySymbol,
                             emptyMessage: "This folder is empty.")
                }
            }
            .padding(24)
        }
        // Right-click on empty space, as in Finder; tiles and rows keep their own menus.
        .contentShape(.rect)
        .contextMenu {
            if let fileOps, currentFolder != nil {
                Button("New Folder") { fileOps.newFolder(in: currentFolder) }
                Button("Paste Items") { fileOps.paste(into: currentFolder, moving: false) }
                    .disabled(FileOps.pasteboardFiles().isEmpty)
                Divider()
                if let currentFolder {
                    Button("Show in Finder") { NSWorkspace.shared.open(currentFolder) }
                    Button("Open in Terminal") { DevApps.open(currentFolder, with: DevApps.terminal) }
                }
            }
        }
        .onAppear { fileOps?.currentFolder = currentFolder }
        .onChange(of: path) {
            fileOps?.currentFolder = currentFolder
            selection.clear()
        }
        .onDisappear { fileOps?.currentFolder = nil }
        .task(id: LoadKey(path: path, libraryCount: library.count, reload: reloadKey,
                          changes: (fileOps?.generation ?? 0) + (activity?.changes ?? 0) + diskChanges.count)) {
            diskChanges.watch(path.last.map { [$0] } ?? watchedRoots)
            let folder = path.last, library = library, topLevel = topLevel
            let fresh = await Task.detached(priority: .userInitiated) {
                folder.map { FolderListing.contents(of: [$0], library: library) } ?? topLevel(library)
            }.value
            if fresh != contents { contents = fresh }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                pathBar
                Spacer()
                if let currentFolder { DeveloperBar(folder: currentFolder) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(path.last?.lastPathComponent ?? rootName).font(.largeTitle.weight(.semibold))
                    .lineLimit(1).truncationMode(.middle)
                CountPill(text: (contents.folders.count + contents.files.count).formatted())
                Spacer()
                if let folder = path.last {
                    Button {
                        NSWorkspace.shared.open(folder)
                    } label: { Label("Open in Finder", systemImage: "folder") }
                } else {
                    accessory()
                }
            }
        }
    }

    private var pathBar: some View {
        HStack(spacing: 4) {
            crumb(rootName, depth: 0)
            ForEach(Array(path.enumerated()), id: \.offset) { index, folder in
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                crumb(folder.lastPathComponent, depth: index + 1)
            }
        }
        .font(.callout)
    }

    private func crumb(_ name: String, depth: Int) -> some View {
        Button(name) { path = Array(path.prefix(depth)) }
            .buttonStyle(.borderless)
            .foregroundStyle(depth == path.count ? .primary : .secondary)
            .disabled(depth == path.count)
    }

    private var accessNotice: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill").foregroundStyle(.orange)
            Text("Mrigora can't read this folder yet, so only files Spotlight knows about are shown.")
            Spacer()
            Button("Allow Access…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
            }
        }
        .font(.callout)
        .padding(12)
        .background(.orange.opacity(0.1), in: .rect(cornerRadius: 10))
    }

    private var folderGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 10, alignment: .leading)],
                  alignment: .leading, spacing: 10) {
            let order = contents.folders + contents.files.map(\.url)
            ForEach(contents.folders, id: \.self) { folder in
                FolderTile(folder: folder, isSelected: selection.selected.contains(folder),
                           targets: selection.selected.contains(folder) ? order.filter(selection.selected.contains) : [folder],
                           select: {
                               let wasOnly = selection.selected == [folder]
                               selection.click(folder, in: order)
                               fileOps?.slowClick(folder, selection: selection, wasOnlySelection: wasOnly)
                           },
                           open: {
                               fileOps?.cancelScheduledRename()
                               selection.clear()
                               path.append(folder)
                           })
            }
        }
    }
}

/// Reloads when the folder changes, Spotlight adds files, or the caller asks.
private struct LoadKey: Hashable {
    let path: [URL]
    let libraryCount: Int
    let reload: AnyHashable
    let changes: Int
}

private struct FolderTile: View {
    let folder: URL
    let isSelected: Bool
    /// What the right-click menu acts on: the selection, if this folder is in it.
    let targets: [URL]
    let select: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: TypeIcon.folder).resizable().frame(width: 28, height: 28)
            RenamableName(url: folder, font: .body)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.2)) : AnyShapeStyle(.quaternary.opacity(0.5)),
                    in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        // Like Finder: one click selects, two open.
        .onClicks(single: select, double: open)
        .contextMenu {
            ItemMenu(targets: targets, clicked: folder, isFolder: true, open: open)
        }
        .dragsFiles { [folder] }
        .help(folder.path)
    }
}
