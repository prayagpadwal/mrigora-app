import Foundation

extension SearchQuery {
    /// Understands kinds, dates, sizes and download sources in plain
    /// English; every other meaningful word becomes a file-name term.
    public init(parsing text: String, now: Date = Date(), calendar: Calendar = .current) {
        self.init()
        var parser = QueryParser(tokens: QueryParser.tokenize(text), now: now, calendar: calendar)
        parser.run(into: &self)
    }
}

private struct QueryParser {
    private static let fillers: Set<String> = [
        "from", "my", "the", "in", "with", "of", "on", "files", "file", "that", "are", "a", "an", "me",
        "all", "show", "find", "and", "for", "about", "some", "any", "stuff", "things",
    ]
    private static let minWords: [[String]] = [
        ["over"], ["above"], ["bigger", "than"], ["larger", "than"], ["more", "than"], ["at", "least"], [">"],
    ]
    private static let maxWords: [[String]] = [
        ["under"], ["below"], ["smaller", "than"], ["less", "than"], ["at", "most"], ["<"],
    ]
    private static let units: [String: Int64] = [
        "b": 1, "kb": 1_000, "k": 1_000, "mb": 1_000_000, "m": 1_000_000,
        "gb": 1_000_000_000, "g": 1_000_000_000, "tb": 1_000_000_000_000,
    ]
    private static let timeUnits: [String: Calendar.Component] = [
        "day": .day, "days": .day, "week": .weekOfYear, "weeks": .weekOfYear,
        "month": .month, "months": .month, "year": .year, "years": .year,
    ]
    private static let sourceAliases: [String: String] = ["drive": "Google Drive", "twitter": "X"]

    let tokens: [String]
    let now: Date
    let calendar: Calendar
    private var index = 0

    init(tokens: [String], now: Date, calendar: Calendar) {
        self.tokens = tokens
        self.now = now
        self.calendar = calendar
    }

    static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .replacingOccurrences(of: "[,!?;:\"“”()]", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    mutating func run(into query: inout SearchQuery) {
        while index < tokens.count {
            if parseSize(into: &query) || parseRelativeDate(into: &query) || parseNamedPeriod(into: &query)
                || parseMonthOrYear(into: &query) || parseSource(into: &query) {
                continue
            }
            let word = tokens[index]
            index += 1
            if let kind = FileKinds.kind(forWord: word) {
                if !query.kinds.contains(kind) { query.kinds.append(kind) }
            } else if !Self.fillers.contains(word), !query.terms.contains(word) {
                query.terms.append(word)
            }
        }
    }

    // MARK: Sizes

    private mutating func parseSize(into query: inout SearchQuery) -> Bool {
        for (phrases, isMinimum) in [(Self.minWords, true), (Self.maxWords, false)] {
            guard let phrase = phrases.first(where: matches), let bytes = byteCount(at: index + phrase.count)
            else { continue }
            if isMinimum { query.minBytes = bytes.value } else { query.maxBytes = bytes.value }
            index += phrase.count + bytes.length
            return true
        }
        return false
    }

    /// "5 mb", "5mb" or "1.5gb" at `position`, and how many tokens it used.
    private func byteCount(at position: Int) -> (value: Int64, length: Int)? {
        guard position < tokens.count,
              let match = tokens[position].wholeMatch(of: /(\d+(?:\.\d+)?)([a-z]*)/),
              let number = Double(match.1)
        else { return nil }
        var unit = String(match.2)
        var length = 1
        if unit.isEmpty, position + 1 < tokens.count, Self.units[tokens[position + 1]] != nil {
            unit = tokens[position + 1]
            length = 2
        }
        guard let multiplier = Self.units[unit.isEmpty ? "mb" : unit] else { return nil }
        return (Int64(number * Double(multiplier)), length)
    }

    // MARK: Dates

    /// "older than 6 months", "last 3 days", "past 2 weeks", "newer than 1 year".
    private mutating func parseRelativeDate(into query: inout SearchQuery) -> Bool {
        let leads: [([String], Bool)] = [
            (["older", "than"], true), (["newer", "than"], false), (["last"], false), (["past"], false),
        ]
        for (lead, isUpperBound) in leads where matches(lead) {
            let at = index + lead.count
            guard at + 1 < tokens.count, let amount = Int(tokens[at]),
                  let component = Self.timeUnits[tokens[at + 1]],
                  let boundary = calendar.date(byAdding: component, value: -amount, to: now)
            else { continue }
            let span = "\(amount) \(tokens[at + 1])"
            query.dateRange = isUpperBound
                ? .init(start: nil, end: boundary, label: "Older than \(span)")
                : .init(start: boundary, end: nil, label: "Last \(span)")
            index = at + 2
            return true
        }
        return false
    }

    private mutating func parseNamedPeriod(into query: inout SearchQuery) -> Bool {
        let periods: [([String], Calendar.Component, Int, String)] = [
            (["today"], .day, 0, "Today"), (["yesterday"], .day, -1, "Yesterday"),
            (["this", "week"], .weekOfYear, 0, "This week"), (["last", "week"], .weekOfYear, -1, "Last week"),
            (["this", "month"], .month, 0, "This month"), (["last", "month"], .month, -1, "Last month"),
            (["this", "year"], .year, 0, "This year"), (["last", "year"], .year, -1, "Last year"),
        ]
        for (words, component, offset, label) in periods where matches(words) {
            guard let shifted = calendar.date(byAdding: component, value: offset, to: now),
                  let interval = calendar.dateInterval(of: component, for: shifted)
            else { continue }
            query.dateRange = .init(start: interval.start, end: interval.end, label: label)
            index += words.count
            return true
        }
        return false
    }

    /// "august", "august 2025" or "2025".
    private mutating func parseMonthOrYear(into query: inout SearchQuery) -> Bool {
        let word = tokens[index]
        let abbreviation = word == "sept" ? "sep" : word
        if let month = Self.monthNames.firstIndex(of: word)
            ?? Self.monthNames.firstIndex(where: { $0.prefix(3) == abbreviation }) {
            var year = calendar.component(.year, from: now)
            var label = Self.monthNames[month].capitalized
            var length = 1
            if index + 1 < tokens.count, let explicitYear = Self.year(tokens[index + 1]) {
                year = explicitYear
                label += " \(explicitYear)"
                length = 2
            } else if month + 1 > calendar.component(.month, from: now) {
                year -= 1
            }
            guard let start = calendar.date(from: DateComponents(year: year, month: month + 1, day: 1)),
                  let end = calendar.date(byAdding: .month, value: 1, to: start)
            else { return false }
            query.dateRange = .init(start: start, end: end, label: label)
            index += length
            return true
        }
        if let year = Self.year(word),
           let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
           let end = calendar.date(byAdding: .year, value: 1, to: start) {
            query.dateRange = .init(start: start, end: end, label: String(year))
            index += 1
            return true
        }
        return false
    }

    /// The parser understands English, so month names don't follow the system locale.
    private static let monthNames = [
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december",
    ]

    private static func year(_ token: String) -> Int? {
        guard token.count == 4, let year = Int(token), (2000...2100).contains(year) else { return nil }
        return year
    }

    // MARK: Sources

    /// Devices that record themselves in photos and videos.
    private static let devices = ["iphone": "iPhone", "ipad": "iPad"]

    /// "from gmail", "from google drive", "from my iphone".
    private mutating func parseSource(into query: inout SearchQuery) -> Bool {
        guard tokens[index] == "from" else { return false }
        let deviceAt = index + 1 < tokens.count && tokens[index + 1] == "my" ? index + 2 : index + 1
        if deviceAt < tokens.count, let device = Self.devices[tokens[deviceAt]] {
            query.device = device
            index = deviceAt + 1
            return true
        }
        for length in [2, 1] where index + length < tokens.count {
            let phrase = tokens[(index + 1)...(index + length)].joined(separator: " ")
            let name = Self.sourceAliases[phrase]
                ?? DownloadSource.knownServiceNames.first { $0.lowercased() == phrase }
            guard let name else { continue }
            query.source = name
            index += length + 1
            return true
        }
        return false
    }

    private func matches(_ words: [String]) -> Bool {
        index + words.count <= tokens.count && Array(tokens[index..<(index + words.count)]) == words
    }
}
