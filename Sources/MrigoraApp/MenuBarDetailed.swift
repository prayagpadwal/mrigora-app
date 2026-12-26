import MrigoraCore
import SwiftUI

/// The Detailed menu bar popover: four panels. A mini dashboard (storage,
/// CPU, memory, battery, what's safe to clear), search with recent
/// downloads, quick actions, and an activity feed.
extension MenuBarContent {
    static let detailedDownloadCount = 4

    var detailed: some View {
        VStack(spacing: 12) {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    MenuBarPanel(title: "Mini dashboard") { dashboard }
                    MenuBarPanel(title: "Search") { searchPanel }
                }
                GridRow {
                    MenuBarPanel(title: "Quick actions") { quickActions }
                    MenuBarPanel(title: "Activity") { activityFeed }
                }
            }
            footer
        }
        .padding(12)
        .frame(width: 640)
    }

    @ViewBuilder private var dashboard: some View {
        readings
        let safe = models.smartClean.safeBytes
        HStack {
            Text(safe > 0 ? "\(ByteFormat.string(safe)) safe to clear" : "Nothing to clear")
                .foregroundStyle(safe > 0 ? .green : .secondary)
            Spacer()
            Button("Clean") { open(.smartClean) }.controlSize(.small)
        }
        .font(.callout)
        .padding(8)
        .background((safe > 0 ? Color.green : Color.secondary).opacity(0.12), in: .rect(cornerRadius: 8))
    }

    @ViewBuilder private var searchPanel: some View {
        searchField
        Text("Recent").font(.caption).foregroundStyle(.secondary)
        let recent = recentDownloads(limit: Self.detailedDownloadCount)
        if recent.isEmpty {
            Text("Nothing downloaded yet").font(.callout).foregroundStyle(.tertiary)
        } else {
            HStack(alignment: .top, spacing: 8) {
                ForEach(recent) { DownloadTile(item: $0) }
                ForEach(recent.count..<Self.detailedDownloadCount, id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
            Text("Drag a thumbnail into any app").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var quickActions: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            QuickAction(title: "Search", symbol: "magnifyingglass") { models.quickSearch.show() }
            QuickAction(title: "Smart Clean", symbol: "sparkles") { open(.smartClean) }
            QuickAction(title: "Tidy Desktop", symbol: "wand.and.stars") { open(.tidyUp) }
            QuickAction(title: "Downloads", symbol: "arrow.down.circle") { open(.downloads) }
            QuickAction(title: "Mac Health", symbol: "heart.text.square") { open(.health) }
            QuickAction(title: "Undo last", symbol: "arrow.uturn.backward") { models.activity.undoLast() }
        }
    }

    @ViewBuilder private var activityFeed: some View {
        let feed = MenuBarFeed.items(downloads: recentDownloads(limit: MenuBarFeed.limit),
                                     activity: models.activity.log.entries, storage: models.health.storage)
        if feed.isEmpty {
            Text("Nothing new yet").font(.callout).foregroundStyle(.tertiary)
        }
        VStack(spacing: 0) {
            ForEach(Array(feed.enumerated()), id: \.offset) { index, item in
                if index > 0 { Divider() }
                feedRow(item).padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder private func feedRow(_ item: MenuBarFeed.Item) -> some View {
        HStack {
            switch item {
            case .download(let file):
                Text("New download: \(file.name)").lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(Self.ago(file.dateAdded ?? file.relevantDate)).foregroundStyle(.tertiary)
            case .activity(let entry, let canUndo):
                Text(entry.summary).lineLimit(1)
                Spacer()
                if canUndo {
                    Button("Undo") { models.activity.undo(entry) }.buttonStyle(.borderless)
                } else {
                    Text(Self.ago(entry.date)).foregroundStyle(.tertiary)
                }
            case .lowStorage(let available):
                Text("Only \(ByteFormat.string(available)) free").lineLimit(1)
                Spacer()
                Button("Fix") { open(.smartClean) }.buttonStyle(.borderless).foregroundStyle(.orange)
            }
        }
        .font(.callout)
    }

    /// "2m", "3h", "4d": short enough for a menu bar row.
    static func ago(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let minutes = max(Int(now.timeIntervalSince(date) / 60), 0)
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 24 * 60 { return "\(minutes / 60)h" }
        return "\(minutes / (24 * 60))d"
    }
}

/// One of the Detailed popover's four cards.
private struct MenuBarPanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background.opacity(0.6), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }
}

private struct QuickAction: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 9)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .font(.callout)
    }
}
