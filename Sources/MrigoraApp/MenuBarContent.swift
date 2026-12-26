import MrigoraCore
import SwiftUI

/// The menu bar popover. Minimal: search, the latest downloads, one storage
/// line and a notice only when something needs the user. Detailed is four
/// panels (MenuBarDetailed.swift): dashboard, search, quick actions and
/// activity. The style is a Setting.
struct MenuBarContent: View {
    static let downloadCount = 3
    static let tintOpacity = 0.06

    let models: AppModels
    /// Snapshots set these, so they never touch the saved setting or real Downloads.
    var styleOverride: MenuBarStyle?
    var downloadsOverride: [FileItem]?
    @AppStorage(MenuBarStyle.key) private var styleValue = MenuBarStyle.minimal.rawValue
    @Environment(\.openWindow) private var openWindow

    var style: MenuBarStyle { styleOverride ?? MenuBarStyle(storedValue: styleValue) }

    private var downloads: [FileItem] { recentDownloads(limit: Self.downloadCount) }

    func recentDownloads(limit: Int) -> [FileItem] {
        if let downloadsOverride { return Array(downloadsOverride.prefix(limit)) }
        guard case .location(let location) = Screen.downloads else { return [] }
        return QuickSearch.recentDownloads(in: models.index.items, downloads: location, limit: limit)
    }

    private var notice: MenuBarNotice? {
        MenuBarNotice.current(lastUndoable: models.activity.log.lastUndoable, storage: models.health.storage)
    }

    var body: some View {
        Group {
            if style == .detailed { detailed } else { minimal }
        }
        // A faint gray wash so the popover stands apart from the menu bar.
        .background(Color.gray.opacity(Self.tintOpacity))
        .onAppear { if style == .detailed { models.health.watch() } }
        .onDisappear { if style == .detailed { models.health.unwatch() } }
    }

    private var minimal: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchField
            recentDownloads
            storageLine
            if let notice { noticeRow(notice) }
            footer
        }
        .padding(12)
        .frame(width: 320)
    }

    var searchField: some View {
        Button { models.quickSearch.show() } label: {
            HStack {
                Image(systemName: "magnifyingglass")
                Text("Search files")
                Spacer()
                Text(QuickSearchController.shortcutLabel).font(.caption)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder var readings: some View {
        let health = models.health
        VStack(alignment: .leading, spacing: 8) {
            if let storage = health.storage, storage.total > 0 {
                let used = 1 - Double(storage.available) / Double(storage.total)
                HStack {
                    Text("Storage").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(ByteFormat.string(storage.available)) free of \(ByteFormat.string(storage.total))")
                        .monospacedDigit()
                }
                .font(.callout)
                ProgressView(value: used).tint(used > 0.9 ? .orange : .accentColor)
            }
            HStack(spacing: 8) {
                tile("CPU", health.hasSampled ? HealthView.percent(health.cpu) : "–")
                tile("Memory", health.memory.map { ByteFormat.memory($0.used) } ?? "–")
                tile("Battery", health.battery.map { "\($0.percent)%" } ?? "–")
            }
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    @ViewBuilder private var recentDownloads: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent downloads").font(.caption).foregroundStyle(.secondary)
            if downloads.isEmpty {
                Text("Nothing downloaded yet").font(.callout).foregroundStyle(.tertiary)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(downloads) { item in
                        DownloadTile(item: item)
                    }
                    ForEach(downloads.count..<Self.downloadCount, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private var storageLine: some View {
        HStack(spacing: 6) {
            if let storage = models.health.storage, style == .minimal {
                Text("\(ByteFormat.string(storage.available)) free").fontWeight(.semibold).monospacedDigit()
            }
            let safe = models.smartClean.safeBytes
            Text(safe > 0 ? "\(ByteFormat.string(safe)) safe to clear" : "Nothing to clear")
                .foregroundStyle(.secondary)
            Spacer()
            Button("Clean") { open(.smartClean) }.controlSize(.small)
        }
        .font(.callout)
        .padding(.top, 10)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder private func noticeRow(_ notice: MenuBarNotice) -> some View {
        HStack {
            switch notice {
            case .undo(let entry):
                Text(entry.summary).lineLimit(1)
                Spacer()
                Button("Undo") { models.activity.undo(entry) }.buttonStyle(.borderless)
            case .lowStorage(let available):
                Text("Only \(ByteFormat.string(available)) left").lineLimit(1)
                Spacer()
                Button("Make space") { open(.smartClean) }.buttonStyle(.borderless)
            }
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 8))
    }

    var footer: some View {
        HStack(spacing: 14) {
            Button("Open Mrigora") { open(nil) }
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }.help("Settings")
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .help("Quit Mrigora")
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.top, 10)
        .overlay(alignment: .top) { Divider() }
    }

    /// Brings up the main window, optionally on a screen.
    func open(_ screen: Screen?) {
        if let screen { models.navigation.screen = screen }
        // Close the popover first so it doesn't sit on top of the window.
        NSApp.windows.filter { $0.className.contains("MenuBarExtra") }.forEach { $0.orderOut(nil) }
        // Reuse the open window; a WindowGroup would otherwise stack copies.
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix(MrigoraApp.mainWindowID) == true && $0.isVisible }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: MrigoraApp.mainWindowID)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// One recent download: click opens it, drag drops it into any app.
struct DownloadTile: View {
    let item: FileItem

    var body: some View {
        VStack(spacing: 3) {
            ThumbnailView(url: item.url, side: 44)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
            Text(item.name).font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .onTapGesture { FileActions.open(item) }
        .dragsFiles { [item.url] }
        .help(item.name)
    }
}

/// Mrigora ▸ Settings (⌘,).
struct SettingsView: View {
    @AppStorage(MenuBarStyle.key) private var styleValue = MenuBarStyle.minimal.rawValue
    @AppStorage(MenuBarReadings.key) private var showsReadings = false
    @AppStorage(MenuBarReading.key) private var chosenReadings = ""

    var body: some View {
        Form {
            Picker("Menu bar", selection: $styleValue) {
                Text("Minimal").tag(MenuBarStyle.minimal.rawValue)
                Text("Detailed").tag(MenuBarStyle.detailed.rawValue)
            }
            .pickerStyle(.radioGroup)
            Text("Minimal shows search, your latest downloads and free space. Detailed shows four panels: a dashboard with CPU, memory and battery, search with recent files, quick actions, and recent activity.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Show live readings next to the menu bar icon", isOn: $showsReadings)
            ForEach(MenuBarReading.allCases) { reading in
                Toggle(reading.settingsName, isOn: Binding(
                    get: { MenuBarReading.load(chosenReadings).contains(reading) },
                    set: { isOn in
                        var set = Set(MenuBarReading.load(chosenReadings))
                        if isOn { set.insert(reading) } else { set.remove(reading) }
                        chosenReadings = MenuBarReading.save(set)
                    }))
                .padding(.leading, 20)
                .disabled(!showsReadings)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
