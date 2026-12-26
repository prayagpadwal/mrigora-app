import AppKit
import MrigoraCore
import SwiftUI

/// Renders the README's demo clips, or the demo video's scenes, as still images
/// plus a timeline and exits:
///
///     Mrigora --clips <output-folder>
///     Mrigora --tour <output-folder>
///
/// Each step changes the real views, showing the same made-up files as
/// `Snapshots`. `scripts/demo` adds the pointer and motion.
@MainActor
enum DemoClips {
    /// One step: what changes, and how it plays. Points are in the window, from its top left.
    private struct Beat {
        var hold: Double
        var pointer: CGPoint
        /// Clicks at the end of the beat, just before the next one shows.
        var clicks = 0
        var zoom = 1.0
        var focus = CGPoint(x: 640, y: 436)
        /// Switches the app to light or dark from this beat on.
        var appearance: NSAppearance.Name?
        var change: (AppModels) -> Void = { _ in }
    }

    private static let sidebarWidth: CGFloat = 230

    private struct Frame: Encodable {
        let image: String
        let hold: Double
        let pointer: [Double]
        let clicks: Int
        let zoom: Double
        let focus: [Double]
    }

    static func renderIfRequested(arguments: [String] = CommandLine.arguments) {
        let sets = ["--clips": [("search", search()), ("browse", browse()), ("make-space", makeSpace())],
                    "--tour": [("search", search(pace: 1.3)), ("browse", browse(pace: 1.15)), ("workspace", workspace),
                               ("make-space", makeSpace(pace: 1.1)), ("dark", dark)]]
        guard let flag = arguments.firstIndex(where: { sets[$0] != nil }), let clips = sets[arguments[flag]],
              arguments.indices.contains(flag + 1) else { return }
        let output = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        do {
            _ = NSApplication.shared
            for (name, beats) in clips {
                try render(beats, to: output.appendingPathComponent(name, isDirectory: true))
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Clips failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func render(_ beats: [Beat], to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let models = AppModels(persistsPreferences: false)
        try Fixtures.load(models)
        let stage = SnapshotStage(view: RootView(models: models, initialScreen: .home), appearance: .aqua)
        stage.settle(turns: 15)
        let frames = try beats.enumerated().map { index, beat in
            // Sliding panels only finish opening while the screen is unlocked.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { beat.change(models) }
            if let appearance = beat.appearance { stage.setAppearance(appearance) }
            // Typing only needs a moment; a new screen also loads thumbnails.
            stage.settle(turns: beat.hold < 0.2 ? 4 : 12)
            stage.holdSidebar(at: sidebarWidth)
            let image = String(format: "%03d.png", index)
            try stage.png().write(to: folder.appendingPathComponent(image))
            return Frame(image: image, hold: beat.hold, pointer: [beat.pointer.x, beat.pointer.y],
                         clicks: beat.clicks, zoom: beat.zoom, focus: [beat.focus.x, beat.focus.y])
        }
        try JSONEncoder().encode(frames).write(to: folder.appendingPathComponent("timeline.json"))
    }

    // MARK: - The clips

    private static let searchField = CGPoint(x: 400, y: 84)

    /// `pace` above 1 holds each beat longer, for the video.
    private static func search(pace: Double = 1) -> [Beat] {
        let phrase = "pdfs from gmail this month"
        let focus = CGPoint(x: 560, y: 200)
        let typing = phrase.indices.map { end in
            Beat(hold: 0.07 * pace, pointer: searchField, zoom: 1.45, focus: focus) {
                $0.navigation.query = String(phrase[...end])
            }
        }
        return [Beat(hold: 1.0 * pace, pointer: searchField, clicks: 1),
                Beat(hold: 0.6 * pace, pointer: searchField, zoom: 1.45, focus: focus)]
            + typing
            + [Beat(hold: 1.8 * pace, pointer: CGPoint(x: 613, y: 222), clicks: 1, zoom: 1.45, focus: focus),
               Beat(hold: 2.4, pointer: CGPoint(x: 620, y: 520)) { $0.navigation.query = "pdfs this month" }]
    }

    private static func browse(pace: Double = 1) -> [Beat] {
        [Beat(hold: 1.2 * pace, pointer: CGPoint(x: 70, y: 207), clicks: 1),
         Beat(hold: 1.3 * pace, pointer: CGPoint(x: 628, y: 275), clicks: 1) { $0.navigation.screen = .category(.images) },
         Beat(hold: 1.2 * pace, pointer: CGPoint(x: 1243, y: 80), clicks: 1) { models in
             if let item = models.index.items.first(where: { $0.name == "Mountains.png" }) {
                 models.selection.select(item.url)
             }
         },
         Beat(hold: 2.2, pointer: CGPoint(x: 893, y: 80), clicks: 1) { $0.selection.showsInspector = true },
         Beat(hold: 2.2, pointer: CGPoint(x: 700, y: 430)) { $0.selection.viewMode = .list }]
    }

    private static func makeSpace(pace: Double = 1) -> [Beat] {
        [Beat(hold: 1.6 * pace, pointer: CGPoint(x: 881, y: 815), clicks: 2),
         Beat(hold: 2.0 * pace, pointer: CGPoint(x: 629, y: 470), clicks: 2) { $0.navigation.screen = .cleanUp }]
            + [Beat(hold: 1.0, pointer: CGPoint(x: 330, y: 232), clicks: 1) { $0.navigation.screen = .projects }]
            + (1...4).map { count in
                Beat(hold: count == 4 ? 2.6 : 0.6,
                     pointer: count == 4 ? CGPoint(x: 1185, y: 846) : CGPoint(x: 330, y: 232 + 24 * Double(count)),
                     clicks: count == 4 ? 0 : 1) { models in
                    models.projects.selection = Set(models.projects.projects.prefix(count).map(\.id))
                }
            }
    }

    private static var workspace: [Beat] {
        [Beat(hold: 1.8, pointer: CGPoint(x: 94, y: 809), clicks: 1),
         Beat(hold: 2.6, pointer: CGPoint(x: 375, y: 450), clicks: 1) {
             $0.navigation.screen = .workspace(Fixtures.workspaceID)
         },
         Beat(hold: 2.4, pointer: CGPoint(x: 640, y: 640)) { models in
             if let item = models.index.items.first(where: { $0.name == "Pitch deck.pdf" }) {
                 models.selection.select(item.url)
             }
         }]
    }

    private static var dark: [Beat] {
        [Beat(hold: 1.2, pointer: CGPoint(x: 700, y: 480)),
         Beat(hold: 2.6, pointer: CGPoint(x: 70, y: 207), clicks: 1, appearance: .darkAqua),
         Beat(hold: 3.0, pointer: CGPoint(x: 760, y: 700)) { $0.navigation.screen = .category(.images) }]
    }
}
