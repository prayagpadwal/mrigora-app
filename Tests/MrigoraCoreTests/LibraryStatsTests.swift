import Foundation
import Testing
@testable import MrigoraCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 86_400

private func file(
    _ path: String, type: String? = "public.png", bytes: Int64 = 100,
    daysAgo: Double = 1, from: [String] = []
) -> FileItem {
    FileItem(url: URL(fileURLWithPath: path), bytes: bytes, contentType: type,
             dateAdded: now.addingTimeInterval(-daysAgo * day), lastUsed: nil, modified: nil,
             whereFroms: from)
}

@Suite struct DownloadSourceTests {
    @Test(arguments: [
        (["https://mail-attachment.googleusercontent.com/x", "https://mail.google.com/mail/u/0"], "Gmail"),
        (["https://drive.usercontent.google.com/download?id=1"], "Google Drive"),
        (["https://files.oaiusercontent.com/file-abc"], "ChatGPT"),
        (["https://files.slack.com/files-pri/T1/report.pdf"], "Slack"),
        (["https://pbs.twimg.com/media/a.jpg", "https://x.com/someone"], "X"),
        (["https://objects.githubusercontent.com/a", "https://github.com/org/repo"], "GitHub"),
    ])
    func recognisesKnownServices(urls: [String], expected: String) {
        #expect(DownloadSource(whereFroms: urls)?.name == expected)
    }

    @Test func fallsBackToTheWebsiteYouWereOn() {
        let source = DownloadSource(whereFroms: ["https://cdn.example.net/f.zip", "https://www.gofullpage.com/"])
        #expect(source?.name == "gofullpage.com")
    }

    @Test func returnsNilWithoutWebAddresses() {
        #expect(DownloadSource(whereFroms: []) == nil)
        #expect(DownloadSource(whereFroms: ["not a url", "file:///Users/you/a"]) == nil)
    }
}

@Suite struct SmartCollectionTests {
    @Test func spotsScreenshotsByName() {
        #expect(file("/Users/you/Desktop/Screenshot 2026-10-01 at 10.00.png").isScreenshot)
        #expect(file("/Users/you/Desktop/CleanShot 2026-10-01.png").isScreenshot)
        #expect(!file("/Users/you/Desktop/Screenshot notes.txt", type: "public.plain-text").isScreenshot)
        #expect(!file("/Users/you/Desktop/beach.png").isScreenshot)
    }

    @Test func largeFilesStartAtTheThreshold() {
        #expect(file("/a", bytes: FileItem.largeFileThreshold).isLarge)
        #expect(!file("/a", bytes: FileItem.largeFileThreshold - 1).isLarge)
    }

    @Test func forgottenDownloadsAreOldFilesInDownloads() {
        #expect(file("/Users/you/Downloads/old.zip", daysAgo: 120).isForgottenDownload(now: now))
        #expect(!file("/Users/you/Downloads/new.zip", daysAgo: 3).isForgottenDownload(now: now))
        #expect(!file("/Users/you/Desktop/old.zip", daysAgo: 120).isForgottenDownload(now: now))
    }
}

@Suite struct LibraryStatsTests {
    @Test func shareIsThePartOfTheLibraryAKindTakes() {
        let mixed = [file("/Users/you/a.png", bytes: 300), file("/Users/you/b.pdf", type: "com.adobe.pdf", bytes: 100)]
        let stats = LibraryStats(items: mixed)
        #expect(stats.share(ofBytes: stats.shelf(.images)?.bytes ?? 0) == 0.75)
        #expect(stats.share(ofBytes: stats.shelf(.music)?.bytes ?? 0) == 0)
        #expect(LibraryStats(items: []).share(ofBytes: 10) == 0)
    }

    private let items = [
        file("/Users/you/Pictures/a.png", bytes: 300, daysAgo: 1),
        file("/Users/you/Pictures/b.png", bytes: 200, daysAgo: 2),
        file("/Users/you/Movies/c.mov", type: "com.apple.quicktime-movie", bytes: 2_000_000_000, daysAgo: 400),
        file("/Users/you/Downloads/d.pdf", type: "com.adobe.pdf", bytes: 50, daysAgo: 100,
             from: ["https://mail.google.com/mail/u/0"]),
        file("/Users/you/Downloads/e.pdf", type: "com.adobe.pdf", bytes: 70, daysAgo: 5,
             from: ["https://mail.google.com/mail/u/0"]),
        file("/Users/you/Downloads/f.zip", type: "public.zip-archive", bytes: 10, daysAgo: 5,
             from: ["https://files.slack.com/x"]),
        file("/Users/you/Desktop/Screenshot 1.png", bytes: 40, daysAgo: 60),
    ]

    @Test func totalsEverything() {
        let stats = LibraryStats(items: items, now: now)
        #expect(stats.fileCount == 7)
        #expect(stats.totalBytes == 2_000_000_670)
    }

    @Test func summarisesEachShelfWithNewestPreviewsFirst() throws {
        let images = try #require(LibraryStats(items: items, now: now).shelf(.images))
        #expect(images.count == 3)
        #expect(images.bytes == 540)
        #expect(images.previews.map(\.name) == ["a.png", "b.png", "Screenshot 1.png"])
    }

    @Test func listsEveryShelfEvenWhenEmpty() {
        let stats = LibraryStats(items: [], now: now)
        #expect(stats.shelves.map(\.category) == FileCategory.allCases)
        #expect(stats.shelves.allSatisfy { $0.count == 0 })
    }

    @Test func groupsDownloadsBySourceMostFilesFirst() {
        let sources = LibraryStats(items: items, now: now).sources
        #expect(sources.map(\.source.name) == ["Gmail", "Slack"])
        #expect(sources.first?.count == 2)
        #expect(sources.first?.bytes == 120)
    }

    @Test func countsSmartCollections() {
        let stats = LibraryStats(items: items, now: now)
        #expect(stats.largeFiles.count == 1)
        #expect(stats.screenshots.count == 1)
        #expect(stats.oldScreenshots.count == 1)
        #expect(stats.forgottenDownloads.map(\.name) == ["d.pdf"])
    }
}
