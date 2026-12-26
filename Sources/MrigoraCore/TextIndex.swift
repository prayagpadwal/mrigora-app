import Foundation
import Vision

/// Text recognised in images, remembered per file so each image is read
/// once. An entry is used only while the file's size and modified date
/// still match. Images with no text are remembered too, as empty text.
public struct TextIndex: Codable, Sendable, Equatable {
    struct Entry: Codable, Sendable, Equatable {
        let modified: Date?
        let bytes: Int64
        let text: String
        /// Which version of the reader made it; older entries are read again.
        var reader: Int?
    }

    /// 2: reads in the Mac's languages, not only English.
    static let readerVersion = 2

    private var entries: [String: Entry] = [:]

    public init() {}

    public var count: Int { entries.count }

    /// The image's text, or nil if it has none or hasn't been read yet.
    public func text(for item: FileItem) -> String? {
        guard let entry = freshEntry(for: item), !entry.text.isEmpty else { return nil }
        return entry.text
    }

    /// Images not read yet, or changed since, in the order given.
    public func needingScan(_ items: [FileItem]) -> [FileItem] {
        items.filter { $0.category == .images && freshEntry(for: $0) == nil }
    }

    public func updating(_ item: FileItem, text: String) -> TextIndex {
        var copy = self
        copy.entries[item.url.path] = Entry(modified: item.modified, bytes: item.bytes, text: text,
                                            reader: Self.readerVersion)
        return copy
    }

    /// Drops entries for files no longer in the Library.
    public func keeping(_ items: [FileItem]) -> TextIndex {
        let paths = Set(items.map(\.url.path))
        var copy = self
        copy.entries = entries.filter { paths.contains($0.key) }
        return copy
    }

    public static func load(from url: URL) -> TextIndex {
        guard let data = try? Data(contentsOf: url) else { return TextIndex() }
        return (try? JSONDecoder().decode(TextIndex.self, from: data)) ?? TextIndex()
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    private func freshEntry(for item: FileItem) -> Entry? {
        guard let entry = entries[item.url.path], entry.bytes == item.bytes, entry.modified == item.modified,
              entry.reader == Self.readerVersion else {
            return nil
        }
        return entry
    }
}

/// Reads text in an image with Vision, on this Mac.
public enum TextRecognizer {
    /// Very large images are slow to read and rarely screenshots.
    public static let maxImageBytes: Int64 = 40_000_000

    /// The image's text, one line per recognised line, or nil if the file
    /// can't be read as an image or is only in the cloud.
    public static func text(in url: URL) -> String? {
        guard !DuplicateFinder.isCloudOnly(url) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = languages(preferred: Locale.preferredLanguages,
                                                 supported: (try? request.supportedRecognitionLanguages()) ?? [])
        do {
            try VNImageRequestHandler(url: url).perform([request])
        } catch {
            return nil
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static let english = "en-US"

    /// The Mac's preferred languages that Vision can read, in order, matched
    /// by language and script ("fr-CA" reads as "fr-FR"); English is always
    /// included. Languages Vision can't read are skipped.
    public static func languages(preferred: [String], supported: [String]) -> [String] {
        let matched = preferred.compactMap { wanted -> String? in
            let want = Locale.Language(identifier: wanted)
            return supported.first { candidate in
                let have = Locale.Language(identifier: candidate)
                return have.languageCode == want.languageCode
                    && (want.script == nil || have.script == nil || have.script == want.script)
            }
        }
        var seen: Set<String> = []
        return (matched + [english]).filter { seen.insert($0).inserted }
    }
}
