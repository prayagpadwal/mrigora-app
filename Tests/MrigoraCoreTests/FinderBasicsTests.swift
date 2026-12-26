import Foundation
import Testing
@testable import MrigoraCore

@Suite struct FinderBasicsTests {
    // MARK: Rename

    @Test func renameMovesTheItemWithinItsFolder() throws {
        let box = try Sandbox()
        let file = try box.file("a/old.pdf")

        let result = Rename.plan(file, to: "  new.pdf ")

        #expect(result == .success(FileMove(from: file, to: box.root.appendingPathComponent("a/new.pdf"))))
    }

    @Test func renameRefusesNamesFinderWouldRefuse() throws {
        let box = try Sandbox()
        let file = try box.file("a/old.pdf")
        try box.file("a/taken.pdf")

        #expect(Rename.plan(file, to: "   ") == .failure(.empty))
        #expect(Rename.plan(file, to: "a/b.pdf") == .failure(.slash))
        #expect(Rename.plan(file, to: ".secret") == .failure(.startsWithDot))
        #expect(Rename.plan(file, to: "taken.pdf") == .failure(.taken("taken.pdf")))
        #expect(Rename.plan(file, to: "old.pdf") == .failure(.unchanged))
    }

    @Test func renameAllowsChangingOnlyTheCase() throws {
        let box = try Sandbox()
        let file = try box.file("a/old.pdf")

        #expect(Rename.plan(file, to: "OLD.pdf") == .success(FileMove(from: file, to: box.root.appendingPathComponent("a/OLD.pdf"))))
    }

    // MARK: Go to folder (⌘L)

    @Test func goToExpandsTildeAndRelativePaths() throws {
        let box = try Sandbox()
        try box.file("home/Docs/x.txt")
        let home = box.root.appendingPathComponent("home")
        let current = home.appendingPathComponent("Docs")

        #expect(GoToFolder.resolve("~/Docs", from: home, home: home)?.path == current.path)
        #expect(GoToFolder.resolve("..", from: current, home: home)?.path == home.path)
        #expect(GoToFolder.resolve(current.path + "/", from: home, home: home)?.path == current.path)
    }

    @Test func goToAFileOpensItsFolderAndMissingPathsGiveNil() throws {
        let box = try Sandbox()
        let file = try box.file("home/Docs/x.txt")
        let home = box.root.appendingPathComponent("home")

        #expect(GoToFolder.resolve(file.path, from: home, home: home)?.path == file.deletingLastPathComponent().path)
        #expect(GoToFolder.resolve("~/Nope", from: home, home: home) == nil)
        #expect(GoToFolder.resolve("  ", from: home, home: home) == nil)
    }

    // MARK: Hidden files

    @Test func hiddenFilesShowOnlyWhenAsked() throws {
        let box = try Sandbox()
        try box.file("f/.env", text: "x")
        try box.file("f/.git/HEAD", text: "x")
        try box.file("f/a.txt", text: "x")
        let folder = box.root.appendingPathComponent("f")

        let normal = FolderListing.contents(of: [folder], library: [])
        let all = FolderListing.contents(of: [folder], library: [], showHidden: true)

        #expect(normal.files.map(\.name) == ["a.txt"])
        #expect(normal.folders.isEmpty)
        #expect(Set(all.files.map(\.name)) == [".env", "a.txt"])
        #expect(all.folders.map(\.lastPathComponent) == [".git"])
    }
}

@Suite struct CaseRenameTests {
    @Test func aCaseOnlyRenameMovesAndUndoes() throws {
        let box = try Sandbox()
        let file = try box.file("a/old.txt", text: "hi")
        let upper = box.root.appendingPathComponent("a/OLD.txt")

        let entry = FileMover.move([FileMove(from: file, to: upper)], title: "Rename")
        #expect(entry.failures.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["OLD.txt"])

        let result = FileMover.undo(entry)
        #expect(result.failed.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["old.txt"])
    }
}
