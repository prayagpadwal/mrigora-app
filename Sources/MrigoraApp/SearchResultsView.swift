import MrigoraCore
import SwiftUI

/// Results for a plain-English search, with the parsed meaning shown as
/// chips the user can remove.
struct SearchResultsView: View {
    /// The search field's text; removing a chip rewrites it.
    @Binding var text: String
    let index: LibraryIndex
    @State private var sort = FileSort.newest
    @State private var contentPaths: Set<String> = []
    @Environment(SavedSearchesModel.self) private var savedSearches: SavedSearchesModel?

    private var query: SearchQuery { SearchQuery(parsing: text) }

    @ViewBuilder private var saveButton: some View {
        if let savedSearches {
            let isSaved = savedSearches.isSaved(text)
            Button {
                savedSearches.save(text)
            } label: {
                Label(isSaved ? "Saved" : "Save Search", systemImage: isSaved ? "checkmark" : "plus.magnifyingglass")
            }
            .controlSize(.small)
            .disabled(isSaved)
            .help("Keep this search in the sidebar; it runs again each time you open it")
        }
    }

    var body: some View {
        let query = query
        let results = sorted(index.search(query, contentPaths: contentPaths))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(count: results.count, bytes: results.totalBytes)
                understoodAs(query)
                FileGrid(items: results, isLoading: index.isLoading, emptySymbol: "magnifyingglass",
                         emptyMessage: "No files match. Try removing a chip.")
            }
            .padding(24)
        }
        .task(id: query.terms) {
            // A short pause so typing doesn't start a Spotlight query per letter.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            contentPaths = await ContentSearch.paths(containing: query.terms)
        }
    }

    private func header(count: Int, bytes: Int64) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Results for “\(text)”").font(.largeTitle.weight(.semibold)).lineLimit(1)
                HStack(spacing: 10) {
                    Text("\(Plural.count(count, "match", plural: "matches")) · \(ByteFormat.string(bytes))")
                        .foregroundStyle(.secondary).monospacedDigit()
                    saveButton
                }
            }
            Spacer()
            Picker("Sort", selection: $sort) {
                ForEach(FileSort.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    @ViewBuilder private func understoodAs(_ query: SearchQuery) -> some View {
        if !query.chips.isEmpty {
            HStack(spacing: 8) {
                Label("Looking for", systemImage: "sparkles")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(query.chips) { chip in
                    Button { text = query.removing(chip).phrase } label: {
                        HStack(spacing: 4) {
                            Text(chip.label)
                            Image(systemName: "xmark").font(.caption2.weight(.bold)).opacity(0.6)
                        }
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.14), in: .capsule)
                        .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.25)))
                    }
                    .buttonStyle(.plain)
                    .help("Remove “\(chip.label)” from the search")
                }
            }
        }
    }

    private func sorted(_ items: [FileItem]) -> [FileItem] {
        sort.apply(items)
    }
}
