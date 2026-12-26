import Foundation
import Testing
@testable import MrigoraCore

@Suite struct ShelfOptionsTests {
    private func item(_ name: String, bytes: Int64, daysAgo: Double) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/d/\(name)"), bytes: bytes, contentType: nil, dateAdded: nil,
                 lastUsed: nil, modified: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86_400), whereFroms: [])
    }

    private var items: [FileItem] {
        [item("b.pdf", bytes: 300, daysAgo: 1), item("A.docx", bytes: 100, daysAgo: 5),
         item("c.pdf", bytes: 200, daysAgo: 3), item("notes", bytes: 50, daysAgo: 9)]
    }

    @Test func sortsEveryWay() {
        #expect(FileSort.newest.apply(items).map(\.name) == ["b.pdf", "c.pdf", "A.docx", "notes"])
        #expect(FileSort.oldest.apply(items).map(\.name) == ["notes", "A.docx", "c.pdf", "b.pdf"])
        #expect(FileSort.largest.apply(items).map(\.name) == ["b.pdf", "c.pdf", "A.docx", "notes"])
        #expect(FileSort.name.apply(items).map(\.name) == ["A.docx", "b.pdf", "c.pdf", "notes"])
    }

    @Test func kindsAreListedMostCommonFirstWithCounts() {
        let kinds = KindFilter.kinds(in: items)
        #expect(kinds.map(\.name) == ["PDF", "DOCX", "Other"])
        #expect(kinds.map(\.count) == [2, 1, 1])
    }

    @Test func filteringKeepsOnlyThatKind() {
        #expect(KindFilter.apply("PDF", to: items).map(\.name) == ["b.pdf", "c.pdf"])
        #expect(KindFilter.apply("Other", to: items).map(\.name) == ["notes"])
        #expect(KindFilter.apply(nil, to: items).count == 4)
    }
}
