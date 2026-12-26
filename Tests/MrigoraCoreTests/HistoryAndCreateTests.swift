import Foundation
import Testing
@testable import MrigoraCore

@Suite struct NavigationHistoryTests {
    @Test func backAndForwardWalkThePlacesVisited() {
        var history = NavigationHistory(start: "home")
        history.visit("docs")
        history.visit("downloads")

        #expect(history.goBack() == "docs")
        #expect(history.goBack() == "home")
        #expect(history.goBack() == nil)
        #expect(history.goForward() == "docs")
        #expect(history.canGoForward)
    }

    @Test func visitingSomewhereNewDropsTheForwardTrail() {
        var history = NavigationHistory(start: 1)
        history.visit(2)
        _ = history.goBack()
        history.visit(3)

        #expect(!history.canGoForward)
        #expect(history.goBack() == 1)
    }

    @Test func revisitingTheCurrentPlaceIsIgnored() {
        var history = NavigationHistory(start: "a")
        history.visit("a")
        #expect(!history.canGoBack)
    }
}

private func zipEntries(_ zip: URL) -> [String] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
    process.arguments = ["-1", zip.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try? process.run()
    process.waitUntilExit()
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .split(separator: "\n").map(String.init)
}

@Suite struct CompressAndAliasTests {
    @Test func compressMakesAZipNextToTheItemAndUndoTrashesIt() throws {
        let box = try Sandbox()
        let file = try box.file("f/report.pdf", text: "pdf")
        var trashed: [URL] = []

        let entry = FileMover.compress([file], title: "Compress")
        let zip = try #require(entry.items.first?.trashed)

        #expect(zip.lastPathComponent == "report.pdf.zip")
        #expect(FileManager.default.fileExists(atPath: zip.path))
        // The file sits at the zip's top level, as Finder makes it, not inside its folder.
        #expect(zipEntries(zip).contains("report.pdf"))
        #expect(FileManager.default.fileExists(atPath: file.path))
        _ = FileMover.undo(entry, trash: { trashed.append($0); return $0 })
        #expect(trashed == [zip])
    }

    @Test func compressingSeveralItemsMakesArchiveZipLikeFinder() throws {
        let box = try Sandbox()
        let a = try box.file("f/a.txt", text: "a"), b = try box.file("f/b.txt", text: "b")
        try box.file("f/Archive.zip")

        let zip = try #require(FileMover.compress([a, b], title: "Compress").items.first?.trashed)

        #expect(zip.lastPathComponent == "Archive 2.zip")
    }

    @Test func aliasPointsAtTheOriginal() throws {
        let box = try Sandbox()
        let file = try box.file("f/report.pdf", text: "pdf")

        let alias = try #require(FileMover.makeAlias(of: [file], title: "Make Alias").items.first?.trashed)

        #expect(alias.lastPathComponent == "report.pdf alias")
        let target = try URL(resolvingAliasFileAt: alias)
        #expect(target.standardizedFileURL.path.hasSuffix("f/report.pdf"))
    }
}

@Suite struct FinderTagTests {
    @Test func togglingATagAddsItThenRemovesIt() throws {
        let box = try Sandbox()
        let a = try box.file("a.txt", text: "a"), b = try box.file("b.txt", text: "b")

        FinderTags.toggle("Red", on: [a, b])
        #expect(FinderTags.tags(of: a) == ["Red"])
        #expect(FinderTags.tags(of: b) == ["Red"])

        FinderTags.toggle("Red", on: [a, b])
        #expect(FinderTags.tags(of: a).isEmpty)
    }

    @Test func otherTagsAreKept() throws {
        let box = try Sandbox()
        let a = try box.file("a.txt", text: "a")
        FinderTags.toggle("Work", on: [a])
        FinderTags.toggle("Blue", on: [a])
        #expect(Set(FinderTags.tags(of: a)) == ["Work", "Blue"])
    }
}
