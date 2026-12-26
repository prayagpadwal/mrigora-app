import Foundation
import Testing
@testable import MrigoraCore

@Suite struct LibrarySnapshotTests {
    @Test func savesAndLoadsTheLibrarySoLaunchIsInstant() throws {
        let store = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrigora-library-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: store) }
        let items = [
            FileItem(url: URL(fileURLWithPath: "/Users/you/Documents/report.pdf"), bytes: 1_234,
                     contentType: "com.adobe.pdf", dateAdded: Date(timeIntervalSince1970: 1_700_000_000),
                     lastUsed: nil, modified: Date(timeIntervalSince1970: 1_750_000_000),
                     whereFroms: ["https://mail.google.com"]),
        ]

        try LibrarySnapshot.save(items, to: store)

        #expect(LibrarySnapshot.load(from: store) == items)
    }

    @Test func aMissingOrBrokenSnapshotLoadsNothing() throws {
        let store = FileManager.default.temporaryDirectory
            .appendingPathComponent("mrigora-library-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: store) }
        #expect(LibrarySnapshot.load(from: store) == nil)
        try Data("not json".utf8).write(to: store)
        #expect(LibrarySnapshot.load(from: store) == nil)
    }
}
