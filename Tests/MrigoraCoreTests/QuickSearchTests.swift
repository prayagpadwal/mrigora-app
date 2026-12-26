import Foundation
import Testing
@testable import MrigoraCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func file(_ path: String, type: String = "com.adobe.pdf", daysAgo: Double = 1,
                  addedDaysAgo: Double? = nil) -> FileItem {
    FileItem(url: URL(fileURLWithPath: path), bytes: 1_000, contentType: type,
             dateAdded: addedDaysAgo.map { now.addingTimeInterval(-$0 * 86_400) }, lastUsed: nil,
             modified: now.addingTimeInterval(-daysAgo * 86_400), whereFroms: [])
}

@Suite struct QuickSearchTests {
    @Test func putsNamesStartingWithTheWordFirst() {
        let items = [file("/a/My Resume.pdf", daysAgo: 1), file("/a/Resume 2026.pdf", daysAgo: 30)]
        let results = QuickSearch.results(for: "resume", in: items, text: { _ in nil })

        #expect(results.map(\.name) == ["Resume 2026.pdf", "My Resume.pdf"])
    }

    @Test func ranksNameMatchesAboveTextInsideImages() {
        let screenshot = file("/a/Screenshot 1.png", type: "public.png", daysAgo: 0)
        let named = file("/a/invoice.pdf", daysAgo: 20)
        let results = QuickSearch.results(for: "invoice", in: [screenshot, named],
                                          text: { $0 == screenshot ? "Invoice 4821" : nil })

        #expect(results.map(\.name) == ["invoice.pdf", "Screenshot 1.png"])
    }

    @Test func understandsPlainEnglishLikeTheMainSearch() {
        let items = [file("/a/a.pdf"), file("/a/b.png", type: "public.png")]
        #expect(QuickSearch.results(for: "pdfs", in: items, text: { _ in nil }).map(\.name) == ["a.pdf"])
    }

    @Test func newerFilesWinWithinTheSameRank() {
        let items = [file("/a/old report.pdf", daysAgo: 90), file("/a/new report.pdf", daysAgo: 2)]
        #expect(QuickSearch.results(for: "report", in: items, text: { _ in nil }).first?.name == "new report.pdf")
    }

    @Test func showsAtMostAHandfulAndNothingForBlankText() {
        let items = (0..<30).map { file("/a/note \($0).pdf") }
        #expect(QuickSearch.results(for: "note", in: items, text: { _ in nil }).count == QuickSearch.limit)
        #expect(QuickSearch.results(for: "   ", in: items, text: { _ in nil }).isEmpty)
    }
}

@Suite struct RecentDownloadsTests {
    @Test func listsTheNewestDownloadsByWhenTheyArrived() {
        let downloads = FolderLocation(name: "Downloads", symbol: "", roots: [URL(fileURLWithPath: "/Users/you/Downloads")])
        let items = [
            file("/Users/you/Downloads/old.zip", daysAgo: 0, addedDaysAgo: 40),
            file("/Users/you/Downloads/new.pdf", daysAgo: 9, addedDaysAgo: 1),
            file("/Users/you/Documents/elsewhere.pdf", daysAgo: 0, addedDaysAgo: 0),
        ]

        let recent = QuickSearch.recentDownloads(in: items, downloads: downloads, limit: 10)

        #expect(recent.map(\.name) == ["new.pdf", "old.zip"])
    }

    @Test func stopsAtTheLimit() {
        let downloads = FolderLocation(name: "Downloads", symbol: "", roots: [URL(fileURLWithPath: "/d")])
        let items = (0..<15).map { file("/d/\($0).pdf", addedDaysAgo: Double($0)) }
        #expect(QuickSearch.recentDownloads(in: items, downloads: downloads, limit: 10).count == 10)
    }
}
