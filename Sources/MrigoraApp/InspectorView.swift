import AppKit
import MrigoraCore
import SwiftUI

/// Details about the selected file (⌘I): preview, dates, size, where it
/// came from, and media facts such as dimensions or duration.
struct InspectorView: View {
    let items: [FileItem]
    /// Selected folders, described from disk.
    var folders: [URL] = []
    var recognizedText = TextIndex()

    var body: some View {
        Group {
            switch (items.count, folders.count) {
            case (0, 0):
                ContentUnavailableView("No Selection", systemImage: "info.circle",
                                       description: Text("Select a file or folder to see its details."))
            case (0, 1):
                FolderInspector(folder: folders[0]).id(folders[0])
            case (1, 0):
                SingleFileInspector(item: items[0], text: recognizedText.text(for: items[0])).id(items[0].url)
            default:
                MultipleFilesInspector(items: items, folders: folders)
            }
        }
        .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
    }
}

private struct SingleFileInspector: View {
    let item: FileItem
    let text: String?
    @State private var details: FileDetails?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ThumbnailView(url: item.url, side: 240)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                Text(item.name).font(.headline).textSelection(.enabled)

                InfoSection(title: "Information") {
                    InfoRow(label: "Kind", value: item.category?.title ?? "File")
                    if item.bytes > 0 { InfoRow(label: "Size", value: ByteFormat.string(item.bytes)) }
                    ForEach(details?.rows ?? [], id: \.self) { InfoRow(label: $0.label, value: $0.value) }
                }

                if let text {
                    InfoSection(title: "Text in Image") {
                        Text(text).font(.callout).textSelection(.enabled).lineLimit(12)
                        Button("Copy Text") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                        }
                    }
                }

                InfoSection(title: "Dates") {
                    date("Added", item.meaningfulDateAdded)
                    date("Opened", item.lastUsed)
                    date("Modified", item.modified)
                }

                if let source = item.downloadSource {
                    InfoSection(title: "Came From") {
                        InfoRow(label: "Source", value: source.name)
                        ForEach(item.whereFroms.prefix(2), id: \.self) { address in
                            if let url = URL(string: address), url.scheme?.hasPrefix("http") == true {
                                Link(url.host ?? address, destination: url).font(.callout).lineLimit(1)
                            }
                        }
                    }
                }

                InfoSection(title: "Where") {
                    Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }

                HStack {
                    Button("Open") { FileActions.open(item) }.keyboardShortcut("o")
                    Button("Show in Finder") { FileActions.reveal(item) }
                }
            }
            .padding()
        }
        .task(id: item.url) { details = await Self.loadDetails(for: item.url) }
    }

    @ViewBuilder private func date(_ label: String, _ date: Date?) -> some View {
        if let date { InfoRow(label: label, value: date.formatted(date: .abbreviated, time: .shortened)) }
    }

    /// Reads media facts from Spotlight off the main thread.
    private static func loadDetails(for url: URL) async -> FileDetails {
        await Task.detached(priority: .userInitiated) {
            let values = NSMetadataItem(url: url)?.values(forAttributes: FileDetails.attributeNames) ?? [:]
            return FileDetails(attributes: values)
        }.value
    }
}

/// A folder's details: how many items, how much space, when, and where.
private struct FolderInspector: View {
    let folder: URL
    @State private var summary: FolderSummary?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(nsImage: TypeIcon.folder).resizable().frame(width: 128, height: 128)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                Text(folder.lastPathComponent).font(.headline).textSelection(.enabled)

                InfoSection(title: "Information") {
                    InfoRow(label: "Kind", value: "Folder")
                    InfoRow(label: "Contains", value: summary.map { Plural.count($0.itemCount, "item") } ?? "Counting…")
                    InfoRow(label: "Size", value: summary.map { ByteFormat.string($0.bytes) } ?? "Measuring…")
                }
                InfoSection(title: "Dates") {
                    if let created = summary?.created {
                        InfoRow(label: "Created", value: created.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let modified = summary?.modified {
                        InfoRow(label: "Modified", value: modified.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                InfoSection(title: "Where") {
                    Text((folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                    Button("Open in Terminal") { DevApps.open(folder, with: DevApps.terminal) }
                }
            }
            .padding()
        }
        // Measuring walks everything inside, so it runs off the main thread.
        .task(id: folder) {
            let folder = folder
            summary = await Task.detached(priority: .userInitiated) { FolderSummary.read(folder) }.value
        }
    }
}

private struct MultipleFilesInspector: View {
    let items: [FileItem]
    var folders: [URL] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: -24) {
                ForEach(folders.prefix(4), id: \.self) { _ in
                    Image(nsImage: TypeIcon.folder).resizable().frame(width: 80, height: 80).shadow(radius: 2)
                }
                ForEach(items.prefix(max(0, 4 - folders.count))) { item in
                    ThumbnailView(url: item.url, side: 80)
                        .shadow(radius: 2)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            Text("\(Plural.count(items.count + folders.count, "item")) selected").font(.headline)
            InfoSection(title: "Information") {
                if !folders.isEmpty { InfoRow(label: "Folders", value: "\(folders.count)") }
                if !items.isEmpty {
                    InfoRow(label: "Files", value: "\(items.count)")
                    InfoRow(label: "Files' size", value: ByteFormat.string(items.totalBytes))
                }
            }
            HStack {
                Button("Open All") { items.forEach(FileActions.open) }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(folders + items.map(\.url))
                }
            }
            Spacer()
        }
        .padding()
    }
}

private struct InfoSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            content
        }
    }
}

private struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.callout)
    }
}
