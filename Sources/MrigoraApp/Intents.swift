import AppIntents
import AppKit
import MrigoraCore

/// Shortcuts and Siri actions. They read the Library Mrigora saved last
/// time, so they answer at once even before Spotlight has gathered files.

struct FindFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Files"
    static let description = IntentDescription(
        "Finds files with a plain-English search, such as “spreadsheets from slack this month” or “videos from june”.")

    @Parameter(title: "Search", requestValueDialog: "What should Mrigora look for?")
    var search: String

    static var parameterSummary: some ParameterSummary {
        Summary("Find files matching \(\.$search)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let found = QuickSearch.results(for: search, in: IntentLibrary.items(), text: { _ in nil })
        return .result(value: found.map { IntentFile(fileURL: $0.url) })
    }
}

struct LatestDownloadIntent: AppIntent {
    static let title: LocalizedStringResource = "Latest Download"
    static let description = IntentDescription("The newest file in your Downloads folder, including cloud copies.")

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile?> {
        let downloads = FolderLocation.standard().first { $0.name == "Downloads" }
        let latest = downloads.flatMap { QuickSearch.recentDownloads(in: IntentLibrary.items(), downloads: $0, limit: 1).first }
        return .result(value: latest.map { IntentFile(fileURL: $0.url) })
    }
}

struct SearchInMrigoraIntent: AppIntent {
    static let title: LocalizedStringResource = "Search in Mrigora"
    static let description = IntentDescription("Opens Mrigora with a search typed in.")
    static let openAppWhenRun = true

    @Parameter(title: "Search", requestValueDialog: "What should Mrigora look for?")
    var search: String

    static var parameterSummary: some ParameterSummary {
        Summary("Search Mrigora for \(\.$search)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.navigation?.query = search
        NSApp.activate(ignoringOtherApps: true)
        return .result()
    }
}

struct MrigoraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LatestDownloadIntent(),
                    phrases: ["Get my latest download with \(.applicationName)",
                              "Latest download in \(.applicationName)"],
                    shortTitle: "Latest Download", systemImageName: "arrow.down.circle")
        AppShortcut(intent: FindFilesIntent(),
                    phrases: ["Find files with \(.applicationName)"],
                    shortTitle: "Find Files", systemImageName: "magnifyingglass")
    }
}

/// The saved Library, read off the main thread.
enum IntentLibrary {
    static func items() -> [FileItem] {
        LibrarySnapshot.load(from: LibraryIndex.snapshotURL) ?? []
    }
}

/// Lets an action that opens the app type into its search field.
@MainActor
enum IntentBridge {
    static weak var navigation: Navigation?
}
