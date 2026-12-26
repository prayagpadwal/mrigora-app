import MrigoraCore
import SwiftUI

@main
struct MrigoraApp: App {
    static let mainWindowID = "main"
    @State private var models = AppModels()

    init() {
        Snapshots.renderIfRequested()
        DemoClips.renderIfRequested()
    }

    var body: some Scene {
        WindowGroup("Mrigora", id: Self.mainWindowID) {
            RootView(models: models)
                .frame(minWidth: 900, minHeight: 580)
                .task { models.quickSearch.registerHotKey() }
        }
        .commands { MrigoraCommands(models: models) }
        MenuBarExtra {
            MenuBarContent(models: models)
                .environment(models.activity)
                .environment(models.selection)
        } label: {
            MenuBarLabel(health: models.health)
                .task { models.health.start() }
        }
        .menuBarExtraStyle(.window)
        Settings { SettingsView() }
    }
}

/// Every screen's model, created once and shared.
@MainActor
final class AppModels {
    let index = LibraryIndex()
    let navigation = Navigation()
    let health: HealthModel
    let tidy: TidyModel
    let notifications: NotificationRouter
    let activity: ActivityModel
    let projects: DevCleanModel
    let caches: CachesModel
    let duplicates: DuplicatesModel
    let textScanner: TextScanner
    let quickSearch: QuickSearchController
    let selection: Selection
    let workspaces: WorkspacesModel
    let dualPane: DualPaneModel
    let fileOps: FileOps
    let transfers: TransferQueue
    let savedSearches: SavedSearchesModel

    init(persistsPreferences: Bool = true) {
        activity = ActivityModel(persists: persistsPreferences)
        health = HealthModel(persists: persistsPreferences)
        tidy = TidyModel(activity: activity, index: index)
        notifications = NotificationRouter(navigation: navigation)
        activity.onRemoved = { [index] urls in index.forget(urls) }
        projects = DevCleanModel(activity: activity)
        caches = CachesModel(activity: activity)
        duplicates = DuplicatesModel(activity: activity)
        transfers = TransferQueue(activity: activity)
        dualPane = DualPaneModel(activity: activity, transfers: transfers)
        fileOps = FileOps(activity: activity, transfers: transfers)
        savedSearches = SavedSearchesModel(persists: persistsPreferences)
        if persistsPreferences { IntentBridge.navigation = navigation }
        selection = Selection(persists: persistsPreferences)
        fileOps.selectItem = { [selection] url in selection.select(url) }
        workspaces = WorkspacesModel(persists: persistsPreferences)
        textScanner = TextScanner(index: index)
        quickSearch = QuickSearchController(index: index)
    }

    /// Recomputed only when the Library or the duplicates change; the
    /// sidebar asks for it on every redraw.
    var smartClean: SmartClean {
        let key = SmartCleanKey(library: index.generation, duplicates: duplicates.groups.map(\.id))
        if let cached = smartCleanCache, cached.key == key { return cached.plan }
        let plan = SmartClean(stats: index.stats, duplicates: duplicates.groups, items: index.items)
        smartCleanCache = (key, plan)
        return plan
    }

    private struct SmartCleanKey: Equatable {
        let library: Int
        let duplicates: [String]
    }

    private var smartCleanCache: (key: SmartCleanKey, plan: SmartClean)?
}

/// Which screen is showing and what's typed in the search field, shared
/// by the window and the menu bar commands.
@MainActor @Observable
final class Navigation {
    /// One place in the window: a screen, and the folders opened inside it.
    struct Place: Equatable {
        var screen: Screen
        var folderPath: [URL]
    }

    var screen: Screen? = .home {
        didSet {
            guard !isRestoring, oldValue != screen else { return }
            isRestoring = true
            folderPath = []
            isRestoring = false
            record()
        }
    }
    /// Folders opened inside a Location or Workspace, outermost first.
    var folderPath: [URL] = [] {
        didSet { if !isRestoring && oldValue != folderPath { record() } }
    }
    var query = ""
    /// Selected once the next screen shows (Show in Enclosing Folder).
    @ObservationIgnored var selectOnArrival: URL?
    /// Back and Forward (⌘[ and ⌘]).
    private(set) var history = NavigationHistory(start: Place(screen: .home, folderPath: []))
    @ObservationIgnored private var isRestoring = false

    func goBack() { history.goBack().map(restore) }
    func goForward() { history.goForward().map(restore) }

    /// Finder's Enclosing Folder (⌘↑): out of the open folder, or to a folder's parent.
    func goUp() {
        if !folderPath.isEmpty {
            folderPath.removeLast()
        } else if case .folder(let folder) = screen, folder.path != "/" {
            screen = .folder(folder.deletingLastPathComponent())
        }
    }

    var canGoUp: Bool {
        if !folderPath.isEmpty { return true }
        if case .folder(let folder) = screen { return folder.path != "/" }
        return false
    }

    private func record() {
        history.visit(Place(screen: screen ?? .home, folderPath: folderPath))
    }

    private func restore(_ place: Place) {
        isRestoring = true
        screen = place.screen
        folderPath = place.folderPath
        isRestoring = false
    }
}

/// Everything the sidebar can show.
enum Screen: Hashable {
    case home, health, recents
    case category(FileCategory)
    case largeFiles, screenshots, duplicates, downloadedFrom
    case source(String)
    case cleanUp, projects, caches
    case cleanupList(CleanupList)
    case activity, tidyUp, smartClean
    case workspace(Workspace.ID)
    case location(FolderLocation)
    case dualPane
    case savedSearch(SavedSearch.ID)
    /// Any folder on disk, as opened by Show in Enclosing Folder.
    case folder(URL)

    static let library: [Screen] = [.home, .health, .recents] + FileCategory.allCases.map { .category($0) }
    static let collections: [Screen] = [.largeFiles, .screenshots, .downloadedFrom]
    static let cleanUpScreens: [Screen] = [.smartClean, .duplicates] + CleanupList.allCases.map { .cleanupList($0) }
        + [.tidyUp, .cleanUp, .activity]
    /// Standard folders (with their cloud copies), then each cloud drive.
    static let locations: [Screen] = (FolderLocation.standard() + FolderLocation.cloudDrives()).map { .location($0) }

    var title: String {
        switch self {
        case .home: "Home"
        case .health: "Health"
        case .recents: "Recents"
        case .category(let category): category.title
        case .largeFiles: "Large Files"
        case .screenshots: "Screenshots"
        case .duplicates: "Duplicates"
        case .downloadedFrom: "Download Sources"
        case .source(let name): name
        case .cleanUp: "Developer Junk"
        case .projects: "Projects"
        case .caches: "Caches"
        case .cleanupList(let list): list.title
        case .activity: "Activity"
        case .tidyUp: "Tidy Up"
        case .smartClean: "Smart Clean"
        case .workspace: "Workspace"
        case .location(let location): location.name
        case .dualPane: "Dual Pane"
        case .savedSearch: "Saved Search"
        case .folder(let url): url.lastPathComponent
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .health: "heart.text.square"
        case .recents: "clock"
        case .category(let category): category.symbol
        case .largeFiles: "externaldrive"
        case .screenshots: "camera.viewfinder"
        case .duplicates: "doc.on.doc"
        case .downloadedFrom, .source: "arrow.down.circle"
        case .cleanUp: "hammer"
        case .projects: "folder.badge.gearshape"
        case .caches: "shippingbox"
        case .cleanupList(let list): list.symbol
        case .activity: "clock.arrow.circlepath"
        case .tidyUp: "wand.and.stars"
        case .smartClean: "checklist.checked"
        case .workspace: "square.stack.3d.up"
        case .location(let location): location.symbol
        case .dualPane: "rectangle.split.2x1"
        case .savedSearch: "magnifyingglass.circle"
        case .folder: "folder"
        }
    }

    /// A file-name-safe name, used for snapshots.
    var slug: String { title.lowercased().replacingOccurrences(of: " ", with: "-") }
}

struct RootView: View {
    let models: AppModels
    @Environment(\.undoManager) private var undoManager

    /// Leave `initialScreen` nil to keep whatever screen was asked for last
    /// (the menu bar sets it before opening the window).
    init(models: AppModels, initialScreen: Screen? = nil, initialQuery: String = "") {
        self.models = models
        guard let initialScreen else { return }
        models.navigation.screen = initialScreen
        models.navigation.query = initialQuery
    }

    var body: some View {
        @Bindable var navigation = models.navigation
        NavigationSplitView {
            SidebarView(selection: $navigation.screen, index: models.index, projects: models.projects,
                        caches: models.caches, duplicates: models.duplicates,
                        workspaces: models.workspaces, smartCleanBytes: models.smartClean.safeBytes)
                .navigationSplitViewColumnWidth(min: 210, ideal: 230)
                .modifier(ClearTitleBar())
        } detail: {
            VStack(spacing: 0) {
                TopBar(query: $navigation.query, librarySize: models.index.stats.totalBytes)
                Divider()
                content
            }
            .overlay(alignment: .bottom) {
                // A copy in progress sits where the Undo banner shows when it's done.
                if models.transfers.jobs.contains(where: \.isShown) {
                    TransferPanel(queue: models.transfers)
                } else {
                    ActivityBanner(activity: models.activity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: models.transfers.jobs.map(\.isShown))
            .inspector(isPresented: inspectorShown) {
                InspectorView(items: selectedItems, folders: selectedFolders,
                              recognizedText: models.index.recognizedText)
            }
        }
        .environment(models.selection)
        .environment(models.activity)
        .environment(models.fileOps)
        .environment(models.savedSearches)
        .environment(models.navigation)
        .environment(models.index)
        .modifier(RenamePrompt(fileOps: models.fileOps))
        .modifier(ClashPrompt(queue: models.transfers))
        .task {
            models.index.start()
            models.health.start()
            models.tidy.start()
        }
        .onAppear { models.activity.undoManager = undoManager }
        .onChange(of: undoManager) { models.activity.undoManager = undoManager }
        .onChange(of: navigation.screen) {
            navigation.query = ""
            models.selection.clear()
            if let item = navigation.selectOnArrival {
                navigation.selectOnArrival = nil
                // Next turn: clearing the search clears the selection after this.
                Task { @MainActor in models.selection.select(item) }
            }
        }
        .onChange(of: navigation.query) { models.selection.clear() }
        .onChange(of: models.index.items) { _, items in
            models.duplicates.scan(items)
            models.textScanner.scan(items)
        }
    }

    /// The Inspector only makes sense beside a list of files.
    private var inspectorShown: Binding<Bool> {
        let selection = models.selection
        let showsFiles = !models.navigation.query.isEmpty || models.navigation.screen.map(Self.showsFiles) ?? false
        return Binding(get: { selection.showsInspector && showsFiles }, set: { selection.showsInspector = $0 })
    }

    private static func showsFiles(_ screen: Screen) -> Bool {
        switch screen {
        case .home, .health, .downloadedFrom, .cleanUp, .projects, .caches, .duplicates, .activity, .tidyUp, .smartClean: false
        default: true
        }
    }

    /// Selected files: from the Library, or read from disk for files it
    /// doesn't list (loose files in a Location or Workspace folder).
    private var selectedItems: [FileItem] {
        let selected = models.selection.selected
        guard !selected.isEmpty else { return [] }
        let known = models.index.items.filter { selected.contains($0.url) }
        let knownURLs = Set(known.map(\.url))
        let loose = selected.filter { !knownURLs.contains($0) && !Self.isFolder($0) }
        return known + FolderListing.items(at: Array(loose))
    }

    private var selectedFolders: [URL] {
        models.selection.selected.filter(Self.isFolder).sorted { $0.path < $1.path }
    }

    private static func isFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    @ViewBuilder private var content: some View {
        let navigation = models.navigation
        let open: (Screen) -> Void = { navigation.screen = $0 }
        if !navigation.query.trimmingCharacters(in: .whitespaces).isEmpty {
            SearchResultsView(text: Bindable(navigation).query, index: models.index)
        } else {
            switch navigation.screen ?? .home {
            case .home:
                DashboardView(models: models, open: open)
            case .downloadedFrom:
                SourcesView(sources: models.index.stats.sources, open: open)
            case .cleanUp:
                CleanupOverviewView(projects: models.projects, caches: models.caches, open: open)
            case .projects:
                DevCleanView(model: models.projects)
            case .caches:
                CachesView(model: models.caches)
            case .duplicates:
                DuplicatesView(model: models.duplicates)
            case .cleanupList(let list):
                CleanupListView(list: list, items: list.items(in: models.index.stats),
                                isLoading: models.index.isLoading)
                    .id(list)
            case .location(let location):
                LocationView(location: location, library: models.index.items(for: .location(location)),
                             isLoading: models.index.isLoading)
                    .id(location)
            case .activity:
                ActivityView(activity: models.activity)
            case .dualPane:
                DualPaneView(model: models.dualPane)
            case .folder(let url):
                FolderView(folder: url, library: models.index.items(for: .folder(url)),
                           isLoading: models.index.isLoading)
                    .id(url)
            case .savedSearch(let id):
                if let search = models.savedSearches.search(id) {
                    SavedSearchView(search: search, index: models.index).id(id)
                } else {
                    ContentUnavailableView("Search deleted", systemImage: "magnifyingglass")
                }
            case .health:
                HealthView(health: models.health)
            case .tidyUp:
                TidyView(tidy: models.tidy)
            case .smartClean:
                SmartCleanView(plan: models.smartClean, isLoading: models.index.isLoading)
            case .workspace(let id):
                if let workspace = models.workspaces.workspace(id) {
                    WorkspaceView(workspace: workspace, model: models.workspaces,
                                  library: models.index.items, isLoading: models.index.isLoading)
                } else {
                    ContentUnavailableView("Workspace deleted", systemImage: "square.stack.3d.up.slash")
                }
            case let destination:
                FileGridView(title: destination.title, symbol: destination.symbol,
                             items: models.index.items(for: destination), isLoading: models.index.isLoading)
                    .id(destination)
            }
        }
    }
}

extension Screen {
    /// The Downloads location, or Recents if it can't be found.
    static var downloads: Screen {
        locations.first { if case .location(let location) = $0 { location.name == "Downloads" } else { false } }
            ?? .recents
    }
}

/// macOS 26 drew an opaque title bar over the sidebar, so a scrolled list
/// ended in a gray band with a hard line. A clear title bar lets the list
/// fade under the window buttons, as in Finder.
private struct ClearTitleBar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            content
        }
    }
}
