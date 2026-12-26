import Foundation
import Testing
@testable import MrigoraCore

@Suite struct FinderActionsTests {
    @Test func duplicatesAreNamedLikeFinder() throws {
        let box = try Sandbox()
        let file = try box.file("f/report.pdf")
        let folder = box.root.appendingPathComponent("f/Photos")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try box.file("f/notes copy.txt")
        let notes = try box.file("f/notes.txt")

        let moves = Transfer.duplicates(of: [file, folder, notes])

        #expect(moves.map(\.to.lastPathComponent) == ["report copy.pdf", "Photos copy", "notes copy 2.txt"])
        #expect(moves.allSatisfy { $0.to.deletingLastPathComponent() == $0.from.deletingLastPathComponent() })
    }

    @Test func newFolderIsUntitledAndUndoTrashesIt() throws {
        let box = try Sandbox()
        try FileManager.default.createDirectory(at: box.root.appendingPathComponent("untitled folder"),
                                                withIntermediateDirectories: true)
        var trashed: [URL] = []

        let entry = FileMover.makeFolder(in: box.root, title: "New Folder")
        let made = try #require(entry.items.first?.trashed)

        #expect(made.lastPathComponent == "untitled folder 2")
        #expect(FileManager.default.fileExists(atPath: made.path))
        let result = FileMover.undo(entry, trash: { trashed.append($0); return $0 })
        #expect(trashed == [made])
        #expect(result.failed.isEmpty)
    }

    @Test func folderSummaryCountsWhatIsInside() throws {
        let box = try Sandbox()
        try box.file("f/a.txt", bytes: 10)
        try box.file("f/sub/b.txt", bytes: 20)
        try box.file("f/.hidden", bytes: 5)

        let summary = FolderSummary.read(box.root.appendingPathComponent("f"))

        #expect(summary.itemCount == 2)  // a.txt and sub, like Finder's "2 items"
        #expect(summary.bytes > 0)
    }
}
