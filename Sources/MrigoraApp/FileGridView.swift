import MrigoraCore
import QuickLook
import SwiftUI

/// A titled grid of file cards with big thumbnails, with Sort and Kind menus.
struct FileGridView: View {
    let title: String
    let symbol: String
    let items: [FileItem]
    let isLoading: Bool
    @State private var sort = FileSort.newest
    /// Only this kind ("PDF"), or nil for all.
    @State private var kind: String?

    var body: some View {
        let shown = sort.apply(KindFilter.apply(kind, to: items))
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(shown)
                FileGrid(items: shown, isLoading: isLoading, emptySymbol: symbol,
                         emptyMessage: kind == nil ? "Matching files will show up here." : "No \(kind ?? "") files here.")
            }
            .padding(24)
        }
    }

    private func header(_ shown: [FileItem]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.largeTitle.weight(.semibold))
            CountPill(text: shown.count.formatted())
            Spacer()
            Text(ByteFormat.string(shown.totalBytes)).foregroundStyle(.secondary).monospacedDigit()
            kindMenu
            Picker("Sort", selection: $sort) {
                ForEach(FileSort.allCases) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
        }
    }

    /// Only kinds on this shelf, most common first; hidden when there's just one.
    @ViewBuilder private var kindMenu: some View {
        let kinds = KindFilter.kinds(in: items)
        if kinds.count > 1 || kind != nil {
            Picker("Kind", selection: $kind) {
                Text("All Kinds").tag(String?.none)
                Divider()
                ForEach(kinds) { Text("\($0.name) (\($0.count))").tag(Optional($0.name)) }
            }
            .fixedSize()
        }
    }
}

/// The files themselves as a card grid or a list, with selection, Quick
/// Look on Space and arrow-key movement. Capped for speed.
struct FileGrid: View {
    static let maxShown = 3_000
    private static let baseCardWidth = 190.0
    private var cardWidth: Double { Self.baseCardWidth * selection.cardScale }
    private static let spacing = 16.0

    let items: [FileItem]
    let isLoading: Bool
    let emptySymbol: String
    let emptyMessage: String
    @Environment(Selection.self) private var selection
    @Environment(FileOps.self) private var fileOps: FileOps?
    @State private var width = 0.0
    @FocusState private var isFocused: Bool

    private var shown: [FileItem] { Array(items.prefix(Self.maxShown)) }

    var body: some View {
        if isLoading && items.isEmpty {
            ProgressView("Reading your library…").frame(maxWidth: .infinity, minHeight: 300)
        } else if items.isEmpty {
            ContentUnavailableView("Nothing here", systemImage: emptySymbol, description: Text(emptyMessage))
                .frame(minHeight: 300)
        } else {
            ScrollViewReader { proxy in
                Group {
                    if selection.viewMode == .grid { grid } else { list }
                }
                .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
                .focusable()
                .focused($isFocused)
                .focusEffectDisabled()
                .onKeyPress(.space) { selection.toggleQuickLook(); return .handled }
                // Return renames the one selected file, as in Finder (⌘O opens).
                .onKeyPress(.return) { renameSelection() }
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    move(press.key, proxy: proxy)
                    return .handled
                }
                .quickLookPreview(Bindable(selection).quickLookURL, in: shown.map(\.url))
                .onAppear { selection.visible = shown.map(\.url) }
                .onChange(of: shown.map(\.url)) { _, urls in selection.visible = urls }
            }
            if items.count > Self.maxShown {
                Text("Showing the newest \(Self.maxShown.formatted()) of \(items.count.formatted()).")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: cardWidth), spacing: Self.spacing, alignment: .top)],
                  spacing: Self.spacing) {
            ForEach(shown) { item in
                FileCard(item: item, isSelected: selection.selected.contains(item.url), scale: selection.cardScale)
                    .id(item.url)
                    .modifier(FileInteractions(item: item, items: shown, focus: { isFocused = true }))
            }
        }
    }

    private var list: some View {
        LazyVStack(spacing: 2) {
            ForEach(shown) { item in
                FileRow(item: item, isSelected: selection.selected.contains(item.url))
                    .id(item.url)
                    .modifier(FileInteractions(item: item, items: shown, focus: { isFocused = true }))
            }
        }
    }

    private var columns: Int {
        selection.viewMode == .list
            ? 1 : GridNavigation.columns(fitting: width, minimumItemWidth: cardWidth, spacing: Self.spacing)
    }

    private func move(_ key: KeyEquivalent, proxy: ScrollViewProxy) {
        let direction: GridNavigation.Direction = switch key {
        case .leftArrow: .left
        case .rightArrow: .right
        case .upArrow: .up
        default: .down
        }
        let current = selection.focused.flatMap { url in shown.firstIndex { $0.url == url } }
        guard let next = GridNavigation.index(after: current, moving: direction, columns: columns,
                                              count: shown.count)
        else { return }
        let url = shown[next].url
        selection.select(url)
        if selection.quickLookURL != nil { selection.quickLookURL = url }
        proxy.scrollTo(url)
    }

    private func renameSelection() -> KeyPress.Result {
        guard fileOps?.renaming == nil, selection.selected.count == 1, let url = selection.selected.first else {
            return .ignored
        }
        fileOps?.beginRename(url)
        return .handled
    }
}

/// Click, double-click, drag and the context menu, shared by cards and rows.
private struct FileInteractions: ViewModifier {
    let item: FileItem
    let items: [FileItem]
    let focus: () -> Void
    @Environment(Selection.self) private var selection
    @Environment(ActivityModel.self) private var activity
    @Environment(FileOps.self) private var fileOps: FileOps?
    @Environment(LibraryIndex.self) private var index: LibraryIndex?

    func body(content: Content) -> some View {
        content
            .onClicks(single: {
                          let wasOnly = selection.selected == [item.url]
                          selection.click(item.url, in: items.map(\.url))
                          focus()
                          fileOps?.slowClick(item.url, selection: selection, wasOnlySelection: wasOnly)
                      },
                      double: { fileOps?.cancelScheduledRename(); FileActions.open(item) })
            .contextMenu {
                let targets = selection.targets(for: item, in: items)
                ItemMenu(targets: targets.map(\.url), clicked: item.url, isFolder: false) {
                    targets.forEach(FileActions.open)
                }
                let texts = targets.compactMap { index?.recognizedText.text(for: $0) }
                if !texts.isEmpty {
                    Button("Copy Text") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(texts.joined(separator: "\n\n"), forType: .string)
                    }
                    .help("The words Mrigora read in this image")
                }
            }
    }
}

/// One file as a compact row in list view.
private struct FileRow: View {
    let item: FileItem
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(url: item.url, side: 32)
            RenamableName(url: item.url)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.url.pathExtension.uppercased()).foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
            Text(item.bytes > 0 ? ByteFormat.string(item.bytes) : "–")
                .foregroundStyle(.secondary).monospacedDigit().frame(width: 80, alignment: .trailing)
            Text(item.relevantDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "–")
                .foregroundStyle(.secondary).monospacedDigit().frame(width: 170, alignment: .trailing)
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .foregroundStyle(isSelected ? .white : .primary)
        .background(isSelected ? Color.accentColor : .clear, in: .rect(cornerRadius: 6))
        .contentShape(.rect)
        .modifier(SelectionDragItem(url: item.url))
    }
}

/// One file: a large preview, a kind-and-size badge, name and date.
struct FileCard: View {
    let item: FileItem
    var isSelected = false
    /// 1 is the standard size; ⌘+ and ⌘− change it.
    var scale = CardScale.standard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                ThumbnailView(url: item.url, side: 120 * scale)
                    .frame(maxWidth: .infinity, minHeight: 150 * scale, maxHeight: 150 * scale)
                    .background(.quaternary.opacity(0.35))
                KindBadge(item: item).padding(8)
            }
            VStack(alignment: .leading, spacing: 3) {
                RenamableName(url: item.url, font: .callout.weight(.medium))
                Text(item.relevantDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? " ")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(10)
        }
        .background(.background, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                              lineWidth: isSelected ? 2 : 1)
        }
        .clipShape(.rect(cornerRadius: 12))
        .contentShape(.rect(cornerRadius: 12))
        .modifier(SelectionDragItem(url: item.url))
    }
}

private struct KindBadge: View {
    let item: FileItem

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(item.category?.tint ?? .gray).frame(width: 6, height: 6)
            Text(label).font(.caption2.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(.regularMaterial, in: .capsule)
    }

    private var label: String {
        let kind = item.url.pathExtension.isEmpty ? (item.category?.title ?? "File") : item.url.pathExtension.uppercased()
        return item.bytes > 0 ? "\(kind) · \(ByteFormat.string(item.bytes))" : kind
    }
}

struct CountPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout.weight(.medium)).monospacedDigit()
            .padding(.horizontal, 9).padding(.vertical, 2)
            .background(.quaternary, in: .capsule)
    }
}

extension FileCategory {
    var tint: Color {
        switch self {
        case .images: .indigo
        case .videos: .blue
        case .music: .pink
        case .documents: .teal
        case .archives: .orange
        case .apps: .purple
        }
    }
}

extension View {
    /// One click acts at once and a double-click also opens, like Finder.
    /// Two `onTapGesture` handlers instead make every single click wait out
    /// the double-click time (about a third of a second) before reacting.
    func onClicks(single: @escaping () -> Void, double: @escaping () -> Void) -> some View {
        onTapGesture(perform: single)
            .simultaneousGesture(TapGesture(count: 2).onEnded(double))
    }
}
