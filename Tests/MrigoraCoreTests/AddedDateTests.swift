import Foundation
import Testing
@testable import MrigoraCore

@Suite struct AddedDateTests {
    private func item(_ path: String) -> FileItem {
        FileItem(url: URL(fileURLWithPath: path), bytes: 1, contentType: "com.adobe.pdf",
                 dateAdded: Date(), lastUsed: nil, modified: nil, whereFroms: [])
    }

    @Test(arguments: [
        "/Users/you/Library/CloudStorage/OneDrive-Personal/Documents/plan.pdf",
        "/Users/you/Library/CloudStorage/GoogleDrive-you@example.com/My Drive/a.pdf",
        "/Users/you/Library/Mobile Documents/com~apple~CloudDocs/a.pdf",
    ])
    func cloudFilesHideTheSyncTimeAsAddedDate(path: String) {
        #expect(item(path).isInCloudDrive)
        #expect(item(path).meaningfulDateAdded == nil)
    }

    @Test func localFilesKeepTheirAddedDate() {
        let local = item("/Users/you/Downloads/a.pdf")
        #expect(!local.isInCloudDrive)
        #expect(local.meaningfulDateAdded == local.dateAdded)
    }
}
