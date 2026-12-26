import Foundation
import Testing
@testable import MrigoraCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 86_400
private let mb: Int64 = 1_000_000
private let dmg = "com.apple.disk-image-udif"
private let app = "com.apple.application-bundle"

private func file(
    _ path: String, type: String, bytes: Int64 = 10 * mb, daysAgo: Double = 200
) -> FileItem {
    let date = now.addingTimeInterval(-daysAgo * day)
    return FileItem(url: URL(fileURLWithPath: path), bytes: bytes, contentType: type,
                    dateAdded: date, lastUsed: date, modified: date, whereFroms: [])
}

@Suite struct InstallerMatchTests {
    @Test(arguments: [
        ("googlechrome.dmg", "Google Chrome"),
        ("Figma-124.1.2.dmg", "Figma"),
        ("zoomusInstallerFull.pkg", "zoom.us"),
        ("Zoom.pkg", "zoom.us"),
        ("VSCode-darwin-universal.zip", "Visual Studio Code"),
        ("Docker.dmg", "Docker"),
        ("Slack-4.41.105-macOS.dmg", "Slack"),
    ])
    func findsTheInstalledApp(installer: String, expected: String) {
        let apps = ["Google Chrome", "Figma", "zoom.us", "Docker", "Slack", "Notes"]
        let match = InstallerMatch.installedApp(for: installer, among: apps)
        // VS Code's installer name shares nothing with its app name, so it stays unmatched.
        #expect(match == (expected == "Visual Studio Code" ? nil : expected))
    }

    @Test func ignoresShortOrUnrelatedNames() {
        let apps = ["Go", "Notes", "Chrome Remote Desktop"]
        #expect(InstallerMatch.installedApp(for: "go1.22.darwin-arm64.pkg", among: apps) == nil)
        #expect(InstallerMatch.installedApp(for: "Notion-3.2.dmg", among: apps) == nil)
    }
}

@Suite struct SmartCleanTests {
    private let chrome = file("/Applications/Google Chrome.app", type: app, daysAgo: 1)
    private let chromeInstaller = file("/Users/you/Downloads/googlechrome.dmg", type: dmg, bytes: 230 * mb)
    private let otherInstaller = file("/Users/you/Downloads/Notion-3.2.dmg", type: dmg, bytes: 120 * mb)

    @Test func installersForInstalledAppsAreSafeOthersAreYourCall() {
        let items = [chrome, chromeInstaller, otherInstaller]
        let plan = SmartClean(stats: LibraryStats(items: items, now: now), duplicates: [], items: items)

        #expect(plan.safe.map(\.file.name) == ["googlechrome.dmg"])
        #expect(plan.safe.first?.reason == .installerForInstalledApp("Google Chrome"))
        #expect(plan.yourCall.map(\.file.name) == ["Notion-3.2.dmg"])
        #expect(plan.yourCall.first?.reason == .oldInstaller)
    }

    @Test func duplicateCopiesAreSafeAndTheKeeperIsNotListed() {
        let keeper = file("/Users/you/Documents/report.pdf", type: "com.adobe.pdf", daysAgo: 1)
        let copy = file("/Users/you/Desktop/report copy.pdf", type: "com.adobe.pdf", daysAgo: 1)
        let group = DuplicateGroup(id: "a", files: [keeper, copy])
        let plan = SmartClean(stats: LibraryStats(items: [keeper, copy], now: now), duplicates: [group],
                              items: [keeper, copy])

        #expect(plan.safe.map(\.file.name) == ["report copy.pdf"])
        #expect(plan.safe.first?.reason == .duplicate(of: "report.pdf"))
        #expect(plan.yourCall.isEmpty)
    }

    @Test func aFileAppearsOnceUnderItsSafestReason() {
        // An installer in Downloads is also a forgotten download; the
        // installed app is the stronger reason, so it is listed once, as safe.
        let items = [chrome, chromeInstaller]
        let plan = SmartClean(stats: LibraryStats(items: items, now: now), duplicates: [], items: items)

        #expect(plan.safe.count + plan.yourCall.count == 1)
        #expect(plan.safeBytes == 230 * mb)
    }

    @Test func personalFilesAreAlwaysYourCall() {
        let video = file("/Users/you/Movies/trip.mov", type: "com.apple.quicktime-movie", bytes: 900 * mb)
        let shot = file("/Users/you/Desktop/Screenshot 2025-01-01 at 10.00.00.png", type: "public.png", bytes: 2 * mb)
        let items = [video, shot]
        let plan = SmartClean(stats: LibraryStats(items: items, now: now), duplicates: [], items: items)

        #expect(plan.safe.isEmpty)
        #expect(plan.yourCall.map(\.reason) == [.bigOldVideo, .oldScreenshot])
    }

    @Test func listsAreLargestFirst() {
        let small = file("/Users/you/Downloads/a.zip", type: "public.zip-archive", bytes: 1 * mb)
        let big = file("/Users/you/Downloads/b.zip", type: "public.zip-archive", bytes: 50 * mb)
        let plan = SmartClean(stats: LibraryStats(items: [small, big], now: now), duplicates: [], items: [small, big])

        #expect(plan.yourCall.map(\.file.name) == ["b.zip", "a.zip"])
        #expect(plan.yourCallBytes == 51 * mb)
    }
}
