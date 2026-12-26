import MrigoraCore
import SwiftUI

/// A Location browsed like Finder: its folders first, then the files
/// directly inside.
struct LocationView: View {
    let location: FolderLocation
    let library: [FileItem]
    let isLoading: Bool

    var body: some View {
        let roots = location.roots
        FolderBrowser(rootName: location.name, emptySymbol: location.symbol, library: library,
                      isLoading: isLoading, reloadKey: roots,
                      topLevel: { FolderListing.contents(of: roots, library: $0) }, pasteRoot: roots.first,
                      watchedRoots: roots) {
            Button {
                NSWorkspace.shared.open(roots[0])
            } label: { Label("Open in Finder", systemImage: "folder") }
        } extra: {
            EmptyView()
        }
    }
}

/// Any folder on disk, browsed like a Location.
struct FolderView: View {
    let folder: URL
    let library: [FileItem]
    let isLoading: Bool

    var body: some View {
        FolderBrowser(rootName: folder.lastPathComponent, emptySymbol: "folder", library: library,
                      isLoading: isLoading, reloadKey: folder,
                      topLevel: { FolderListing.contents(of: [folder], library: $0) }, pasteRoot: folder,
                      watchedRoots: [folder]) {
            Button {
                NSWorkspace.shared.open(folder)
            } label: { Label("Open in Finder", systemImage: "folder") }
        } extra: {
            EmptyView()
        }
    }
}
