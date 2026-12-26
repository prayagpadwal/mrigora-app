import Foundation
import Testing
@testable import MrigoraCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 86_400
private let mb: Int64 = 1_000_000

private func file(
    _ path: String, type: String, bytes: Int64 = 10 * mb,
    addedDaysAgo: Double? = nil, openedDaysAgo: Double? = nil, modifiedDaysAgo: Double? = nil
) -> FileItem {
    let ago = { (days: Double?) in days.map { now.addingTimeInterval(-$0 * day) } }
    return FileItem(url: URL(fileURLWithPath: path), bytes: bytes, contentType: type,
                    dateAdded: ago(addedDaysAgo), lastUsed: ago(openedDaysAgo),
                    modified: ago(modifiedDaysAgo), whereFroms: [])
}

@Suite struct OldInstallerTests {
    @Test func findsDiskImagesAndPackagesOlderThanAWeek() {
        let old = file("/Users/you/Downloads/Zoom.pkg", type: "com.apple.installer-package-archive", addedDaysAgo: 30)
        let dmg = file("/Users/you/Downloads/Figma.dmg", type: "com.apple.disk-image-udif", addedDaysAgo: 8)
        let fresh = file("/Users/you/Downloads/New.dmg", type: "com.apple.disk-image-udif", addedDaysAgo: 2)
        let zip = file("/Users/you/Downloads/old.zip", type: "public.zip-archive", addedDaysAgo: 90)

        let stats = LibraryStats(items: [old, dmg, fresh, zip], now: now)

        #expect(Set(stats.oldInstallers.map(\.name)) == ["Zoom.pkg", "Figma.dmg"])
    }
}

@Suite struct BigOldVideoTests {
    @Test func findsLargeVideosNotOpenedForSixMonths() {
        let big = file("/v/trip.mov", type: "com.apple.quicktime-movie", bytes: 900 * mb, openedDaysAgo: 400)
        let recent = file("/v/demo.mov", type: "com.apple.quicktime-movie", bytes: 900 * mb, openedDaysAgo: 10)
        let small = file("/v/clip.mp4", type: "public.mpeg-4", bytes: 50 * mb, openedDaysAgo: 400)
        let neverOpened = file("/v/raw.mp4", type: "public.mpeg-4", bytes: 2_000 * mb, modifiedDaysAgo: 300)

        let stats = LibraryStats(items: [big, recent, small, neverOpened], now: now)

        #expect(stats.bigOldVideos.map(\.name) == ["raw.mp4", "trip.mov"])
    }
}

@Suite struct UnusedAppTests {
    @Test func findsAppsInApplicationsNotOpenedForThreeMonths() {
        let app = "com.apple.application-bundle"
        let unused = file("/Applications/Old Game.app", type: app, openedDaysAgo: 200)
        let used = file("/Applications/Chrome.app", type: app, openedDaysAgo: 1)
        let neverOpenedButNew = file("/Applications/Fresh.app", type: app, addedDaysAgo: 5)
        let neverOpenedOld = file("/Applications/Trial.app", type: app, addedDaysAgo: 300)
        let elsewhere = file("/Users/you/Downloads/Tool.app", type: app, openedDaysAgo: 300)

        let stats = LibraryStats(items: [unused, used, neverOpenedButNew, neverOpenedOld, elsewhere], now: now)

        #expect(Set(stats.unusedApps.map(\.name)) == ["Old Game.app", "Trial.app"])
    }
}

@Suite struct ReclaimableTotalTests {
    @Test func countsAFileOnceEvenWhenItIsInSeveralLists() {
        // An old installer sitting in Downloads is also a forgotten download.
        let installer = file("/Users/you/Downloads/Zoom.pkg", type: "com.apple.installer-package-archive",
                             bytes: 50 * mb, addedDaysAgo: 100, modifiedDaysAgo: 100)
        let copy = file("/Users/you/Documents/a copy.pdf", type: "com.adobe.pdf", bytes: 3 * mb, modifiedDaysAgo: 1)
        let stats = LibraryStats(items: [installer, copy], now: now)

        #expect(stats.forgottenDownloads.count == 1 && stats.oldInstallers.count == 1)
        #expect(stats.reclaimableBytes(including: [copy, installer]) == 53 * mb)
    }
}
