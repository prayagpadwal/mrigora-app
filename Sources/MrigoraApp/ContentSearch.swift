import MrigoraCore
import Foundation

/// Asks Spotlight which files contain every search word in their own text
/// (PDFs, Word files, notes…). Spotlight already reads documents for its
/// index, so this costs one quick query and reads nothing itself.
@MainActor
final class ContentSearch {
    private static let timeout: Duration = .seconds(5)

    private let query = NSMetadataQuery()
    private var continuation: CheckedContinuation<Set<String>, Never>?
    private var observer: NSObjectProtocol?

    /// User-facing paths of the files whose text contains all `terms`.
    static func paths(containing terms: [String]) async -> Set<String> {
        guard !terms.isEmpty else { return [] }
        return await ContentSearch().run(terms)
    }

    private func run(_ terms: [String]) async -> Set<String> {
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        let words = terms.map { NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemTextContentKey, $0) }
        // NSMetadataQuery throws on a compound predicate with only one part.
        query.predicate = words.count == 1 ? words[0] : NSCompoundPredicate(andPredicateWithSubpredicates: words)
        observer = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.timeout)
            self?.finish()
        }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            query.start()
        }
    }

    private func finish() {
        guard let continuation else { return }
        self.continuation = nil
        query.stop()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        let paths = (query.results as? [NSMetadataItem] ?? []).compactMap {
            ($0.value(forAttribute: NSMetadataItemPathKey) as? String).map(FileItem.userFacingPath)
        }
        continuation.resume(returning: Set(paths))
    }
}
