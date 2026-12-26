import Foundation
import Testing
@testable import MrigoraCore

/// Saturday 24 October 2026, 12:00 UTC, with weeks starting on Monday.
private let now = Date(timeIntervalSince1970: 1_792_843_200)
private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2
    return calendar
}()

private func parse(_ text: String) -> SearchQuery {
    SearchQuery(parsing: text, now: now, calendar: calendar)
}

private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day))!
}

@Suite struct QueryParserTests {
    @Test func readsKindAndDate() {
        let query = parse("pdfs from last week")

        #expect(query.kinds == [.fileExtension("pdf")])
        #expect(query.dateRange?.start == day(2026, 10, 12))
        #expect(query.dateRange?.end == day(2026, 10, 19))
        #expect(query.terms.isEmpty)
        #expect(query.chips.map(\.label) == ["PDFs", "Last week"])
    }

    @Test func readsSizeWithSeparateOrJoinedUnits() {
        #expect(parse("pdfs over 5 mb").minBytes == 5_000_000)
        #expect(parse("zips bigger than 1gb").minBytes == 1_000_000_000)
        #expect(parse("images under 1.5 MB").maxBytes == 1_500_000)
    }

    @Test func readsOlderThanAsAnUpperDateBound() {
        let query = parse("zips bigger than 1gb older than 6 months")

        #expect(query.kinds == [.fileExtension("zip")])
        #expect(query.dateRange?.start == nil)
        #expect(query.dateRange?.end == calendar.date(byAdding: .month, value: -6, to: now))
        #expect(query.chips.map(\.label) == ["Zips", "Over 1 GB", "Older than 6 months"])
    }

    @Test func readsAMonthAsTheMostRecentOne() {
        let query = parse("videos in august")

        #expect(query.kinds == [.category(.videos)])
        #expect(query.dateRange?.start == day(2026, 8, 1))
        #expect(query.dateRange?.end == day(2026, 9, 1))
        #expect(query.chips.last?.label == "August")
    }

    @Test func readsAMonthLaterThanNowAsLastYear() {
        #expect(parse("photos from december").dateRange?.start == day(2025, 12, 1))
    }

    @Test func readsAYear() {
        let query = parse("documents 2025")
        #expect(query.dateRange?.start == day(2025, 1, 1))
        #expect(query.dateRange?.end == day(2026, 1, 1))
    }

    @Test(arguments: [
        ("today", 2026, 10, 24), ("yesterday", 2026, 10, 23), ("this month", 2026, 10, 1),
        ("last month", 2026, 9, 1), ("this year", 2026, 1, 1),
    ])
    func readsNamedPeriods(text: String, year: Int, month: Int, dayOfMonth: Int) {
        #expect(parse("files \(text)").dateRange?.start == day(year, month, dayOfMonth))
    }

    @Test func readsLastNDays() {
        #expect(parse("screenshots last 3 days").dateRange?.start == calendar.date(byAdding: .day, value: -3, to: now))
    }

    @Test func readsADownloadSource() {
        let query = parse("pdfs from gmail")

        #expect(query.source == "Gmail")
        #expect(query.chips.map(\.label) == ["PDFs", "From Gmail"])
    }

    @Test func readsTwoWordSources() {
        #expect(parse("docs from google drive").source == "Google Drive")
    }

    @Test func keepsMeaningfulWordsAsNameTerms() {
        let query = parse("screenshots with wifi password")

        #expect(query.kinds == [.screenshots])
        #expect(query.terms == ["wifi", "password"])
        #expect(query.chips.map(\.label) == ["Screenshots", "“wifi”", "“password”"])
    }

    @Test func plainWordsAreJustANameSearch() {
        let query = parse("invoice october")
        #expect(query.terms == ["invoice"])
        #expect(query.dateRange?.start == day(2026, 10, 1))
    }

    @Test func emptyTextIsAnEmptyQuery() {
        #expect(parse("   ").isEmpty)
        #expect(!parse("pdf").isEmpty)
    }

    @Test func removingAChipDropsOnlyThatConstraint() throws {
        let query = parse("pdfs from gmail over 5 mb")
        let gmail = try #require(query.chips.first { $0.label == "From Gmail" })

        let without = query.removing(gmail)

        #expect(without.source == nil)
        #expect(without.minBytes == 5_000_000)
        #expect(without.kinds == [.fileExtension("pdf")])
    }
}

@Suite struct QueryMatchingTests {
    private func file(_ name: String, type: String, bytes: Int64 = 1_000, added: Date = day(2026, 10, 14),
                      from: [String] = []) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/Users/you/Downloads/\(name)"), bytes: bytes, contentType: type,
                 dateAdded: added, lastUsed: nil, modified: nil, whereFroms: from)
    }

    @Test func matchesEveryConstraint() {
        let query = parse("pdfs from gmail last week over 5 kb")
        let hit = file("Invoice.pdf", type: "com.adobe.pdf", bytes: 9_000,
                       from: ["https://mail.google.com/mail/u/0"])

        #expect(query.matches(hit))
        #expect(!query.matches(file("Invoice.png", type: "public.png", bytes: 9_000,
                                    from: ["https://mail.google.com/mail/u/0"])))
        #expect(!query.matches(file("Invoice.pdf", type: "com.adobe.pdf", bytes: 1_000,
                                    from: ["https://mail.google.com/mail/u/0"])))
        #expect(!query.matches(file("Invoice.pdf", type: "com.adobe.pdf", bytes: 9_000)))
        #expect(!query.matches(file("Invoice.pdf", type: "com.adobe.pdf", bytes: 9_000, added: day(2026, 10, 20),
                                    from: ["https://mail.google.com/mail/u/0"])))
    }

    @Test func nameTermsMatchCaseInsensitively() {
        let query = parse("wifi")
        #expect(query.matches(file("Screenshot WiFi code.png", type: "public.png")))
        #expect(!query.matches(file("Beach.png", type: "public.png")))
    }

    @Test func categoryKindsMatchByCategory() {
        let query = parse("videos")
        #expect(query.matches(file("Trip.mov", type: "com.apple.quicktime-movie")))
        #expect(!query.matches(file("Trip.png", type: "public.png")))
    }
}

@Suite struct DeviceSearchTests {
    private func shot(_ name: String, camera: String?) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/u/\(name)"), bytes: 1, contentType: "public.mpeg-4", dateAdded: nil,
                 lastUsed: nil, modified: now, whereFroms: [], cameraModel: camera)
    }

    @Test func understandsFromMyIPhoneAndKeepsTheRest() {
        let query = parse("videos from my iphone")
        #expect(query.device == "iPhone")
        #expect(query.kinds == [.category(.videos)])
        #expect(query.terms.isEmpty)
        #expect(query.chips.map(\.label).contains("From iPhone"))
        #expect(parse("photos from ipad").device == "iPad")
    }

    @Test func matchesTheCameraModelNotTheName() {
        let query = parse("from my iphone")
        #expect(query.matches(shot("IMG_1.mov", camera: "iPhone 14 Pro")))
        #expect(!query.matches(shot("iphone.mov", camera: nil)))
        #expect(!query.matches(shot("IMG_2.mov", camera: "iPad Air")))
    }

    @Test func removingTheChipDropsTheDeviceAndThePhraseReadsBack() throws {
        let query = parse("videos from my iphone")
        let chip = try #require(query.chips.first { $0.label == "From iPhone" })
        #expect(query.removing(chip).device == nil)
        #expect(parse(query.phrase).device == "iPhone")
    }

    @Test func readsTheCameraModelFromSpotlight() {
        let item = FileItem(attributes: [SpotlightKey.path: "/u/a.jpg", SpotlightKey.cameraModel: "iPhone 14 Pro"])
        #expect(item?.cameraModel == "iPhone 14 Pro")
    }

    @Test func savedLibrariesFromBeforeStillLoad() throws {
        let old = #"[{"url":"file:///u/a.jpg","bytes":1,"whereFroms":[]}]"#
        let items = try JSONDecoder().decode([FileItem].self, from: Data(old.utf8))
        #expect(items.first?.cameraModel == nil)
    }
}
