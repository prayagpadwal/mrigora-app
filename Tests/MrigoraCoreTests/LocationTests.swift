import Foundation
import Testing
@testable import MrigoraCore

@Suite struct LocationTests {
    private func makeHome() throws -> Sandbox {
        let home = try Sandbox()
        try home.file("Documents/local.txt")
        try home.file("Desktop/note.txt")
        try home.file("Library/CloudStorage/OneDrive-Personal/Documents/plan.pdf")
        try home.file("Library/CloudStorage/OneDrive-Personal/Desktop/todo.txt")
        try home.file("Library/CloudStorage/GoogleDrive-you@example.com/My Drive/a.png")
        try home.file("Library/Mobile Documents/com~apple~CloudDocs/b.txt")
        return home
    }

    @Test func findsCloudDrivesWithFriendlyNames() throws {
        let home = try makeHome()

        let names = FolderLocation.cloudDrives(home: home.root).map(\.name)

        #expect(names == ["Google Drive", "iCloud Drive", "OneDrive"])
    }

    @Test func standardFoldersIncludeTheirCloudCopies() throws {
        let home = try makeHome()
        let documents = try #require(FolderLocation.standard(home: home.root).first { $0.name == "Documents" })

        #expect(documents.roots.map(\.path) == [
            home.root.appendingPathComponent("Documents").path,
            home.root.appendingPathComponent("Library/CloudStorage/OneDrive-Personal/Documents").path,
        ])
    }

    @Test func downloadsIsOnlyThisMacsDownloadsFolder() throws {
        let home = try makeHome()
        try FileManager.default.createDirectory(
            at: home.root.appendingPathComponent("Library/CloudStorage/OneDrive-Personal/Downloads"),
            withIntermediateDirectories: true)

        let downloads = try #require(FolderLocation.standard(home: home.root).first { $0.name == "Downloads" })

        #expect(downloads.roots.map(\.path) == [home.root.appendingPathComponent("Downloads").path])
        #expect(!downloads.contains(path: home.root
            .appendingPathComponent("Library/CloudStorage/OneDrive-Personal/Downloads/phone.pdf").path))
    }

    @Test func containsFilesUnderAnyOfItsRoots() throws {
        let home = try makeHome()
        let documents = try #require(FolderLocation.standard(home: home.root).first { $0.name == "Documents" })

        #expect(documents.contains(path: home.root.appendingPathComponent("Documents/local.txt").path))
        #expect(documents.contains(path: home.root
            .appendingPathComponent("Library/CloudStorage/OneDrive-Personal/Documents/plan.pdf").path))
        #expect(!documents.contains(path: home.root.appendingPathComponent("Desktop/note.txt").path))
        #expect(!documents.contains(path: home.root.appendingPathComponent("Documents-old/x.txt").path))
    }
}
