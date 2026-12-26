import AppKit
import Carbon.HIToolbox
import MrigoraCore
import SwiftUI

/// The floating search panel, opened from anywhere with ⇧⌘Space.
@MainActor
final class QuickSearchController {
    static let shortcutLabel = "⇧⌘Space"
    private static let size = NSSize(width: 640, height: 440)

    private let index: LibraryIndex
    private let hotKey = HotKey()
    private(set) var panel: QuickSearchPanel?
    private(set) var isHotKeyRegistered = false

    init(index: LibraryIndex) {
        self.index = index
    }

    func registerHotKey() {
        guard !isHotKeyRegistered else { return }
        isHotKeyRegistered = hotKey.register(keyCode: kVK_Space, modifiers: cmdKey | shiftKey) { [weak self] in
            self?.toggle()
        }
    }

    func toggle() {
        if panel?.isVisible == true { close() } else { show() }
    }

    func show(query: String = "") {
        let panel = panel ?? makePanel()
        panel.contentView = NSHostingView(rootView: QuickSearchView(index: index, initialQuery: query) { [weak self] in
            self?.close()
        })
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        panel.makeKey()
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> QuickSearchPanel {
        let panel = QuickSearchPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }
}

/// A borderless panel that can still take typing, and hides when you click away.
final class QuickSearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }
}

struct QuickSearchView: View {
    let index: LibraryIndex
    let close: () -> Void
    @State private var query: String
    @State private var highlighted = 0
    @FocusState private var isFocused: Bool

    init(index: LibraryIndex, initialQuery: String = "", close: @escaping () -> Void) {
        self.index = index
        self.close = close
        _query = State(initialValue: initialQuery)
    }

    private var results: [FileItem] {
        QuickSearch.results(for: query, in: index.items) { index.recognizedText.text(for: $0) }
    }

    var body: some View {
        let results = results
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                TextField("Search your files", text: $query)
                    .textFieldStyle(.plain).font(.title2)
                    .focused($isFocused)
                    .onSubmit { open(results, revealing: false) }
            }
            .padding(16)
            if !results.isEmpty {
                Divider()
                VStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { offset, item in
                        QuickSearchRow(item: item, isHighlighted: offset == highlighted)
                            .onTapGesture { highlighted = offset; open(results, revealing: false) }
                    }
                }
                .padding(8)
                Divider()
                Text("Return to open · ⌘Return to show in Finder · Esc to close")
                    .font(.caption).foregroundStyle(.secondary).padding(8)
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Divider()
                Text("No matches").foregroundStyle(.secondary).padding(20)
            }
        }
        .frame(width: 640)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.1)))
        .frame(maxHeight: .infinity, alignment: .top)
        // Focusing on appear is too early: the panel isn't the key window yet.
        .task {
            try? await Task.sleep(for: .milliseconds(80))
            isFocused = true
        }
        .onChange(of: query) { highlighted = 0 }
        .onKeyPress(.downArrow) { move(1, count: results.count) }
        .onKeyPress(.upArrow) { move(-1, count: results.count) }
        .onKeyPress(.escape) { close(); return .handled }
        .background {
            Button("Show in Finder") { open(results, revealing: true) }
                .keyboardShortcut(.return, modifiers: .command).hidden()
        }
    }

    private func move(_ step: Int, count: Int) -> KeyPress.Result {
        guard count > 0 else { return .ignored }
        highlighted = min(max(highlighted + step, 0), count - 1)
        return .handled
    }

    private func open(_ results: [FileItem], revealing: Bool) {
        guard results.indices.contains(highlighted) else { return }
        let item = results[highlighted]
        if revealing { FileActions.reveal(item) } else { FileActions.open(item) }
        close()
    }
}

private struct QuickSearchRow: View {
    let item: FileItem
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(url: item.url, side: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption).lineLimit(1).truncationMode(.head)
                    .foregroundStyle(isHighlighted ? .white.opacity(0.8) : .secondary)
            }
            Spacer()
            Text(item.relevantDate.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "")
                .font(.caption).monospacedDigit()
                .foregroundStyle(isHighlighted ? .white.opacity(0.8) : .secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .foregroundStyle(isHighlighted ? .white : .primary)
        .background(isHighlighted ? Color.accentColor : .clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
    }
}
