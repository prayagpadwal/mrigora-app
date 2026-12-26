import Foundation
import Testing
@testable import MrigoraCore

/// A stand-in for the Trash: moves files into a folder inside the sandbox.
private func fakeTrash(in box: Sandbox) -> (URL) throws -> URL {
    let trash = box.root.appendingPathComponent(".Trash", isDirectory: true)
    return { url in
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let destination = trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

@Suite struct FileMoverTests {
    @Test func trashesFilesAndRemembersWhereEachCameFrom() throws {
        let box = try Sandbox()
        let a = try box.file("Downloads/a.dmg", text: "a")
        let b = try box.file("Downloads/b.dmg", text: "bb")

        let entry = FileMover.trash([a, b], title: "Old Installers", trash: fakeTrash(in: box))

        #expect(!exists(a) && !exists(b))
        #expect(entry.items.map(\.original) == [a, b])
        #expect(entry.items.allSatisfy { exists($0.trashed) })
        #expect(entry.failures.isEmpty)
        #expect(entry.title == "Old Installers")
    }

    @Test func undoPutsEveryFileBackWhereItWas() throws {
        let box = try Sandbox()
        let a = try box.file("Desktop/notes.pdf", text: "a")
        let entry = FileMover.trash([a], title: "Move to Trash", trash: fakeTrash(in: box))

        let result = FileMover.undo(entry)

        #expect(exists(a))
        #expect(result.restored == [a])
        #expect(result.failed.isEmpty)
    }

    @Test func undoNeverOverwritesAFileThatTookItsPlace() throws {
        let box = try Sandbox()
        let a = try box.file("Desktop/notes.pdf", text: "old")
        let entry = FileMover.trash([a], title: "Move to Trash", trash: fakeTrash(in: box))
        try box.file("Desktop/notes.pdf", text: "new")

        let result = FileMover.undo(entry)

        #expect(result.failed == [a])
        #expect(try String(contentsOf: a, encoding: .utf8) == "new")
        #expect(exists(entry.items[0].trashed))
    }

    @Test func reportsFilesItCouldNotTrash() throws {
        let box = try Sandbox()
        let missing = box.root.appendingPathComponent("gone.pdf")

        let entry = FileMover.trash([missing], title: "Move to Trash", trash: fakeTrash(in: box))

        #expect(entry.items.isEmpty)
        #expect(entry.failures == [missing])
    }
}

@Suite struct ActivityLogTests {
    private func entry(_ title: String) -> ActivityEntry {
        ActivityEntry(title: title, items: [TrashRecord(original: URL(fileURLWithPath: "/a"),
                                                        trashed: URL(fileURLWithPath: "/t/a"), bytes: 5)])
    }

    @Test func listsTheNewestFirstAndMarksUndoneEntries() {
        let first = entry("First")
        let second = entry("Second")
        let log = ActivityLog().adding(first).adding(second).markingUndone(first.id)

        #expect(log.entries.map(\.title) == ["Second", "First"])
        #expect(log.entries[1].isUndone)
        #expect(!log.entries[0].isUndone)
        #expect(log.lastUndoable?.id == second.id)
    }

    @Test func keepsALimitedHistory() {
        let log = (0..<(ActivityLog.limit + 5)).reduce(ActivityLog()) { $0.adding(entry("\($1)")) }
        #expect(log.entries.count == ActivityLog.limit)
        #expect(log.entries.first?.title == "\(ActivityLog.limit + 4)")
    }

    @Test func savesAndLoads() throws {
        let box = try Sandbox()
        let url = box.root.appendingPathComponent("activity.json")
        try ActivityLog().adding(entry("Saved")).save(to: url)

        #expect(ActivityLog.load(from: url).entries.map(\.title) == ["Saved"])
        #expect(ActivityLog.load(from: box.root.appendingPathComponent("none.json")).entries.isEmpty)
    }
}

@Suite struct TrashSizeTests {
    @Test func recordsEachFilesOwnSizeAsTheListsShowIt() throws {
        let box = try Sandbox()
        let file = try box.file("a.txt", text: String(repeating: "x", count: 10_000))
        let trash = box.root.appendingPathComponent(".Trash", isDirectory: true)
        let entry = FileMover.trash([file], title: "Test") { url in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            let destination = trash.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        #expect(entry.bytes == 10_000)
    }
}

@Suite struct RedoTests {
    @Test func redoingAMoveMovesTheFilesAgain() throws {
        let box = try Sandbox()
        let file = try box.file("a/x.txt", text: "x")
        let target = box.root.appendingPathComponent("b/x.txt")
        let entry = FileMover.move([FileMove(from: file, to: target)], title: "Move")
        _ = FileMover.undo(entry)

        let redone = FileMover.redo(entry)

        #expect(redone.kind == .move)
        #expect(redone.title == "Move")
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func redoingACopyCopiesAgain() throws {
        let box = try Sandbox()
        let file = try box.file("a/x.txt", text: "x")
        try FileManager.default.createDirectory(at: box.root.appendingPathComponent("b"), withIntermediateDirectories: true)
        let copy = box.root.appendingPathComponent("b/x.txt")
        let entry = FileMover.copy([FileMove(from: file, to: copy)], title: "Copy")
        try FileManager.default.removeItem(at: copy)  // as if Undo had trashed it

        let redone = FileMover.redo(entry)

        #expect(redone.kind == .copy)
        #expect(FileManager.default.fileExists(atPath: copy.path))
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func redoingATrashTrashesTheOriginalsAgain() throws {
        let box = try Sandbox()
        let file = try box.file("a/x.txt", text: "x")
        let entry = ActivityEntry(title: "Move to Trash",
                                  items: [TrashRecord(original: file, trashed: box.root.appendingPathComponent("t"), bytes: 1)])
        var trashed: [URL] = []

        let redone = FileMover.redo(entry, trash: { trashed.append($0); return $0 })

        #expect(trashed == [file])
        #expect(redone.kind == .trash)
    }
}
