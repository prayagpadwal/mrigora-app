import Foundation

/// What the optional automatic clean-up rule may move to the Trash on its
/// own. Only Smart Clean's safest kind qualifies: installers (over a week
/// old) for apps that are already installed.
public enum AutoClean {
    public static func installersForInstalledApps(stats: LibraryStats, items: [FileItem]) -> [URL] {
        let apps = InstallerMatch.installedAppNames(in: items)
        return stats.oldInstallers
            .filter { InstallerMatch.installedApp(for: $0.name, among: apps) != nil }
            .map(\.url)
    }
}
