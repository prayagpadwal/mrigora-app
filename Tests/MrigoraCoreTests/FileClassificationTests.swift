import Foundation
import Testing
@testable import MrigoraCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

/// File types Spotlight reports wrongly.
@Suite struct FileClassificationTests {
    private func item(_ name: String, type: String, bytes: Int64) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/Users/you/code/\(name)"), bytes: bytes, contentType: type,
                 dateAdded: now, lastUsed: nil, modified: nil, whereFroms: [])
    }

    @Test func typeScriptFilesAreNotVideos() {
        // Spotlight types every .ts file as an MPEG-2 transport stream.
        #expect(item("index.ts", type: "public.mpeg-2-transport-stream", bytes: 4_000).category == nil)
    }

    @Test func realTransportStreamsAreStillVideos() {
        #expect(item("recording.ts", type: "public.mpeg-2-transport-stream", bytes: 50_000_000).category == .videos)
    }

    @Test func gameSettingsBinFilesAreNotArchives() {
        // Spotlight calls any .bin file a MacBinary archive.
        #expect(item("settings.bin", type: "com.apple.macbinary-archive", bytes: 2_000).category == nil)
        #expect(item("photos.zip", type: "public.zip-archive", bytes: 2_000).category == .archives)
    }
}
