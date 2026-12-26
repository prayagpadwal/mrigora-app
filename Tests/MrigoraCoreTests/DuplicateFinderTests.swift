import Foundation
import Testing
@testable import MrigoraCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func item(_ url: URL, type: String = "com.adobe.pdf", daysAgo: Double = 1) -> FileItem {
    let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    return FileItem(url: url, bytes: bytes, contentType: type,
                    dateAdded: nil, lastUsed: nil, modified: now.addingTimeInterval(-daysAgo * 86_400),
                    whereFroms: [])
}

@Suite struct DuplicateFinderTests {
    @Test func groupsFilesWithIdenticalContent() throws {
        let box = try Sandbox()
        let a = try box.file("Documents/Resume.pdf", text: "resume v1")
        let b = try box.file("Downloads/Resume (1).pdf", text: "resume v1")
        let other = try box.file("Documents/Cover.pdf", text: "resume v2")

        let groups = DuplicateFinder.groups(in: [item(a), item(b), item(other)])

        #expect(groups.count == 1)
        #expect(Set(groups[0].files.map(\.url)) == [a, b])
        #expect(groups[0].reclaimableBytes == 9)
    }

    @Test func hashesOnlyFilesThatShareASize() throws {
        let box = try Sandbox()
        let small = try box.file("a.pdf", text: "x")
        let large = try box.file("b.pdf", text: "xxxxxxxx")
        var hashed: [URL] = []

        let groups = DuplicateFinder.groups(in: [item(small), item(large)]) { hashed.append($0); return "same" }

        #expect(groups.isEmpty)
        #expect(hashed.isEmpty)
    }

    @Test func skipsFilesItCannotHashSuchAsCloudPlaceholders() throws {
        let box = try Sandbox()
        let a = try box.file("a.pdf", text: "same")
        let b = try box.file("b.pdf", text: "same")

        #expect(DuplicateFinder.groups(in: [item(a), item(b)]) { _ in nil }.isEmpty)
    }

    @Test func ignoresEmptyFilesAndApps() throws {
        let box = try Sandbox()
        let empty1 = try box.file("a.txt", text: "")
        let empty2 = try box.file("b.txt", text: "")
        let app1 = box.root.appendingPathComponent("One.app")
        let app2 = box.root.appendingPathComponent("Two.app")
        let apps = [app1, app2].map { url in
            FileItem(url: url, bytes: 500, contentType: "com.apple.application-bundle", dateAdded: nil,
                     lastUsed: nil, modified: nil, whereFroms: [])
        }

        #expect(DuplicateFinder.groups(in: [item(empty1), item(empty2)] + apps) { _ in "same" }.isEmpty)
    }

    @Test func keepsTheOriginalNotTheCopy() throws {
        let box = try Sandbox()
        let copy = try box.file("Documents/Resume copy.pdf", text: "cv")
        let numbered = try box.file("Documents/Resume (2).pdf", text: "cv")
        let download = try box.file("Downloads/Resume.pdf", text: "cv")
        let original = try box.file("Documents/Resume.pdf", text: "cv")

        let group = try #require(DuplicateFinder.groups(
            in: [item(copy), item(numbered), item(download), item(original)]).first)

        #expect(group.keeper.url == original)
        #expect(group.extras.count == 3)
        #expect(group.reclaimableBytes == 6)
    }

    @Test func listsTheBiggestSavingsFirst() throws {
        let box = try Sandbox()
        let small = try (1...2).map { try box.file("s\($0).pdf", text: "ab") }
        let big = try (1...2).map { try box.file("b\($0).pdf", text: "abcdefgh") }

        let groups = DuplicateFinder.groups(in: (small + big).map { item($0) })

        #expect(groups.map(\.reclaimableBytes) == [8, 2])
    }

    @Test func hashesRealContentWithSHA256() throws {
        let box = try Sandbox()
        let url = try box.file("a.txt", text: "abc")

        #expect(DuplicateFinder.sha256(of: url)
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(DuplicateFinder.sha256(of: box.root.appendingPathComponent("missing")) == nil)
    }
}

@Suite struct DuplicateGroupTests {
    @Test func letsTheUserPickWhichFileToKeep() {
        let files = ["/a/Resume.pdf", "/b/Resume copy.pdf"].map {
            FileItem(url: URL(fileURLWithPath: $0), bytes: 10, contentType: "com.adobe.pdf",
                     dateAdded: nil, lastUsed: nil, modified: nil, whereFroms: [])
        }
        let group = DuplicateGroup(id: "h", files: files).keeping(files[1])

        #expect(group.keeper == files[1])
        #expect(group.extras.map(\.url) == [files[0].url])
    }
}
