import Foundation

/// A search understood from plain English, such as
/// "spreadsheets from slack this month under 2 mb".
public struct SearchQuery: Equatable, Sendable {
    public enum Kind: Hashable, Sendable {
        case category(FileCategory)
        /// A canonical extension such as "pdf"; see `FileKinds` for its aliases.
        case fileExtension(String)
        case screenshots
    }

    public struct DateRange: Equatable, Sendable {
        public let start: Date?
        public let end: Date?
        public let label: String
    }

    /// One thing the query was understood to mean, shown as a removable chip.
    public struct Chip: Hashable, Sendable, Identifiable {
        public enum Constraint: Hashable, Sendable {
            case kind(Kind), date, minSize, maxSize, source, device, term(String)
        }

        public let constraint: Constraint
        public let label: String
        public var id: Constraint { constraint }
    }

    public var kinds: [Kind] = []
    public var dateRange: DateRange?
    public var minBytes: Int64?
    public var maxBytes: Int64?
    public var source: String?
    /// "iPhone" or "iPad": only photos and videos that device took.
    public var device: String?
    public var terms: [String] = []

    public init() {}

    public var isEmpty: Bool {
        kinds.isEmpty && dateRange == nil && minBytes == nil && maxBytes == nil && source == nil && device == nil && terms.isEmpty
    }

    public var chips: [Chip] {
        var chips = kinds.map { Chip(constraint: .kind($0), label: FileKinds.label(for: $0)) }
        if let minBytes { chips.append(Chip(constraint: .minSize, label: "Over \(Self.size(minBytes))")) }
        if let maxBytes { chips.append(Chip(constraint: .maxSize, label: "Under \(Self.size(maxBytes))")) }
        if let dateRange { chips.append(Chip(constraint: .date, label: dateRange.label)) }
        if let source { chips.append(Chip(constraint: .source, label: "From \(source)")) }
        if let device { chips.append(Chip(constraint: .device, label: "From \(device)")) }
        chips += terms.map { Chip(constraint: .term($0), label: "“\($0)”") }
        return chips
    }

    /// The same query without the constraint behind `chip`.
    public func removing(_ chip: Chip) -> SearchQuery {
        var copy = self
        switch chip.constraint {
        case .kind(let kind): copy.kinds.removeAll { $0 == kind }
        case .date: copy.dateRange = nil
        case .minSize: copy.minBytes = nil
        case .maxSize: copy.maxBytes = nil
        case .source: copy.source = nil
        case .device: copy.device = nil
        case .term(let term): copy.terms.removeAll { $0 == term }
        }
        return copy
    }

    /// `text` is any text recognised inside the file (such as a screenshot);
    /// each search word may match either the name or that text.
    /// `contentMatches` is true when Spotlight found every search word in
    /// the document's own text. Accents and case never matter.
    public func matches(_ item: FileItem, text: String? = nil, contentMatches: Bool = false) -> Bool {
        if !kinds.isEmpty, !kinds.contains(where: { FileKinds.item(item, is: $0) }) { return false }
        if let minBytes, item.bytes < minBytes { return false }
        if let maxBytes, item.bytes > maxBytes { return false }
        if let source, item.downloadSource?.name != source { return false }
        if let device, item.cameraModel?.lowercased().hasPrefix(device.lowercased()) != true { return false }
        if let dateRange {
            guard let date = item.relevantDate else { return false }
            if let start = dateRange.start, date < start { return false }
            if let end = dateRange.end, date >= end { return false }
        }
        if contentMatches { return true }
        let name = Self.folded(item.name)
        let content = Self.folded(text ?? "")
        return terms.allSatisfy { term in
            let term = Self.folded(term)
            return name.contains(term) || content.contains(term)
        }
    }

    /// "Résumé" → "resume", so accents and case never stop a match.
    static func folded(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// Plain English that reads back as this same search; the search field
    /// is rewritten to it when a chip is removed.
    public var phrase: String {
        var words = kinds.map(FileKinds.word(for:))
        if let minBytes { words.append("over \(Self.phraseSize(minBytes))") }
        if let maxBytes { words.append("under \(Self.phraseSize(maxBytes))") }
        if let dateRange { words.append(dateRange.label.lowercased()) }
        if let source { words.append("from \(source.lowercased())") }
        if let device { words.append("from \(device.lowercased())") }
        return (words + terms).joined(separator: " ")
    }

    private static func phraseSize(_ bytes: Int64) -> String {
        let units: [(Int64, String)] = [(1_000_000_000_000, "tb"), (1_000_000_000, "gb"), (1_000_000, "mb"), (1_000, "kb")]
        guard let unit = units.first(where: { bytes >= $0.0 }) else { return "1 kb" }
        let value = Double(bytes) / Double(unit.0)
        return "\(value.rounded() == value ? String(Int(value)) : String(format: "%g", value)) \(unit.1)"
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// The words people use for kinds of files.
enum FileKinds {
    /// Canonical extension → (aliases typed by people, extensions on disk, chip label).
    private static let extensions: [String: (words: [String], onDisk: [String], label: String)] = [
        "pdf": (["pdf", "pdfs"], ["pdf"], "PDFs"),
        "zip": (["zip", "zips"], ["zip"], "Zips"),
        "dmg": (["dmg", "dmgs", "installer", "installers"], ["dmg", "pkg"], "Installers"),
        "png": (["png", "pngs"], ["png"], "PNGs"),
        "jpg": (["jpg", "jpgs", "jpeg", "jpegs"], ["jpg", "jpeg"], "JPEGs"),
        "heic": (["heic", "heics"], ["heic"], "HEICs"),
        "gif": (["gif", "gifs"], ["gif"], "GIFs"),
        "mov": (["mov", "movs"], ["mov"], "MOVs"),
        "mp4": (["mp4", "mp4s"], ["mp4", "m4v"], "MP4s"),
        "mp3": (["mp3", "mp3s"], ["mp3"], "MP3s"),
        "doc": (["doc", "docx", "word"], ["doc", "docx"], "Word files"),
        "xls": (["xls", "xlsx", "excel", "spreadsheet", "spreadsheets"], ["xls", "xlsx", "numbers", "csv"],
                "Spreadsheets"),
        "ppt": (["ppt", "pptx", "slides", "presentation", "presentations", "keynote"], ["ppt", "pptx", "key"],
                "Presentations"),
        "txt": (["txt", "text"], ["txt", "md"], "Text files"),
    ]

    private static let categories: [String: FileCategory] = [
        "image": .images, "images": .images, "photo": .images, "photos": .images, "picture": .images,
        "pictures": .images, "pics": .images,
        "video": .videos, "videos": .videos, "movie": .videos, "movies": .videos,
        "music": .music, "song": .music, "songs": .music, "audio": .music,
        "document": .documents, "documents": .documents, "docs": .documents,
        "archive": .archives, "archives": .archives,
        "app": .apps, "apps": .apps, "application": .apps, "applications": .apps,
    ]

    static func kind(forWord word: String) -> SearchQuery.Kind? {
        if word == "screenshot" || word == "screenshots" { return .screenshots }
        if let category = categories[word] { return .category(category) }
        return extensions.first { $0.value.words.contains(word) }.map { .fileExtension($0.key) }
    }

    /// A word the parser reads back as `kind`.
    static func word(for kind: SearchQuery.Kind) -> String {
        switch kind {
        case .category(let category): category.rawValue
        case .fileExtension(let ext): extensions[ext]?.words.first ?? ext
        case .screenshots: "screenshots"
        }
    }

    static func label(for kind: SearchQuery.Kind) -> String {
        switch kind {
        case .category(let category): category.title
        case .fileExtension(let ext): extensions[ext]?.label ?? ext.uppercased()
        case .screenshots: "Screenshots"
        }
    }

    static func item(_ item: FileItem, is kind: SearchQuery.Kind) -> Bool {
        switch kind {
        case .category(let category): item.category == category
        case .screenshots: item.isScreenshot
        case .fileExtension(let ext):
            extensions[ext]?.onDisk.contains(item.url.pathExtension.lowercased()) ?? false
        }
    }
}
