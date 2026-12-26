import MrigoraCore
import SwiftUI

/// One workspace, browsed like a folder: its pinned folders (double-click
/// to go in) and pinned files. Drop folders or files on the page to add them.
struct WorkspaceView: View {
    let workspace: Workspace
    let model: WorkspacesModel
    let library: [FileItem]
    let isLoading: Bool
    @State private var isDropTarget = false
    @State private var isRenaming = false
    @State private var newName = ""

    var body: some View {
        let workspace = workspace
        FolderBrowser(rootName: workspace.name, emptySymbol: "square.stack.3d.up", library: library,
                      isLoading: isLoading, reloadKey: workspace.pinned,
                      topLevel: { workspace.contents(library: $0) }, watchedRoots: workspace.pinned) {
            HStack {
                Button("Rename…") { newName = workspace.name; isRenaming = true }
                Button("Add Folders or Files…") { model.choosePlaces(for: workspace) }
                    .buttonStyle(.borderedProminent)
            }
        } extra: {
            places
        }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: 3).padding(6)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            model.save(workspace.adding(files))
            return true
        } isTargeted: { isDropTarget = $0 }
        .alert("Rename Workspace", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { model.save(workspace.renamed(newName)) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private var places: some View {
        if workspace.pinned.isEmpty {
            ContentUnavailableView {
                Label("Nothing here yet", systemImage: "square.stack.3d.up")
            } description: {
                Text("Add a project's folders and files, or drag them onto this page. Nothing is moved.")
            } actions: {
                Button("Add Folders or Files…") { model.choosePlaces(for: workspace) }
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Gathers folders and files from anywhere. Nothing is moved.")
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10, alignment: .leading)],
                          alignment: .leading, spacing: 10) {
                    ForEach(workspace.pinned, id: \.self) { place in
                        PlaceChip(place: place) { model.save(workspace.removing(place)) }
                    }
                }
            }
        }
    }
}

private struct PlaceChip: View {
    let place: URL
    let remove: () -> Void

    private var exists: Bool { FileManager.default.fileExists(atPath: place.path) }

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: TypeIcon.icon(for: place))
                .resizable().frame(width: 22, height: 22)
                .opacity(exists ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 0) {
                Text(place.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(exists ? Self.folder(of: place) : "Missing")
                    .font(.caption).foregroundStyle(exists ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                    .lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 0)
            Button(action: remove) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.tertiary)
                .help("Remove from this workspace (the files stay where they are)")
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .onTapGesture(count: 2) { NSWorkspace.shared.open(place) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(place) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([place]) }
            Divider()
            Button("Remove from Workspace", action: remove)
        }
        .help(place.path)
    }

    private static func folder(of url: URL) -> String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}
