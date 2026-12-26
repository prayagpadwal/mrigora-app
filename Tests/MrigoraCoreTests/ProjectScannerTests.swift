import Foundation
import Testing
@testable import MrigoraCore

@Suite struct ProjectScannerTests {
    @Test func findsNodeProjectAndMeasuresNodeModules() throws {
        let box = try Sandbox()
        try box.file("web/package.json")
        try box.file("web/node_modules/a/index.js", bytes: 4_000)
        try box.file("web/node_modules/b/index.js", bytes: 6_000)

        let projects = try ProjectScanner().scan(root: box.root)

        #expect(projects.count == 1)
        let project = try #require(projects.first)
        #expect(project.kind == .node)
        #expect(project.url.lastPathComponent == "web")
        let junk = try #require(project.junk.first)
        #expect(junk.url.lastPathComponent == "node_modules")
        #expect(junk.bytes >= 10_000)
        #expect(project.reclaimableBytes == junk.bytes)
    }

    @Test func detectsEachSupportedKind() throws {
        let box = try Sandbox()
        try box.file("rusty/Cargo.toml")
        try box.file("rusty/target/debug/app", bytes: 100)
        try box.file("py/pyproject.toml")
        try box.file("py/.venv/lib/x.py", bytes: 100)
        try box.file("droid/build.gradle")
        try box.file("droid/build/out.bin", bytes: 100)

        let kinds = Set(try ProjectScanner().scan(root: box.root).map(\.kind))

        #expect(kinds == [.rust, .python, .gradle])
    }

    @Test func ignoresProjectsWithNoJunk() throws {
        let box = try Sandbox()
        try box.file("clean/package.json")

        #expect(try ProjectScanner().scan(root: box.root).isEmpty)
    }

    @Test func doesNotTreatPackagesInsideNodeModulesAsProjects() throws {
        let box = try Sandbox()
        try box.file("app/package.json")
        try box.file("app/node_modules/dep/package.json")
        try box.file("app/node_modules/dep/node_modules/x/i.js", bytes: 50)

        let projects = try ProjectScanner().scan(root: box.root)

        #expect(projects.map(\.url.lastPathComponent) == ["app"])
    }

    @Test func findsNestedProjectsInsideAMonorepoFolder() throws {
        let box = try Sandbox()
        try box.file("code/one/package.json")
        try box.file("code/one/node_modules/a.js", bytes: 10)
        try box.file("code/two/Cargo.toml")
        try box.file("code/two/target/x", bytes: 10)

        let names = Set(try ProjectScanner().scan(root: box.root).map(\.url.lastPathComponent))

        #expect(names == ["one", "two"])
    }

    @Test func respectsMaxDepth() throws {
        let box = try Sandbox()
        try box.file("a/b/c/deep/package.json")
        try box.file("a/b/c/deep/node_modules/x.js", bytes: 10)

        let shallow = try ProjectScanner(maxDepth: 2).scan(root: box.root)
        let deep = try ProjectScanner(maxDepth: 6).scan(root: box.root)

        #expect(shallow.isEmpty)
        #expect(deep.count == 1)
    }

    @Test func sortsLargestReclaimableFirst() throws {
        let box = try Sandbox()
        try box.file("small/package.json")
        try box.file("small/node_modules/a.js", bytes: 10)
        try box.file("big/package.json")
        try box.file("big/node_modules/a.js", bytes: 50_000)

        let names = try ProjectScanner().scan(root: box.root).map(\.url.lastPathComponent)

        #expect(names == ["big", "small"])
    }

    @Test func throwsForMissingRoot() {
        let missing = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
        #expect(throws: ProjectScanner.ScanError.self) {
            try ProjectScanner().scan(root: missing)
        }
    }
}
