import Foundation
import Testing
@testable import MrigoraCore

@Suite struct ModelTests {
    @Test(arguments: ProjectKind.allCases)
    func everyKindHasDisplayNameAndJunkFolders(kind: ProjectKind) {
        #expect(!kind.displayName.isEmpty)
        #expect(!kind.junkFolders.isEmpty)
    }

    @Test func projectNameAndIdComeFromItsFolder() {
        let url = URL(fileURLWithPath: "/tmp/web", isDirectory: true)
        let project = DevProject(url: url, kind: .node, lastModified: nil, junk: [])

        #expect(project.name == "web")
        #expect(project.id == url)
        #expect(project.reclaimableBytes == 0)
    }

    @Test func cacheEntryIdMatchesItsLocation() throws {
        let location = try #require(CacheLocation.catalog.first)
        let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
        let entry = CacheEntry(location: location, url: location.url(home: home), bytes: 1)

        #expect(entry.id == location.id)
        #expect(entry.url.path.hasPrefix(home.path))
    }
}

@Suite struct ShelfNameTests {
    @Test func theZipShelfSaysWhatItHolds() {
        #expect(FileCategory.archives.title == "Zips & Installers")
    }
}
