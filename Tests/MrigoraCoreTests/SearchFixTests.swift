import Foundation
import Testing
@testable import MrigoraCore

private func item(_ name: String, type: String = "com.adobe.pdf") -> FileItem {
    FileItem(url: URL(fileURLWithPath: "/Users/you/Documents/\(name)"), bytes: 1_000, contentType: type,
             dateAdded: nil, lastUsed: nil, modified: Date(), whereFroms: [])
}

@Suite struct SearchPhraseTests {
    /// After a chip is removed, the search field is rewritten to this phrase,
    /// so it must read back as exactly the same search.
    @Test(arguments: [
        "pdfs under 1 mb", "pdfs from today under 1 mb", "screenshots from yesterday", "videos over 1 gb",
        "zips older than 6 months", "images this year", "documents last week", "word from gmail",
        "invoice 4821", "dmg", "spreadsheets last month over 500 kb", "music", "apps",
    ])
    func readsBackAsTheSameSearch(text: String) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let query = SearchQuery(parsing: text, now: now)
        #expect(SearchQuery(parsing: query.phrase, now: now) == query, "\(text) → \(query.phrase)")
    }

    @Test func dropsTheRemovedChipFromThePhrase() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let query = SearchQuery(parsing: "pdfs from today under 1 mb", now: now)
        let withoutToday = query.chips.first { $0.constraint == .date }.map(query.removing)
        #expect(withoutToday?.phrase.contains("today") == false)
        #expect(withoutToday.map { SearchQuery(parsing: $0.phrase, now: now) } == withoutToday)
    }
}

@Suite struct ContentMatchTests {
    @Test func aDocumentWhoseTextMatchesCountsForTheWords() {
        let invoice = item("Invoice 2026.pdf")
        let query = SearchQuery(parsing: "acme")
        #expect(!query.matches(invoice))
        #expect(query.matches(invoice, contentMatches: true))
    }

    @Test func contentMatchesStillRespectKindsAndSizes() {
        let note = item("notes.txt", type: "public.plain-text")
        #expect(!SearchQuery(parsing: "pdfs acme").matches(note, contentMatches: true))
    }
}

@Suite struct AccentTests {
    @Test func ignoresAccentsAndCaseBothWays() {
        #expect(SearchQuery(parsing: "résumé").matches(item("Resume 2026.pdf")))
        #expect(SearchQuery(parsing: "resume").matches(item("Résumé final.pdf")))
        #expect(SearchQuery(parsing: "cafe").matches(item("x.png", type: "public.png"), text: "Blue Café receipt"))
    }
}
