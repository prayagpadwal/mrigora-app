import Foundation
import Testing
@testable import MrigoraCore

@Suite struct AutoCleanTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ path: String, type: String, addedDaysAgo: Double) -> FileItem {
        FileItem(url: URL(fileURLWithPath: path), bytes: 1_000, contentType: type,
                 dateAdded: now.addingTimeInterval(-addedDaysAgo * 86_400), lastUsed: nil, modified: nil, whereFroms: [])
    }

    @Test func picksOnlyOldInstallersForAppsAlreadyInstalled() {
        let items = [
            item("/Applications/Figma.app", type: "com.apple.application-bundle", addedDaysAgo: 100),
            item("/Users/me/Downloads/Figma-124.1.dmg", type: "com.apple.disk-image-udif", addedDaysAgo: 30),
            item("/Users/me/Downloads/SomethingNew.dmg", type: "com.apple.disk-image-udif", addedDaysAgo: 30),
            item("/Users/me/Downloads/Figma-125.0.dmg", type: "com.apple.disk-image-udif", addedDaysAgo: 2),
        ]
        let stats = LibraryStats(items: items, now: now)

        let picked = AutoClean.installersForInstalledApps(stats: stats, items: items)

        #expect(picked.map(\.lastPathComponent) == ["Figma-124.1.dmg"])
    }

    @Test func nothingToPickWhenNoAppMatches() {
        let items = [item("/Users/me/Downloads/Mystery.pkg", type: "com.apple.installer-package-archive", addedDaysAgo: 30)]
        #expect(AutoClean.installersForInstalledApps(stats: LibraryStats(items: items, now: now), items: items).isEmpty)
    }
}
