import MrigoraCore
import SwiftUI

/// The Home screen: what's on this Mac, what can go, and where it came from.
struct DashboardView: View {
    let models: AppModels
    let open: (Screen) -> Void
    /// The tile clicked once; a double-click opens it.
    @State private var selectedTile: String?

    private var stats: LibraryStats { models.index.stats }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                greeting
                librarySection
                cleanUpSection
                if !stats.sources.isEmpty { sourcesSection }
            }
            .padding(28)
        }
        .task { await scanDeveloperJunkOnce() }
    }

    private var greeting: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.greeting(for: Date())).font(.largeTitle.weight(.semibold))
                Text(models.index.isLoading && stats.fileCount == 0
                     ? "Reading your library…"
                     : "\(stats.fileCount.formatted()) files · \(ByteFormat.string(stats.totalBytes)) on this Mac")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Library", detail: "\(FileCategory.allCases.count)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16)], spacing: 16) {
                ForEach(stats.shelves) { shelf in
                    let id = "shelf-\(shelf.category.rawValue)"
                    ShelfCard(shelf: shelf)
                        .opensOnDoubleClick(isSelected: selectedTile == id, select: { selectedTile = id },
                                            open: { open(.category(shelf.category)) })
                }
            }
        }
    }

    private var cleanUpSection: some View {
        let devBytes = CleanupSummary(projects: models.projects.projects, caches: models.caches.entries).totalBytes
        let tints: [CleanupList: Color] = [
            .forgottenDownloads: .blue, .oldScreenshots: .pink, .oldInstallers: .brown,
            .bigOldVideos: .orange, .unusedApps: .indigo,
        ]
        let listCards = CleanupList.allCases.map { list in
            let files = list.items(in: stats)
            return (list.title, list.symbol, files.totalBytes, Plural.count(files.count, "item"),
                    Screen.cleanupList(list), tints[list] ?? .gray)
        }
        let duplicates = models.duplicates
        let cards: [(String, String, Int64, String, Screen, Color)] = listCards + [
            ("Duplicates", "doc.on.doc", duplicates.reclaimableBytes,
             Plural.count(duplicates.extraCount, "copy", plural: "copies"), .duplicates, .purple),
            ("Developer Junk", "hammer", devBytes, "Code and caches", .cleanUp, .green),
        ]
        let reclaimable = stats.reclaimableBytes(including: duplicates.groups.flatMap(\.extras)) + devBytes

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Make Space", detail: nil)
                if reclaimable > 0 {
                    Text("\(ByteFormat.string(reclaimable)) to reclaim")
                        .font(.callout.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(.green.gradient, in: .capsule)
                }
                Spacer()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16)], spacing: 16) {
                ForEach(cards, id: \.0) { card in
                    let id = "cleanup-\(card.0)"
                    CleanupCard(title: card.0, symbol: card.1, bytes: card.2, detail: card.3, tint: card.5)
                        .opensOnDoubleClick(isSelected: selectedTile == id, select: { selectedTile = id },
                                            open: { open(card.4) })
                }
            }
        }
    }

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Download Sources", detail: stats.sources.count.formatted())
                Spacer()
                SeeAll { open(.downloadedFrom) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                ForEach(stats.sources.prefix(8)) { summary in
                    let id = "source-\(summary.source.name)"
                    SourceCard(summary: summary)
                        .opensOnDoubleClick(isSelected: selectedTile == id, select: { selectedTile = id },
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

    static func greeting(for date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}

// MARK: - Cards

private struct ShelfCard: View {
    let shelf: LibraryStats.Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: shelf.category.symbol)
                    .font(.title3).foregroundStyle(shelf.category.tint)
                    .frame(width: 38, height: 38)
                    .background(shelf.category.tint.opacity(0.15), in: .circle)
                Spacer()
                PreviewStack(items: shelf.previews, extra: shelf.count - shelf.previews.count)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(shelf.category.title).font(.title3.weight(.semibold))
                Text([Plural.count(shelf.count, "item"), shelf.bytes > 0 ? ByteFormat.string(shelf.bytes) : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [shelf.category.tint.opacity(0.16), shelf.category.tint.opacity(0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(shelf.category.tint.opacity(0.18)))
        .contentShape(.rect(cornerRadius: 16))
    }
}

private struct CleanupCard: View {
    let title: String
    let symbol: String
    let bytes: Int64
    let detail: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: .circle)
            Text(title).font(.callout).foregroundStyle(.secondary)
            HStack(alignment: .lastTextBaseline) {
                Text(ByteFormat.string(bytes)).font(.title.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.08)))
        .contentShape(.rect(cornerRadius: 16))
    }
}

struct SourceCard: View {
    let summary: LibraryStats.SourceSummary

    var body: some View {
        HStack(spacing: 12) {
            Text(String(summary.source.name.prefix(1)).uppercased())
                .font(.headline).foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Self.color(for: summary.source.name).gradient, in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.source.name).font(.callout.weight(.semibold)).lineLimit(1)
                Text("\(Plural.count(summary.count, "file")) · \(ByteFormat.string(summary.bytes))")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.background, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
        .contentShape(.rect(cornerRadius: 12))
    }

    /// A stable colour per source name.
    static func color(for name: String) -> Color {
        let palette: [Color] = [.indigo, .teal, .orange, .pink, .blue, .green, .purple, .red]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return palette[hash % palette.count]
    }
}

/// Up to three overlapping thumbnails plus a "+N" chip.
private struct PreviewStack: View {
    let items: [FileItem]
    let extra: Int

    var body: some View {
        HStack(spacing: -10) {
            ForEach(items) { item in
                ThumbnailView(url: item.url, side: 30)
                    .frame(width: 30, height: 30)
                    .clipShape(.circle)
                    .overlay(Circle().strokeBorder(.background, lineWidth: 2))
            }
            if extra > 0 {
                Text("+\(min(extra, 99))")
                    .font(.caption2.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(.background, in: .circle)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
            }
        }
    }
}

private struct SectionTitle: View {
    let title: String
    let detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.title2.weight(.semibold))
            if let detail { CountPill(text: detail) }
        }
    }
}

private struct SeeAll: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label("All sources", systemImage: "arrow.right").labelStyle(.titleAndIcon) }
            .buttonStyle(.link)
    }
}

/// Every download source as a grid of cards.
struct SourcesView: View {
    let sources: [LibraryStats.SourceSummary]
    let open: (Screen) -> Void
    @State private var selectedTile: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Download Sources").font(.largeTitle.weight(.semibold))
                    CountPill(text: sources.count.formatted())
                }
                if sources.isEmpty {
                    ContentUnavailableView("No downloads yet", systemImage: "arrow.down.circle",
                                           description: Text("Files you download from the web show up here."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    ForEach(sources) { summary in
                        let id = summary.source.name
                        SourceCard(summary: summary)
                            .opensOnDoubleClick(isSelected: selectedTile == id, select: { selectedTile = id },
                                                open: { open(.source(summary.source.name)) })
                    }
                }
            }
            .padding(24)
        }
    }
}
