import Foundation
import Testing
@testable import MrigoraCore

private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

@Suite struct TidyPlanTests {
    @Test func sortsLooseFilesIntoAFolderForEachKind() throws {
        let box = try Sandbox()
        let desktop = box.root.appendingPathComponent("Desktop")
        try box.file("Desktop/Screenshot 2026-10-01 at 10.00.00.png", text: "s")
        try box.file("Desktop/beach.jpg", text: "i")
        try box.file("Desktop/report.pdf", text: "d")
        try box.file("Desktop/notes.txt", text: "d")
        try box.file("Desktop/trip.mov", text: "v")
        try box.file("Desktop/backup.zip", text: "a")

        let plan = TidyPlan.desktop(desktop)
        let destinations = Dictionary(uniqueKeysWithValues: plan.moves.map { ($0.from.lastPathComponent, $0.to.deletingLastPathComponent().lastPathComponent) })

        #expect(destinations == [
            "Screenshot 2026-10-01 at 10.00.00.png": "Screenshots", "beach.jpg": "Images",
            "report.pdf": "Documents", "notes.txt": "Documents", "trip.mov": "Videos", "backup.zip": "Zips & Installers",
        ])
        #expect(plan.moves.allSatisfy { $0.to.deletingLastPathComponent().deletingLastPathComponent().path == desktop.path })
    }

    @Test func leavesFoldersAliasesLinksAppsAndHiddenFilesAlone() throws {
        let box = try Sandbox()
        let desktop = box.root.appendingPathComponent("Desktop")
        try box.file("Desktop/Projects/plan.pdf", text: "x")
        try box.file("Desktop/Gmail.webloc", text: "<plist/>")
        try box.file("Desktop/.hidden.png", text: "x")
        try box.file("Desktop/Tool.app/Contents/Info.plist", text: "x")
        try FileManager.default.createSymbolicLink(at: desktop.appendingPathComponent("Shortcut"),
                                                   withDestinationURL: box.root)

        #expect(TidyPlan.desktop(desktop).moves.isEmpty)
    }

    @Test func neverOverwritesAFileAlreadyInTheFolder() throws {
        let box = try Sandbox()
        let desktop = box.root.appendingPathComponent("Desktop")
        try box.file("Desktop/Images/beach.jpg", text: "old")
        try box.file("Desktop/beach.jpg", text: "new")

        let move = try #require(TidyPlan.desktop(desktop).moves.first)

        #expect(move.to.lastPathComponent == "beach 2.jpg")
    }

    @Test func countsWhatGoesWhere() throws {
        let box = try Sandbox()
        let desktop = box.root.appendingPathComponent("Desktop")
        try box.file("Desktop/a.png", text: "1")
        try box.file("Desktop/b.png", text: "2")
        try box.file("Desktop/c.pdf", text: "3")

        #expect(TidyPlan.desktop(desktop).countsByFolder == ["Images": 2, "Documents": 1])
    }
}

@Suite struct MoveUndoTests {
    @Test func movesFilesAndUndoPutsThemBackAndRemovesNewEmptyFolders() throws {
        let box = try Sandbox()
        let desktop = box.root.appendingPathComponent("Desktop")
        let photo = try box.file("Desktop/beach.jpg", text: "i")
        let plan = TidyPlan.desktop(desktop)

        let entry = FileMover.move(plan.moves, title: "Tidy Desktop")

        #expect(!exists(photo))
        #expect(exists(desktop.appendingPathComponent("Images/beach.jpg")))
        #expect(entry.kind == .move)
        #expect(entry.createdFolders == [desktop.appendingPathComponent("Images")])

        let result = FileMover.undo(entry)

        #expect(result.failed.isEmpty)
        #expect(exists(photo))
        #expect(!exists(desktop.appendingPathComponent("Images")))
    }

    @Test func undoKeepsAFolderTheUserPutSomethingElseIn() throws {
        let box = try Sandbox()
        let desktop = box.root.appendingPathComponent("Desktop")
        try box.file("Desktop/beach.jpg", text: "i")
        let entry = FileMover.move(TidyPlan.desktop(desktop).moves, title: "Tidy Desktop")
        try box.file("Desktop/Images/new.jpg", text: "mine")

        _ = FileMover.undo(entry)

        #expect(exists(desktop.appendingPathComponent("Images/new.jpg")))
    }

    @Test func oldActivityFilesWithoutKindsStillLoadAsTrash() throws {
        let json = #"{"entries":[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","date":0,"title":"Old","items":[],"failures":[]}]}"#
        let log = try JSONDecoder().decode(ActivityLog.self, from: Data(json.utf8))
        #expect(log.entries.first?.kind == .trash)
        #expect(log.entries.first?.createdFolders.isEmpty == true)
    }
}

@Suite struct ScreenshotRuleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15

    @Test func filesScreenshotsIntoAFolderForTheirMonthOnceTheyAreAFewMinutesOld() throws {
        let box = try Sandbox()
        let desktop = box.root.appendingPathComponent("Desktop")
        let old = try box.file("Desktop/Screenshot 2026-12-03 at 9.00.00.png", text: "a")
        let fresh = try box.file("Desktop/Screenshot 2027-01-15 at 8.00.00.png", text: "b")
        try box.file("Desktop/photo.png", text: "not a screenshot")
        try FileManager.default.setAttributes([.creationDate: now.addingTimeInterval(-40 * 86_400)], ofItemAtPath: old.path)
        try FileManager.default.setAttributes([.creationDate: now.addingTimeInterval(-30)], ofItemAtPath: fresh.path)

        let moves = ScreenshotRule.moves(in: desktop, now: now)

        #expect(moves.count == 1)
        #expect(moves.first?.from == old)
        #expect(moves.first?.to.path.hasSuffix("Desktop/Screenshots/2026-12/Screenshot 2026-12-03 at 9.00.00.png") == true)
    }

    @Test func readsWhereMacOSSavesScreenshots() {
        let home = URL(fileURLWithPath: "/Users/you")
        #expect(ScreenshotRule.folder(setting: nil, home: home).path == "/Users/you/Desktop")
        #expect(ScreenshotRule.folder(setting: "~/Pictures/Shots", home: home).path == "/Users/you/Pictures/Shots")
        #expect(ScreenshotRule.folder(setting: "/Volumes/Work", home: home).path == "/Volumes/Work")
    }
}

@Suite struct DailyReminderTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func date(_ day: Int, _ hour: Int) -> Date {
        var components = DateComponents(year: 2026, month: 11, day: day, hour: hour)
        components.timeZone = TimeZone(identifier: "UTC")
        var utc = calendar
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.date(from: components)!
    }

    @Test func remindsOnceADayFromTenInTheMorning() {
        var utc = calendar
        utc.timeZone = TimeZone(identifier: "UTC")!
        #expect(!DailyReminder.isDue(lastShown: nil, now: date(4, 9), calendar: utc))
        #expect(DailyReminder.isDue(lastShown: nil, now: date(4, 10), calendar: utc))
        #expect(!DailyReminder.isDue(lastShown: date(4, 10), now: date(4, 18), calendar: utc))
        #expect(DailyReminder.isDue(lastShown: date(4, 10), now: date(5, 11), calendar: utc))
    }
}
