import Foundation
import UniformTypeIdentifiers

/// Names macOS and popular tools give screenshots and screen recordings.
public enum ScreenshotName {
    private static let prefixes = ["Screenshot ", "Screen Shot ", "CleanShot ", "Screen Recording "]

    public static func matches(_ name: String) -> Bool {
        prefixes.contains { name.hasPrefix($0) }
    }
}

/// Where each loose file in a folder would go to tidy it: a folder for
/// each kind. Folders, apps, aliases, links and hidden files stay put.
public struct TidyPlan: Sendable, Equatable {
    public let moves: [FileMove]

    public init(moves: [FileMove]) {
        self.moves = moves
    }

    /// "Images": 4, "Documents": 6…
    public var countsByFolder: [String: Int] {
        Dictionary(grouping: moves, by: { $0.to.deletingLastPathComponent().lastPathComponent }).mapValues(\.count)
    }

    public static func desktop(_ folder: URL) -> TidyPlan {
        var taken = Set<String>()
        let moves = looseFiles(in: folder).compactMap { file -> FileMove? in
            guard let kind = kindFolder(for: file) else { return nil }
            let destination = folder.appendingPathComponent(kind, isDirectory: true)
            return FileMove(from: file, to: freeName(for: file.lastPathComponent, in: destination, taken: &taken))
        }
        return TidyPlan(moves: moves)
    }

    /// Regular files directly inside `folder`, not following links.
    static func looseFiles(in folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey, .isPackageKey]
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return contents.filter { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return false }
            return values.isRegularFile == true && values.isSymbolicLink != true && values.isAliasFile != true
                && values.isPackage != true
        }
        // Rebuild each URL from `folder`: the listing can resolve symlinks
        // (/var → /private/var), and moves must name the paths the user sees.
        .map { folder.appendingPathComponent($0.lastPathComponent) }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func kindFolder(for file: URL) -> String? {
        if ScreenshotName.matches(file.lastPathComponent) { return "Screenshots" }
        guard let type = UTType(filenameExtension: file.pathExtension),
              let category = FileCategory(type: type), category != .apps else { return nil }
        return category.title
    }

    /// `name` in `folder`, or "name 2", "name 3"… if that's taken on disk or by an earlier move.
    static func freeName(for name: String, in folder: URL, taken: inout Set<String>) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var number = 2
        while taken.contains(candidate.path) || FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            candidate = folder.appendingPathComponent(numbered)
            number += 1
        }
        taken.insert(candidate.path)
        return candidate
    }
}

/// Files screenshots into a folder for their month, such as
/// Screenshots/2026-11, once they're a couple of minutes old (so a new one
/// can still be dragged from where it landed).
public enum ScreenshotRule {
    public static let minimumAge: TimeInterval = 120

    /// Where macOS saves screenshots: the screencapture "location" setting, or the Desktop.
    public static func folder(setting: String?, home: URL) -> URL {
        guard let setting, !setting.isEmpty else { return home.appendingPathComponent("Desktop", isDirectory: true) }
        if setting.hasPrefix("~") {
            return home.appendingPathComponent(String(setting.dropFirst()).trimmingCharacters(in: ["/"]),
                                               isDirectory: true)
        }
        return URL(fileURLWithPath: setting, isDirectory: true)
    }

    public static func moves(in folder: URL, now: Date = Date(), calendar: Calendar = .current) -> [FileMove] {
        var taken = Set<String>()
        return TidyPlan.looseFiles(in: folder).compactMap { file -> FileMove? in
            guard ScreenshotName.matches(file.lastPathComponent),
                  let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate,
                  now.timeIntervalSince(created) >= minimumAge else { return nil }
            let month = calendar.dateComponents([.year, .month], from: created)
            let name = String(format: "%04d-%02d", month.year ?? 0, month.month ?? 0)
            let destination = folder.appendingPathComponent("Screenshots", isDirectory: true)
                .appendingPathComponent(name, isDirectory: true)
            return FileMove(from: file, to: TidyPlan.freeName(for: file.lastPathComponent, in: destination, taken: &taken))
        }
    }
}

/// Once a day, from a set hour, for reminders such as old installers.
public enum DailyReminder {
    public static let hour = 10

    public static func isDue(lastShown: Date?, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard calendar.component(.hour, from: now) >= hour else { return false }
        guard let lastShown else { return true }
        return !calendar.isDate(lastShown, inSameDayAs: now)
    }
}
