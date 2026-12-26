import Foundation
import Testing
@testable import MrigoraCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let gb: Int64 = 1_000_000_000

private func entry(minutesAgo: Double) -> ActivityEntry {
    ActivityEntry(date: now.addingTimeInterval(-minutesAgo * 60), title: "Unused Apps",
                  items: [TrashRecord(original: URL(fileURLWithPath: "/Applications/iMovie.app"),
                                      trashed: URL(fileURLWithPath: "/Users/you/.Trash/iMovie.app"), bytes: 4 * gb)])
}

@Suite struct MenuBarNoticeTests {
    @Test func offersUndoForARecentMove() {
        let recent = entry(minutesAgo: 5)
        #expect(MenuBarNotice.current(lastUndoable: recent, storage: (200 * gb, 500 * gb), now: now) == .undo(recent))
    }

    @Test func forgetsMovesOlderThanAnHour() {
        #expect(MenuBarNotice.current(lastUndoable: entry(minutesAgo: 90), storage: (200 * gb, 500 * gb), now: now) == nil)
    }

    @Test func warnsWhenStorageIsNearlyFull() {
        #expect(MenuBarNotice.current(lastUndoable: nil, storage: (30 * gb, 500 * gb), now: now)
                == .lowStorage(available: 30 * gb))
        #expect(MenuBarNotice.current(lastUndoable: nil, storage: (60 * gb, 500 * gb), now: now) == nil)
    }

    @Test func aRecentMoveComesBeforeAStorageWarning() {
        let recent = entry(minutesAgo: 1)
        #expect(MenuBarNotice.current(lastUndoable: recent, storage: (10 * gb, 500 * gb), now: now) == .undo(recent))
    }

    @Test func nothingToSayMeansNoNotice() {
        #expect(MenuBarNotice.current(lastUndoable: nil, storage: nil, now: now) == nil)
    }
}

@Suite struct MenuBarStyleTests {
    @Test func minimalIsTheDefaultAndUnknownValuesFallBackToIt() {
        #expect(MenuBarStyle(storedValue: nil) == .minimal)
        #expect(MenuBarStyle(storedValue: "detailed") == .detailed)
        #expect(MenuBarStyle(storedValue: "fancy") == .minimal)
    }
}

@Suite struct MenuBarFeedTests {
    private func download(_ name: String, minutesAgo: Double) -> FileItem {
        let date = now.addingTimeInterval(-minutesAgo * 60)
        return FileItem(url: URL(fileURLWithPath: "/Users/you/Downloads/\(name)"), bytes: 1, contentType: "com.adobe.pdf",
                        dateAdded: date, lastUsed: nil, modified: date, whereFroms: [])
    }

    @Test func mixesDownloadsAndActivityNewestFirst() {
        let report = download("report.pdf", minutesAgo: 2)
        let old = download("old.zip", minutesAgo: 600)
        let moved = entry(minutesAgo: 30)

        let feed = MenuBarFeed.items(downloads: [report, old], activity: [moved], storage: (200 * gb, 500 * gb), now: now)

        #expect(feed == [.download(report), .activity(moved, canUndo: true), .download(old)])
    }

    @Test func onlyTheNewestUndoneMoveOffersUndo() {
        let newer = entry(minutesAgo: 5)
        let older = entry(minutesAgo: 50)

        let feed = MenuBarFeed.items(downloads: [], activity: [newer, older], storage: nil, now: now)

        #expect(feed == [.activity(newer, canUndo: true), .activity(older, canUndo: false)])
    }

    @Test func aNearlyFullDiskLeadsTheFeedAndTheListStaysShort() {
        let downloads = (1...6).map { download("file\($0).pdf", minutesAgo: Double($0)) }

        let feed = MenuBarFeed.items(downloads: downloads, activity: [], storage: (20 * gb, 500 * gb), now: now)

        #expect(feed.count == MenuBarFeed.limit)
        #expect(feed.first == .lowStorage(available: 20 * gb))
    }
}
