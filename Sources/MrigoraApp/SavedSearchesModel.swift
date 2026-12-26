import Foundation
import MrigoraCore
import Observation
import SwiftUI

/// Saved searches in the sidebar, kept on this Mac.
@MainActor @Observable
final class SavedSearchesModel {
    static let storeURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mrigora/saved-searches.json")

    private(set) var list: SavedSearchList
    @ObservationIgnored private let persists: Bool

    /// - Parameter persists: false for snapshots and reports, so they never touch saved searches.
    init(persists: Bool = true) {
        self.persists = persists
        list = persists ? SavedSearchList.load(from: Self.storeURL) : SavedSearchList()
    }

    var searches: [SavedSearch] { list.searches }

    func search(_ id: SavedSearch.ID) -> SavedSearch? {
        searches.first { $0.id == id }
    }

    func isSaved(_ text: String) -> Bool { list.contains(text) }

    func save(_ text: String) { update(list.adding(text)) }

    func delete(_ id: SavedSearch.ID) { update(list.removing(id)) }

    private func update(_ newList: SavedSearchList) {
        list = newList
        guard persists else { return }
        do {
            try list.save(to: Self.storeURL)
        } catch {
            NSLog("Mrigora: couldn't save searches: \(error)")
        }
    }
}

/// A saved search, run fresh each time it's opened. Removing a chip
/// changes only this view, not what's saved.
struct SavedSearchView: View {
    let search: SavedSearch
    let index: LibraryIndex
    @State private var text: String

    init(search: SavedSearch, index: LibraryIndex) {
        self.search = search
        self.index = index
        _text = State(initialValue: search.text)
    }

    var body: some View {
        SearchResultsView(text: $text, index: index)
    }
}
