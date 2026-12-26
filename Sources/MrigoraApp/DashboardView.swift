import MrigoraCore
import SwiftUI

/// The Home screen: how storage splits by kind, what could go, and where
/// downloads came from. Three panels of rows; every row opens its list.
struct DashboardView: View {
    private static let shownSources = 6
    private static let twoColumns = Array(repeating: GridItem(.flexible(), spacing: 24), count: 2)

    let models: AppModels
    let open: (Screen) -> Void
    /// The row clicked once; a double-click opens it.
    @State private var selectedRow: String?

    private var stats: LibraryStats { models.index.stats }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                storagePanel
                spacePanel
                if !stats.sources.isEmpty { sourcesPanel }
            }
            .padding(24)
        }
        .task { await scanDeveloperJunkOnce() }
    }

    // MARK: Storage by kind

    private var storagePanel: some View {
        Panel {
            HStack(alignment: .firstTextBaseline) {
                Text(ByteFormat.string(stats.totalBytes))
                    .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(models.index.isLoading && stats.fileCount == 0
                     ? "Reading your library…" : "in \(Plural.count(stats.fileCount, "file"))")
                    .font(.title3).foregroundStyle(.secondary)
            }
            StorageBar(stats: stats)
            VStack(spacing: 0) {
                ForEach(stats.shelves) { shelf in
                    let id = "kind-\(shelf.category.rawValue)"
                    KindRow(shelf: shelf, share: stats.share(ofBytes: shelf.bytes))
                        .opensOnDoubleClick(isSelected: selectedRow == id, cornerRadius: 8,
                                            select: { selectedRow = id },
                                            open: { open(.category(shelf.category)) })
                }
            }
        }
    }

    // MARK: Make Space

    private struct SpaceEntry: Identifiable {
        let title: String
        let symbol: String
        let bytes: Int64
        let detail: String
        let screen: Screen
        var id: String { title }
    }

    private var developerJunkBytes: Int64 {
        CleanupSummary(projects: models.projects.projects, caches: models.caches.entries).totalBytes
    }

    /// Only lists that have something in them, largest first.
    private var spaceEntries: [SpaceEntry] {
        let lists = CleanupList.allCases.map { list in
            let files = list.items(in: stats)
            return SpaceEntry(title: list.title, symbol: list.symbol, bytes: files.totalBytes,
                              detail: Plural.count(files.count, "item"), screen: .cleanupList(list))
        }
        let duplicates = models.duplicates
        let others = [
            SpaceEntry(title: Screen.duplicates.title, symbol: Screen.duplicates.symbol,
                       bytes: duplicates.reclaimableBytes,
                       detail: Plural.count(duplicates.extraCount, "copy", plural: "copies"), screen: .duplicates),
            SpaceEntry(title: Screen.cleanUp.title, symbol: Screen.cleanUp.symbol, bytes: developerJunkBytes,
                       detail: "Code and caches", screen: .cleanUp),
        ]
        return (lists + others).filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
    }

    private var spacePanel: some View {
        let entries = spaceEntries
        let total = stats.reclaimableBytes(including: models.duplicates.groups.flatMap(\.extras)) + developerJunkBytes
        return Panel {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make Space").font(.title3.weight(.semibold))
                    Text(entries.isEmpty ? "Nothing to clear right now."
                         : "\(ByteFormat.string(total)) could go. You decide what does.")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button("Open Smart Clean") { open(.smartClean) }
            }
            if !entries.isEmpty {
                LazyVGrid(columns: Self.twoColumns, spacing: 0) {
                    ForEach(entries) { entry in
                        let id = "space-\(entry.id)"
                        SummaryRow(title: entry.title, detail: entry.detail, bytes: entry.bytes) {
                            Image(systemName: entry.symbol).foregroundStyle(.secondary)
                        }
                        .opensOnDoubleClick(isSelected: selectedRow == id, cornerRadius: 8,
                                            select: { selectedRow = id }, open: { open(entry.screen) })
                    }
                }
            }
        }
    }

    // MARK: Download sources

    private var sourcesPanel: some View {
        Panel {
            HStack {
                Text("Where Downloads Came From").font(.title3.weight(.semibold))
                Spacer()
                Button("All \(Plural.count(stats.sources.count, "Source"))") { open(.downloadedFrom) }
            }
            LazyVGrid(columns: Self.twoColumns, spacing: 0) {
                ForEach(stats.sources.prefix(Self.shownSources)) { summary in
                    let id = "source-\(summary.source.name)"
                    SourceRow(summary: summary)
                        .opensOnDoubleClick(isSelected: selectedRow == id, cornerRadius: 8,
                                            select: { selectedRow = id },
                                            open: { open(.source(summary.source.name)) })
                }
            }
        }
    }

    private func scanDeveloperJunkOnce() async {
        guard models.projects.phase == .idle, models.caches.phase == .idle else { return }
        async let projectScan: Void = models.projects.scan(roots: ProjectRoots.existing())
        async let cacheScan: Void = models.caches.refresh()
        _ = await (projectScan, cacheScan)
    }
}

// MARK: - Parts

private struct Panel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// The whole Library as one bar, a segment per kind.
private struct StorageBar: View {
    let stats: LibraryStats

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(stats.shelves) { shelf in
                    shelf.category.tint.frame(width: proxy.size.width * stats.share(ofBytes: shelf.bytes))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 14)
        .background(.quaternary)
        .clipShape(.rect(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}

/// One kind of file: its colour in the bar, newest files, count and size.
private struct KindRow: View {
    let shelf: LibraryStats.Shelf
    let share: Double

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(shelf.category.tint).frame(width: 12, height: 12)
            Text(shelf.category.title).fontWeight(.medium)
            Spacer()
            HStack(spacing: 4) {
                ForEach(shelf.previews) { item in
                    ThumbnailView(url: item.url, side: 24)
                        .frame(width: 24, height: 24)
                        .clipShape(.rect(cornerRadius: 4))
                }
            }
            Text(Plural.count(shelf.count, "file")).foregroundStyle(.secondary)
                .frame(width: 90, alignment: .trailing)
            Text(share.formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)
            Text(shelf.bytes > 0 ? ByteFormat.string(shelf.bytes) : "–").fontWeight(.medium)
                .frame(width: 90, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 7)
    }
}

/// An icon, a title with a detail beside it, and a size at the end.
private struct SummaryRow<Icon: View>: View {
    let title: String
    let detail: String
    let bytes: Int64
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 24, height: 24)
            Text(title).lineLimit(1)
            Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text(ByteFormat.string(bytes)).fontWeight(.medium).fixedSize()
        }
        .monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 6)
    }
}

private struct SourceRow: View {
    let summary: LibraryStats.SourceSummary

    var body: some View {
        SummaryRow(title: summary.source.name, detail: Plural.count(summary.count, "file"), bytes: summary.bytes) {
            Text(String(summary.source.name.prefix(1)).uppercased())
                .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .background(.quaternary, in: .rect(cornerRadius: 5))
        }
    }
}

/// Every download source, most files first.
struct SourcesView: View {
    let sources: [LibraryStats.SourceSummary]
    let open: (Screen) -> Void
    @State private var selectedRow: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(Screen.downloadedFrom.title).font(.largeTitle.weight(.semibold))
                if sources.isEmpty {
                    ContentUnavailableView("No downloads yet", systemImage: "arrow.down.circle",
                                           description: Text("Files you download from the web show up here."))
                } else {
                    Panel {
                        LazyVStack(spacing: 0) {
                            ForEach(sources) { summary in
                                let id = summary.source.name
                                SourceRow(summary: summary)
                                    .opensOnDoubleClick(isSelected: selectedRow == id, cornerRadius: 8,
                                                        select: { selectedRow = id },
                                                        open: { open(.source(summary.source.name)) })
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}
