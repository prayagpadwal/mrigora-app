import Foundation
import UniformTypeIdentifiers

/// The shelves the Library sorts files onto.
public enum FileCategory: String, CaseIterable, Sendable, Identifiable {
    case images, videos, music, documents, archives, apps

    public var id: Self { self }

    /// Classifies a type, checking documents before archives because
    /// Office files are technically zip archives.
    public init?(type: UTType) {
        let order: [FileCategory] = [.apps, .images, .videos, .music, .documents, .archives]
        guard let match = order.first(where: { $0.matches(type) }) else { return nil }
        self = match
    }

    public init?(contentTypeIdentifier: String?) {
        guard let identifier = contentTypeIdentifier, let type = UTType(identifier) else { return nil }
        self.init(type: type)
    }

    /// Type identifiers Spotlight matches against `kMDItemContentTypeTree`.
    public var contentTypeTrees: [String] {
        switch self {
        case .images: ["public.image"]
        case .videos: ["public.movie"]
        case .music: ["public.audio"]
        case .documents: Self.documentTypes.map(\.identifier)
        case .archives: ["public.archive", "com.apple.disk-image", "com.apple.installer-package-archive"]
        case .apps: ["com.apple.application-bundle"]
        }
    }

    public var title: String {
        switch self {
        case .images: "Images"
        case .videos: "Videos"
        case .music: "Music"
        case .documents: "Documents"
        // Zip-type files plus disk images and installer packages; "Archives"
        // was jargon that hid the installers.
        case .archives: "Zips & Installers"
        case .apps: "Apps"
        }
    }

    public var symbol: String {
        switch self {
        case .images: "photo"
        case .videos: "film"
        case .music: "music.note"
        case .documents: "doc.text"
        case .archives: "doc.zipper"
        case .apps: "square.grid.2x2"
        }
    }

    private func matches(_ type: UTType) -> Bool {
        switch self {
        case .documents:
            !Self.machineWrittenTypes.contains { type.conforms(to: $0) }
                && Self.documentTypes.contains { type.conforms(to: $0) }
        default:
            contentTypeTrees.compactMap(UTType.init).contains { type.conforms(to: $0) }
        }
    }

    /// Text that programs write for themselves: code, logs and patches.
    private static let machineWrittenTypes: [UTType] = [
        .sourceCode, .log, UTType("public.patch-file"),
    ].compactMap { $0 }

    private static let documentTypes: [UTType] = [
        .pdf, .presentation, .spreadsheet, .rtf, .plainText,
        UTType("org.openxmlformats.openxml"), UTType("com.microsoft.word.doc"),
        UTType("com.apple.iwork.pages.sffpages"), UTType("net.daringfireball.markdown"),
    ].compactMap { $0 }
}
