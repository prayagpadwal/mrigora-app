import Foundation
import Testing
@testable import MrigoraCore

@Suite struct CacheScannerTests {
    @Test func reportsOnlyCachesThatExist() throws {
        let home = try Sandbox()
        try home.file("Library/Developer/Xcode/DerivedData/App-abc/Build/x.o", bytes: 8_000)
        try home.file("Library/Caches/Homebrew/downloads/pkg.tar.gz", bytes: 2_000)

        let ids = Set(CacheScanner(home: home.root).scan().map(\.location.id))

        #expect(ids == ["xcode-derived-data", "homebrew"])
    }

    @Test func measuresEachCacheAndSortsLargestFirst() throws {
        let home = try Sandbox()
        try home.file(".npm/_cacache/content/a", bytes: 1_000)
        try home.file("Library/Caches/pip/http/b", bytes: 30_000)

        let entries = CacheScanner(home: home.root).scan()

        #expect(entries.map(\.location.id) == ["pip", "npm"])
        #expect(entries[0].bytes >= 30_000)
    }

    @Test func skipsEmptyCaches() throws {
        let home = try Sandbox()
        try FileManager.default.createDirectory(
            at: home.root.appendingPathComponent("Library/Caches/pip"), withIntermediateDirectories: true)

        #expect(CacheScanner(home: home.root).scan().isEmpty)
    }

    @Test func marksArchivesAndSimulatorDevicesAsReviewOnly() {
        let reviewOnly = CacheLocation.catalog.filter { $0.cleanup == .revealOnly }.map(\.id)

        #expect(Set(reviewOnly) == ["xcode-archives", "simulator-devices"])
    }

    @Test func catalogIdsAreUnique() {
        let ids = CacheLocation.catalog.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
