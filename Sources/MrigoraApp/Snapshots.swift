import AppKit
import MrigoraCore
import SwiftUI

/// Renders each screen with sample data to PNG files and exits:
///
///     Mrigora --snapshots <output-folder>
///
/// Views are drawn in an offscreen window with `cacheDisplay`, so this
/// needs no Screen Recording permission and touches no real files.
@MainActor
enum Snapshots {
    static let size = NSSize(width: 1280, height: 820)
    private static let snapshotScreens: [Screen] = [
        .home, .recents, .category(.images), .category(.documents), .largeFiles,
        .smartClean, .duplicates, .downloadedFrom, .cleanUp, .projects, .caches,
        .workspace(Fixtures.workspaceID),
    ]

    static func renderIfRequested(arguments: [String] = CommandLine.arguments) {
        guard let flag = arguments.firstIndex(of: "--snapshots") else { return }
        let output = arguments.indices.contains(flag + 1)
            ? URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
            : FileManager.default.temporaryDirectory.appendingPathComponent("mrigora-snapshots")

        do {
            try render(to: output)
            print("Snapshots written to \(output.path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Snapshot failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func render(to output: URL) throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            let shots: [(String, Screen, String)] = snapshotScreens.map { ($0.slug, $0, "") }
                + [("search", .home, "pdfs from gmail this month"), ("search-terms", .home, "screenshot logo"),
                   ("inspector", .recents, ""), ("list", .recents, "")]
            for (name, screen, query) in shots {
                let models = AppModels(persistsPreferences: false)
                try Fixtures.load(models)
                if name == "list" { models.selection.viewMode = .list }
                if name == "inspector" || name == "list",
                   let first = models.index.items.first(where: { $0.whereFroms.count > 1 }) {
                    models.selection.select(first.url)
                    models.selection.showsInspector = name == "inspector"
                }
                let view = RootView(models: models, initialScreen: screen, initialQuery: query)
                let url = output.appendingPathComponent("\(name)-\(suffix).png")
                try png(of: view, appearance: appearance).write(to: url)
            }
            for style in MenuBarStyle.allCases {
                let models = AppModels(persistsPreferences: false)
                try Fixtures.load(models)
                models.health.sample()
                let downloads = Array(models.index.items.filter { $0.category == .images || $0.category == .documents }
                    .prefix(MenuBarContent.detailedDownloadCount))
                let view = MenuBarContent(models: models, styleOverride: style, downloadsOverride: downloads)
                    .environment(models.activity).environment(models.selection)
                let url = output.appendingPathComponent("menu-bar-\(style.rawValue)-\(suffix).png")
                try png(of: view, appearance: appearance, size: style == .minimal ? NSSize(width: 320, height: 250) : NSSize(width: 640, height: 470))
                    .write(to: url)
            }
        }
    }

    static func png(of view: some View, appearance: NSAppearance.Name, size: NSSize = size) throws -> Data {
        let stage = SnapshotStage(view: view, appearance: appearance, size: size)
        // Give SwiftUI run-loop turns to lay out, draw and load thumbnails.
        stage.settle(turns: 15)
        return try stage.png()
    }

    enum SnapshotError: Error {
        case noBitmap, noPNG
    }
}

/// An offscreen window that draws a view to PNG, as often as needed.
@MainActor
struct SnapshotStage {
    private let window: NSWindow
    private let host: NSView

    init(view: some View, appearance: NSAppearance.Name, size: NSSize = Snapshots.size) {
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        // An offscreen window paints no background, so supply the real one.
        host = NSHostingView(rootView: view
            .environment(\.controlActiveState, .key)
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor)))
        window.contentView = host
    }

    func setAppearance(_ name: NSAppearance.Name) {
        window.appearance = NSAppearance(named: name)
    }

    func settle(turns: Int) {
        for _ in 0..<turns {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// Puts the sidebar back to `width`; offscreen, a table can push it across the window.
    func holdSidebar(at width: CGFloat) {
        guard let split = Self.splitView(in: host), let sidebar = split.arrangedSubviews.first,
              abs(sidebar.frame.width - width) > 1 else { return }
        split.setPosition(width, ofDividerAt: 0)
        settle(turns: 5)
    }

    private static func splitView(in view: NSView) -> NSSplitView? {
        (view as? NSSplitView) ?? view.subviews.lazy.compactMap(splitView).first
    }

    func png() throws -> Data {
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw Snapshots.SnapshotError.noBitmap
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw Snapshots.SnapshotError.noPNG
        }
        return data
    }
}

/// Believable sample data for snapshots and demo clips.
enum Fixtures {
    static let workspaceID = UUID(uuidString: "6F1D3C2A-0000-4000-8000-000000000001")!
    private static let day: TimeInterval = 86_400
    private static let gb: Int64 = 1_000_000_000
    private static let mb: Int64 = 1_000_000

    @MainActor
    static func load(_ models: AppModels) throws {
        loadCleanUp(projects: models.projects, caches: models.caches)
        let items = try SampleFiles.make()
        models.index.load(items: items)
        let exact = DuplicateFinder.groups(in: items)
        models.duplicates.load(groups: exact, similar: SimilarPhotos.groups(in: items, excluding: exact))
        let places = items.filter { $0.category == .documents }.prefix(2).map(\.url)
            + items.filter { $0.category == .images }.prefix(1).map { $0.url.deletingLastPathComponent() }
        models.workspaces.load(WorkspaceList(workspaces: [
            Workspace(id: workspaceID, name: "Product Launch").adding(Array(places)),
            Workspace(name: "Taxes 2026"),
        ]))
    }

    @MainActor
    private static func loadCleanUp(projects: DevCleanModel, caches: CachesModel) {
        let root = URL(fileURLWithPath: "/Users/you/Developer", isDirectory: true)
        let rows: [(String, ProjectKind, Double, [(String, Int64)])] = [
            ("old-landing-page", .node, 240, [("node_modules", 2 * gb + 300 * mb), (".next", 410 * mb)]),
            ("hackathon-2025", .node, 380, [("node_modules", 1 * gb + 800 * mb)]),
            ("rust-cli", .rust, 150, [("target", 3 * gb + 100 * mb)]),
            ("ml-notebooks", .python, 120, [(".venv", 2 * gb + 600 * mb)]),
            ("mrigora-site", .node, 2, [("node_modules", 640 * mb)]),
            ("ios-app", .xcode, 5, [("build", 900 * mb)]),
        ]
        let fixtureProjects = rows.map { name, kind, daysAgo, junk in
            let url = root.appendingPathComponent(name, isDirectory: true)
            return DevProject(
                url: url, kind: kind, lastModified: Date().addingTimeInterval(-daysAgo * day),
                junk: junk.map { JunkItem(url: url.appendingPathComponent($0.0), bytes: $0.1) })
        }
        projects.load(projects: fixtureProjects.sorted { $0.reclaimableBytes > $1.reclaimableBytes },
                      roots: [root])

        let sizes: [String: Int64] = [
            "xcode-derived-data": 14 * gb, "xcode-device-support": 6 * gb, "xcode-archives": 4 * gb,
            "simulator-devices": 9 * gb, "npm": 3 * gb, "homebrew": 2 * gb, "pip": 700 * mb,
            "gradle": 1 * gb + 200 * mb,
        ]
        let home = URL(fileURLWithPath: "/Users/you", isDirectory: true)
        let entries = CacheLocation.catalog.compactMap { location in
            sizes[location.id].map { CacheEntry(location: location, url: location.url(home: home), bytes: $0) }
        }
        caches.load(entries: entries.sorted { $0.bytes > $1.bytes })
    }
}
