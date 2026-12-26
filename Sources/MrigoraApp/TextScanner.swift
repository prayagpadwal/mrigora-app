import MrigoraCore
import Foundation

/// Reads the text in Library images in the background, newest first, and
/// keeps it in a small file so each image is read only once.
@MainActor
final class TextScanner {
    static let storeURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mrigora/text-index.json")
    /// Save progress every so many images, so a quit loses little work.
    private static let saveEvery = 25

    private let index: LibraryIndex
    private var task: Task<Void, Never>?
    private(set) var isScanning = false

    init(index: LibraryIndex) {
        self.index = index
        index.recognizedText = TextIndex.load(from: Self.storeURL)
    }

    /// Reads any images not read yet; a newer call replaces a running one.
    func scan(_ items: [FileItem]) {
        task?.cancel()
        let pending = index.recognizedText.needingScan(items)
            .filter { $0.bytes <= TextRecognizer.maxImageBytes }
        isScanning = true
        task = Task {
            await read(pending, library: items)
            if !Task.isCancelled { isScanning = false }
        }
    }

    private func read(_ pending: [FileItem], library: [FileItem]) async {
        index.recognizedText = index.recognizedText.keeping(library)
        for (done, item) in pending.enumerated() {
            guard !Task.isCancelled else { break }
            let url = item.url
            let text = await Task.detached(priority: .utility) { TextRecognizer.text(in: url) }.value
            // Cloud-only or unreadable images are tried again next time.
            if let text { index.recognizedText = index.recognizedText.updating(item, text: text) }
            if (done + 1).isMultiple(of: Self.saveEvery) { save() }
        }
        save()
    }

    private func save() {
        do {
            try index.recognizedText.save(to: Self.storeURL)
        } catch {
            NSLog("Mrigora: couldn't save image text: \(error)")
        }
    }
}
