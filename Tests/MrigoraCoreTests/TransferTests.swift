import Foundation
import Testing
@testable import MrigoraCore

@Suite struct TransferTests {
    @Test func plansEachItemIntoTheOtherFolderUnderItsOwnName() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.pdf"), b = try box.file("left/b.txt")
        let right = box.root.appendingPathComponent("right")
        try FileManager.default.createDirectory(at: right, withIntermediateDirectories: true)

        let plan = Transfer.plan([a, b], into: right)

        #expect(plan.moves == [FileMove(from: a, to: right.appendingPathComponent("a.pdf")),
                               FileMove(from: b, to: right.appendingPathComponent("b.txt"))])
        #expect(plan.skipped.isEmpty)
    }

    @Test func numbersANameThatIsAlreadyTakenLikeFinder() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.pdf")
        try box.file("right/a.pdf")

        let plan = Transfer.plan([a], into: box.root.appendingPathComponent("right"))

        #expect(plan.moves.map(\.to.lastPathComponent) == ["a 2.pdf"])
    }

    @Test func skipsItemsAlreadyInThatFolderAndFoldersIntoThemselves() throws {
        let box = try Sandbox()
        let here = try box.file("left/a.pdf")
        let folder = box.root.appendingPathComponent("left")
        let inside = folder.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)

        #expect(Transfer.plan([here], into: folder).skipped == [here])
        #expect(Transfer.plan([folder], into: inside).skipped == [folder])
        #expect(Transfer.plan([folder], into: folder).skipped == [folder])
    }

    @Test func copyKeepsTheOriginalAndUndoTrashesOnlyTheCopy() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.txt", text: "hi")
        let copy = box.root.appendingPathComponent("right/a.txt")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        var trashed: [URL] = []

        let entry = FileMover.copy([FileMove(from: a, to: copy)], title: "Copy")

        #expect(entry.kind == .copy)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "hi")
        #expect(FileManager.default.fileExists(atPath: a.path))

        let result = FileMover.undo(entry, trash: { trashed.append($0); return $0 })
        #expect(trashed == [copy])
        #expect(result.restored == [a])
        #expect(FileManager.default.fileExists(atPath: a.path))
    }

    @Test func copyNeverOverwrites() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.txt", text: "new")
        let taken = try box.file("right/a.txt", text: "old")

        let entry = FileMover.copy([FileMove(from: a, to: taken)], title: "Copy")

        #expect(entry.failures == [a])
        #expect(try String(contentsOf: taken, encoding: .utf8) == "old")
    }
}
