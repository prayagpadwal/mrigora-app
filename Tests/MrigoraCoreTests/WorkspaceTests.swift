import Foundation
import Testing
@testable import MrigoraCore

private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

private func file(_ path: String, modifiedDaysAgo: Double = 1) -> FileItem {
    FileItem(url: url(path), bytes: 1_000, contentType: "public.plain-text", dateAdded: nil, lastUsed: nil,
             modified: Date(timeIntervalSince1970: 1_800_000_000 - modifiedDaysAgo * 86_400), whereFroms: [])
}

@Suite struct WorkspaceTests {
    @Test func addsEachPlaceOnceInOrder() {
        let workspace = Workspace(name: "Thesis")
            .adding([url("/Users/you/Thesis"), url("/Users/you/Desktop/notes.txt")])
            .adding([url("/Users/you/Thesis/"), url("/Volumes/Drive/Data")])

        #expect(workspace.pinned.map(\.path) == ["/Users/you/Thesis", "/Users/you/Desktop/notes.txt", "/Volumes/Drive/Data"])
    }

    @Test func removingAndRenamingReturnNewCopies() {
        let original = Workspace(name: "Thesis").adding([url("/a"), url("/b")])
        let changed = original.removing(url("/a")).renamed("  Paper  ")

        #expect(original.pinned.count == 2 && original.name == "Thesis")
        #expect(changed.pinned == [url("/b")] && changed.name == "Paper" && changed.id == original.id)
        #expect(changed.renamed("   ").name == "Paper")
    }

    @Test func gathersFilesFromPinnedFoldersAndFilesWithoutMovingThem() {
        let workspace = Workspace(name: "Launch").adding([url("/Users/you/Launch"), url("/Users/you/Desktop/logo.png")])
        let library = [
            file("/Users/you/Launch/plan.md", modifiedDaysAgo: 3),
            file("/Users/you/Launch/assets/hero.png", modifiedDaysAgo: 1),
            file("/Users/you/Launchpad/other.md"),
            file("/Users/you/Desktop/logo.png", modifiedDaysAgo: 2),
            file("/Users/you/Desktop/unrelated.png"),
        ]
        let loose = [file("/Users/you/Launch/plan.md"), file("/Users/you/Launch/budget.numbers", modifiedDaysAgo: 5)]

        let files = workspace.files(library: library, loose: loose)

        #expect(files.map(\.name) == ["hero.png", "logo.png", "plan.md", "budget.numbers"])
    }

    @Test func listSavesAndLoads() throws {
        let store = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrigora-workspaces-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: store) }
        let thesis = Workspace(name: "Thesis").adding([url("/a")])
        let list = WorkspaceList().adding(thesis).adding(Workspace(name: "Taxes"))

        try list.save(to: store)
        let loaded = WorkspaceList.load(from: store)

        #expect(loaded == list)
        #expect(loaded.removing(thesis.id).workspaces.map(\.name) == ["Taxes"])
        #expect(loaded.updating(thesis.renamed("Paper")).workspaces.map(\.name) == ["Paper", "Taxes"])
    }

    @Test func missingStoreLoadsEmpty() {
        #expect(WorkspaceList.load(from: url("/nonexistent/workspaces.json")).workspaces.isEmpty)
    }
}

@Suite struct WorkspaceBrowsingTests {
    @Test func topLevelShowsPinnedFoldersAsFoldersAndPinnedFilesAsFiles() throws {
        let box = try Sandbox()
        let folder = box.root.appendingPathComponent("Launch", isDirectory: true)
        try box.file("Launch/plan.md", text: "x")
        let logo = try box.file("Desktop/logo.png", text: "x")
        let workspace = Workspace(name: "Launch").adding([folder, logo, box.root.appendingPathComponent("gone")])

        let contents = workspace.contents(library: [])

        #expect(contents.folders.map(\.lastPathComponent) == ["Launch"])
        #expect(contents.files.map(\.name) == ["logo.png"])
    }
}
