import Foundation
import Testing
@testable import MrigoraCore

@Suite struct FolderListingTests {
    @Test func listsEveryLooseFileOfAnyKindButNotFoldersOrHiddenFiles() throws {
        let box = try Sandbox()
        let downloads = box.root.appendingPathComponent("Downloads")
        try box.file("Downloads/lecture-en.srt", text: "1\n00:00:01 --> 00:00:02\nHi")
        try box.file("Downloads/report.pdf", text: "%PDF")
        try box.file("Downloads/.hidden.tmp", text: "x")
        try box.file("Downloads/Folder/inside.pdf", text: "x")

        let files = FolderListing.files(in: [downloads])

        #expect(files.map(\.name).sorted() == ["lecture-en.srt", "report.pdf"])
        let subtitle = try #require(files.first { $0.name.hasSuffix(".srt") })
        #expect(subtitle.bytes > 0)
        #expect(subtitle.modified != nil)
        #expect(subtitle.url.path == downloads.appendingPathComponent("lecture-en.srt").path)
    }

    @Test func mergesWithLibraryFilesWithoutListingAnyTwice() throws {
        let box = try Sandbox()
        let folder = box.root.appendingPathComponent("Desktop")
        let pdf = try box.file("Desktop/a.pdf", text: "%PDF")
        let library = [FileItem(url: pdf, bytes: 4, contentType: "com.adobe.pdf", dateAdded: nil, lastUsed: nil,
                                modified: Date(), whereFroms: ["https://mail.google.com"])]
        try box.file("Desktop/notes.srt", text: "x")

        let merged = FolderListing.merge(library: library, loose: FolderListing.files(in: [folder]))

        #expect(merged.map(\.name).sorted() == ["a.pdf", "notes.srt"])
        // The Library's copy wins: it carries Spotlight's extra details.
        #expect(merged.first { $0.name == "a.pdf" }?.whereFroms.isEmpty == false)
    }
}

@Suite struct FolderBrowsingTests {
    @Test func showsSubfoldersAndOnlyTheFilesDirectlyInside() throws {
        let box = try Sandbox()
        let drive = box.root.appendingPathComponent("OneDrive")
        try box.file("OneDrive/Work/report.pdf", text: "%PDF")
        try box.file("OneDrive/Notes/notes.md", text: "x")
        try box.file("OneDrive/.Trash/old.txt", text: "x")
        try box.file("OneDrive/Sample.app/Contents/Info.plist", text: "x")
        try box.file("OneDrive/top.txt", text: "x")
        let deep = drive.appendingPathComponent("Work/report.pdf")
        let library = [FileItem(url: deep, bytes: 4, contentType: "com.adobe.pdf", dateAdded: nil,
                                lastUsed: nil, modified: Date(), whereFroms: [])]

        let top = FolderListing.contents(of: [drive], library: library)
        let work = FolderListing.contents(of: [drive.appendingPathComponent("Work")], library: library)

        #expect(top.folders.map(\.lastPathComponent) == ["Notes", "Work"])
        #expect(Set(top.files.map(\.name)) == ["top.txt", "Sample.app"])
        #expect(work.folders.isEmpty)
        #expect(work.files.map(\.name) == ["report.pdf"])
    }

    @Test func combinesSeveralRootsSuchAsALocalAndCloudDesktop() throws {
        let box = try Sandbox()
        try box.file("Mac/Desktop/Projects/a.txt", text: "x")
        try box.file("Cloud/Desktop/Photos/b.jpg", text: "x")
        try box.file("Cloud/Desktop/c.txt", text: "x")
        let roots = [box.root.appendingPathComponent("Mac/Desktop"), box.root.appendingPathComponent("Cloud/Desktop")]

        let contents = FolderListing.contents(of: roots, library: [])

        #expect(contents.folders.map(\.lastPathComponent) == ["Photos", "Projects"])
        #expect(contents.files.map(\.name) == ["c.txt"])
    }
}

@Suite struct UnreadableFolderTests {
    @Test func fallsBackToSpotlightsFilesWhenTheFolderCantBeRead() {
        // macOS hides Documents from an app until the user allows it, but
        // Spotlight may still know what's inside.
        let documents = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/Documents", isDirectory: true)
        let library = ["Travel/2025/map.pdf", "Travel/ticket.pdf", "report.pdf", "Garden/plan.pdf"].map { path in
            FileItem(url: documents.appendingPathComponent(path), bytes: 1, contentType: "com.adobe.pdf",
                     dateAdded: nil, lastUsed: nil, modified: Date(), whereFroms: [])
        }

        let contents = FolderListing.contents(of: [documents], library: library)

        #expect(contents.folders.map(\.lastPathComponent) == ["Garden", "Travel"])
        #expect(contents.files.map(\.name) == ["report.pdf"])
        #expect(contents.isReadable == false)
    }
}

@Suite struct GhostFolderTests {
    @Test func aReadableFolderIgnoresSpotlightsStaleFolders() throws {
        let box = try Sandbox()
        try box.file("root/Renamed/a.txt")
        let root = box.root.appendingPathComponent("root")
        // Spotlight still lists the file under the folder's old name.
        let stale = FileItem(url: root.appendingPathComponent("Old Name/a.txt"), bytes: 1, contentType: "public.plain-text",
                             dateAdded: nil, lastUsed: nil, modified: nil, whereFroms: [])

        let contents = FolderListing.contents(of: [root], library: [stale])

        #expect(contents.folders.map(\.lastPathComponent) == ["Renamed"])
    }

    @Test func anUnreadableFolderStillShowsSpotlightsFolders() {
        let root = URL(fileURLWithPath: "/nonexistent-mrigora-test/root")
        let item = FileItem(url: root.appendingPathComponent("Sub/a.txt"), bytes: 1, contentType: "public.plain-text",
                            dateAdded: nil, lastUsed: nil, modified: nil, whereFroms: [])

        #expect(FolderListing.contents(of: [root], library: [item]).folders.map(\.lastPathComponent) == ["Sub"])
    }
}
