import AppKit
import MrigoraCore
import SwiftUI

struct SidebarView: View {
    @Binding var selection: Screen?
    let index: LibraryIndex
    let projects: DevCleanModel
    let caches: CachesModel
    let duplicates: DuplicatesModel
    let workspaces: WorkspacesModel
    let smartCleanBytes: Int64
    @Environment(SavedSearchesModel.self) private var savedSearches: SavedSearchesModel?
    // Which sections are open; click a heading to fold it. Remembered.
    @AppStorage("sidebar.locations") private var showsLocations = true
    @AppStorage("sidebar.savedSearches") private var showsSavedSearches = true
    @AppStorage("sidebar.workspaces") private var showsWorkspaces = true
    @AppStorage("sidebar.cleanUp") private var showsCleanUp = true

    var body: some View {
        List(selection: $selection) {
            // The brand scrolls with the list: pinned above it with
            // safeAreaInset, macOS drew a divider through the icon.
            brand.listRowInsets(EdgeInsets()).selectionDisabled()
            Section { rows(Screen.library) }
            // Locations sit high, where Finder keeps its folders.
            // Each foldable section starts with its heading as an ordinary row:
            // a real section header gets macOS's own hover arrow, which made
            // two arrows (and two controls) for one job.
            Section {
                FoldingHeader(title: "Locations", isExpanded: $showsLocations)
                if showsLocations { rows([.dualPane] + Screen.locations) }
            }
            Section { rows(Screen.collections) }
            if let savedSearches, !savedSearches.searches.isEmpty {
                Section {
                    FoldingHeader(title: "Saved Searches", isExpanded: $showsSavedSearches)
                    if showsSavedSearches {
                    ForEach(savedSearches.searches) { search in
                        Label(search.name, systemImage: Screen.savedSearch(search.id).symbol)
                            .lineLimit(1)
                            .tag(Screen.savedSearch(search.id))
                            .contextMenu {
                                Button("Delete Saved Search", role: .destructive) {
                                    if selection == .savedSearch(search.id) { selection = .home }
                                    savedSearches.delete(search.id)
                                }
                            }
                    }
                    }
                }
            }
            Section {
                FoldingHeader(title: "Workspaces", isExpanded: $showsWorkspaces)
                if showsWorkspaces { workspaceRows }
            }
            Section {
                FoldingHeader(title: "Make Space", isExpanded: $showsCleanUp)
                if showsCleanUp { rows(Screen.cleanUpScreens) }
            }
        }
        .modifier(SoftTopEdge())
    }

    private var brand: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 32, height: 32)
            Text("Mrigora").font(.title3.bold())
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var workspaceRows: some View {
        ForEach(workspaces.workspaces) { workspace in
            Label(workspace.name, systemImage: Screen.workspace(workspace.id).symbol)
                .tag(Screen.workspace(workspace.id))
                .dropDestination(for: URL.self) { urls, _ in
                    workspaces.save(workspace.adding(urls.filter(\.isFileURL)))
                    return true
                }
                .contextMenu {
                    Button("Delete Workspace", role: .destructive) {
                        if selection == .workspace(workspace.id) { selection = .home }
                        workspaces.delete(workspace.id)
                    }
                }
        }
        Button {
            selection = .workspace(workspaces.create().id)
        } label: {
            Label("New Workspace", systemImage: "plus")
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .dropDestination(for: URL.self) { urls, _ in
            selection = .workspace(workspaces.create(pinning: urls.filter(\.isFileURL)).id)
            return true
        }
    }

    private func rows(_ screens: [Screen]) -> some View {
        ForEach(screens, id: \.self) { screen in
            HStack {
                Label(screen.title, systemImage: screen.symbol)
                Spacer()
                badge(for: screen)
            }
            .tag(screen)
        }
    }

    @ViewBuilder private func badge(for screen: Screen) -> some View {
        let stats = index.stats
        switch screen {
        case .category(let category):
            count(stats.shelf(category)?.count)
        case .screenshots:
            count(stats.screenshots.count)
        case .downloadedFrom:
            count(stats.sources.count)
        case .largeFiles where !stats.largeFiles.isEmpty:
            Text("\(stats.largeFiles.count)")
                .font(.caption.bold()).monospacedDigit()
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(.orange, in: .capsule).foregroundStyle(.white)
        case .smartClean:
            size(smartCleanBytes)
        case .duplicates:
            size(duplicates.reclaimableBytes)
        case .cleanupList(let list):
            size(list.items(in: stats).totalBytes)
        case .cleanUp:
            size(CleanupSummary(projects: projects.projects, caches: caches.entries).totalBytes)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func size(_ bytes: Int64) -> some View {
        if bytes > 0 {
            Text(ByteFormat.string(bytes))
                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.green)
        }
    }

    private func count(_ value: Int?) -> some View {
        Text(value.map { $0.formatted() } ?? "")
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
    }
}

/// The search field and library size that sit above every screen.
struct TopBar: View {
    @Binding var query: String
    let librarySize: Int64
    @Environment(Selection.self) private var selection
    @Environment(Navigation.self) private var navigation
    @Environment(FileOps.self) private var fileOps
    @Environment(ActivityModel.self) private var activity
    @FocusState private var isSearchFocused: Bool

    private var selectedURLs: [URL] { selection.selected.sorted { $0.path < $1.path } }

    var body: some View {
        HStack(spacing: 16) {
            backForward
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Describe a file: “spreadsheets from slack this month”", text: $query)
                    .textFieldStyle(.plain)
                    .focused($isSearchFocused)
                    .onExitCommand { query = ""; isSearchFocused = false }
                if query.isEmpty {
                    Text("⌘F").font(.caption.monospaced()).foregroundStyle(.tertiary)
                } else {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: 420)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 9))

            Spacer()
            HStack(spacing: 4) {
                Text("Library").foregroundStyle(.secondary)
                Text(ByteFormat.string(librarySize)).fontWeight(.semibold).monospacedDigit()
            }
            .font(.callout)

            quickActions

            Picker("View", selection: Bindable(selection).viewMode) {
                Image(systemName: "square.grid.2x2").help("Grid (⌘1)").tag(Selection.ViewMode.grid)
                Image(systemName: "list.bullet").help("List (⌘2)").tag(Selection.ViewMode.list)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Button { selection.showsInspector.toggle() } label: {
                Image(systemName: "sidebar.right")
            }
            .help("Show Inspector (⌘I)")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background { shortcuts }
    }

    private var backForward: some View {
        ControlGroup {
            Button { navigation.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(!navigation.history.canGoBack)
                .help("Back (⌘[)")
            Button { navigation.goForward() } label: { Image(systemName: "chevron.right") }
                .disabled(!navigation.history.canGoForward)
                .help("Forward (⌘])")
        }
        .fixedSize()
    }

    /// The everyday actions only: new folder, share, trash.
    private var quickActions: some View {
        HStack(spacing: 14) {
            Button { fileOps.newFolder(in: fileOps.currentFolder) } label: {
                Image(systemName: "folder.badge.plus")
            }
            .disabled(fileOps.currentFolder == nil)
            .help("New Folder (⇧⌘N)")
            ShareLink(items: selectedURLs) { Image(systemName: "square.and.arrow.up") }
                .disabled(selectedURLs.isEmpty)
                .help("Share")
            Button {
                activity.trash(selectedURLs, title: "Move to Trash")
                selection.clear()
            } label: { Image(systemName: "trash") }
            .disabled(selectedURLs.isEmpty)
            .help("Move to Trash (⌘⌫)")
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
        .imageScale(.large)
        .padding(.leading, 8)
    }

    /// Invisible buttons that give the window its keyboard shortcuts.
    private var shortcuts: some View {
        Group {
            Button("Search") { isSearchFocused = true }.keyboardShortcut("f")
            Button("Grid") { selection.viewMode = .grid }.keyboardShortcut("1")
            Button("List") { selection.viewMode = .list }.keyboardShortcut("2")
            Button("Inspector") { selection.showsInspector.toggle() }.keyboardShortcut("i")
        }
        .hidden()
    }
}

/// On macOS 26 a scrolled sidebar showed a gray band with a hard line under
/// the window buttons; the soft edge fades the list out instead, like Finder.
private struct SoftTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

/// A section's heading row, the one control that folds it: click anywhere on
/// it. Drawn like a sidebar heading, but it can't be selected.
private struct FoldingHeader: View {
    let title: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .contentShape(.rect)
        }
        // Inside a List only a borderless button gets the click; .plain didn't.
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(isExpanded ? "Hide \(title)" : "Show \(title)")
        .selectionDisabled()
        .padding(.top, 6)
    }
}
