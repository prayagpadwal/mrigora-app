import Foundation
import Testing
@testable import MrigoraCore

@Suite struct CleanupSummaryTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: TimeInterval = 86_400

    private func project(_ name: String, bytes: Int64, daysAgo: Double?) -> DevProject {
        let url = URL(fileURLWithPath: "/code/\(name)", isDirectory: true)
        return DevProject(
            url: url, kind: .node,
            lastModified: daysAgo.map { Self.now.addingTimeInterval(-$0 * Self.day) },
            junk: [JunkItem(url: url.appendingPathComponent("node_modules"), bytes: bytes)])
    }

    private func cache(_ id: String, bytes: Int64) throws -> CacheEntry {
        let location = try #require(CacheLocation.catalog.first { $0.id == id })
        return CacheEntry(location: location, url: URL(fileURLWithPath: "/c/\(id)"), bytes: bytes)
    }

    @Test func splitsProjectsIntoStaleAndActive() {
        let summary = CleanupSummary(
            projects: [project("old", bytes: 500, daysAgo: 200), project("new", bytes: 100, daysAgo: 3)],
            caches: [], now: Self.now)

        #expect(summary.card(.staleProjects)?.bytes == 500)
        #expect(summary.card(.staleProjects)?.itemCount == 1)
        #expect(summary.card(.activeProjects)?.bytes == 100)
    }

    @Test func treatsProjectsWithUnknownDateAsActive() {
        let summary = CleanupSummary(
            projects: [project("mystery", bytes: 50, daysAgo: nil)], caches: [], now: Self.now)

        #expect(summary.card(.staleProjects) == nil)
        #expect(summary.card(.activeProjects)?.bytes == 50)
    }

    @Test func groupsCachesAndLeavesReviewOnlyOutOfTheTotal() throws {
        let summary = CleanupSummary(
            projects: [],
            caches: [
                try cache("xcode-derived-data", bytes: 1_000),
                try cache("xcode-archives", bytes: 9_000),
                try cache("npm", bytes: 200),
                try cache("homebrew", bytes: 300),
            ],
            now: Self.now)

        #expect(summary.card(.xcode)?.bytes == 1_000)
        #expect(summary.card(.xcode)?.itemCount == 1)
        #expect(summary.card(.packageManagers)?.bytes == 500)
        #expect(summary.card(.packageManagers)?.itemCount == 2)
        #expect(summary.reviewOnlyBytes == 9_000)
        #expect(summary.totalBytes == 1_500)
    }

    @Test func ordersCardsLargestFirstAndDropsEmptyOnes() throws {
        let summary = CleanupSummary(
            projects: [project("old", bytes: 10, daysAgo: 400)],
            caches: [try cache("pip", bytes: 900)],
            now: Self.now)

        #expect(summary.cards.map(\.kind) == [.packageManagers, .staleProjects])
    }

    @Test func emptyInputsGiveAnEmptySummary() {
        let summary = CleanupSummary(projects: [], caches: [], now: Self.now)

        #expect(summary.cards.isEmpty)
        #expect(summary.totalBytes == 0)
    }

    @Test func defaultRootsAreTheCodeFoldersThatExist() throws {
        let home = try Sandbox()
        try home.file("Developer/.keep")
        try home.file("code/.keep")
        try home.file("Documents/notes.txt")

        let names = ProjectRoots.existing(home: home.root).map(\.lastPathComponent)

        #expect(names == ["Developer", "code"])
    }
}
