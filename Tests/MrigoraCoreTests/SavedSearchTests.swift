import Foundation
import Testing
@testable import MrigoraCore

@Suite struct SavedSearchTests {
    @Test func savingTrimsTheTextAndNamesItAfterTheSearch() {
        let list = SavedSearchList().adding("  pdfs from gmail last week ")
        #expect(list.searches.map(\.text) == ["pdfs from gmail last week"])
        #expect(list.searches.first?.name == "pdfs from gmail last week")
    }

    @Test func theSameSearchIsSavedOnceWhateverItsCase() {
        let list = SavedSearchList().adding("Invoices").adding("invoices ").adding("   ")
        #expect(list.searches.count == 1)
        #expect(list.contains("INVOICES"))
    }

    @Test func removesBySearch() throws {
        let list = SavedSearchList().adding("a").adding("b")
        let first = try #require(list.searches.first)
        #expect(list.removing(first.id).searches.map(\.text) == ["b"])
    }

    @Test func savesAndLoadsFromDisk() throws {
        let box = try Sandbox()
        let url = box.root.appendingPathComponent("saved-searches.json")
        try SavedSearchList().adding("screenshots this month").save(to: url)
        #expect(SavedSearchList.load(from: url).searches.map(\.text) == ["screenshots this month"])
        #expect(SavedSearchList.load(from: box.root.appendingPathComponent("missing.json")).searches.isEmpty)
    }
}
