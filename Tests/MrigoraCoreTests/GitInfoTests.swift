import Foundation
import Testing
@testable import MrigoraCore

@Suite struct GitInfoTests {
    @Test func findsTheRepoAboveAFolderAndReadsTheBranch() throws {
        let box = try Sandbox()
        try box.file("repo/.git/HEAD", text: "ref: refs/heads/feature/login\n")
        try box.file("repo/src/app/main.swift")
        let deep = box.root.appendingPathComponent("repo/src/app")

        let info = GitInfo.find(from: deep)

        #expect(info?.root.path == box.root.appendingPathComponent("repo").path)
        #expect(info?.branch == "feature/login")
    }

    @Test func aDetachedHeadShowsTheShortCommit() throws {
        let box = try Sandbox()
        try box.file("repo/.git/HEAD", text: "3bbaa00d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b\n")

        #expect(GitInfo.find(from: box.root.appendingPathComponent("repo"))?.branch == "3bbaa00")
    }

    @Test func worktreesPointToTheirGitFolderWithAFile() throws {
        let box = try Sandbox()
        try box.file("main/.git/worktrees/wt/HEAD", text: "ref: refs/heads/wt-branch\n")
        let gitdir = box.root.appendingPathComponent("main/.git/worktrees/wt").path
        try box.file("wt/.git", text: "gitdir: \(gitdir)\n")

        #expect(GitInfo.find(from: box.root.appendingPathComponent("wt"))?.branch == "wt-branch")
    }

    @Test func aFolderOutsideAnyRepoHasNone() throws {
        let box = try Sandbox()
        try box.file("plain/a.txt")

        #expect(GitInfo.find(from: box.root.appendingPathComponent("plain")) == nil)
    }

    @Test func countsChangedFilesFromPorcelainOutput() {
        let output = " M Sources/a.swift\n?? new.txt\nA  added.swift\n\n"
        #expect(GitInfo.changeCount(porcelain: output) == 3)
        #expect(GitInfo.changeCount(porcelain: "") == 0)
    }

    @Test func neverUsesTheXcodeInstallShim() {
        // /usr/bin/git asks to install developer tools on Macs without them.
        #expect(!GitInfo.gitCandidates.contains("/usr/bin/git"))
    }
}
