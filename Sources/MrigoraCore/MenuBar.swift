import Foundation

/// How much the menu bar popover shows; chosen in Settings.
public enum MenuBarStyle: String, CaseIterable, Sendable {
    /// Search, the latest downloads, one storage line.
    case minimal
    /// Minimal plus a storage bar and live CPU, memory and battery.
    case detailed

    public static let key = "menuBarStyle"

    /// Anything unknown, or nothing saved yet, is minimal.
    public init(storedValue: String?) {
        self = storedValue.flatMap(MenuBarStyle.init(rawValue:)) ?? .minimal
    }
}

/// The one thing the menu bar popover asks the user about, if anything.
public enum MenuBarNotice: Equatable, Sendable {
    case undo(ActivityEntry)
    case lowStorage(available: Int64)

    /// A move stays undoable from the menu bar for this long.
    public static let undoWindow: TimeInterval = 60 * 60
    /// Below this share of the disk free, the popover warns.
    public static let lowStorageFraction = 0.1

    /// A recent move to undo comes first, then a nearly full disk.
    public static func current(
        lastUndoable: ActivityEntry?, storage: (available: Int64, total: Int64)?, now: Date = Date()
    ) -> MenuBarNotice? {
        if let entry = lastUndoable, now.timeIntervalSince(entry.date) <= undoWindow {
            return .undo(entry)
        }
        if let storage, storage.total > 0,
           Double(storage.available) / Double(storage.total) < lowStorageFraction {
            return .lowStorage(available: storage.available)
        }
        return nil
    }
}

/// The detailed popover's activity feed: new downloads and what Mrigora
/// moved, newest first, with a nearly full disk on top.
public enum MenuBarFeed {
    public static let limit = 4

    public enum Item: Equatable, Sendable {
        case download(FileItem)
        /// Only the newest move that hasn't been undone can be undone from here.
        case activity(ActivityEntry, canUndo: Bool)
        case lowStorage(available: Int64)
    }

    /// `activity` is newest first, as the Activity log keeps it.
    public static func items(
        downloads: [FileItem], activity: [ActivityEntry], storage: (available: Int64, total: Int64)?,
        now: Date = Date()
    ) -> [Item] {
        let moves = activity.filter { !$0.isUndone && !$0.items.isEmpty }
        let dated: [(Date, Item)] =
            downloads.map { ($0.dateAdded ?? $0.relevantDate ?? .distantPast, .download($0)) }
            + moves.enumerated().map { index, entry in (entry.date, .activity(entry, canUndo: index == 0)) }
        let warning: [Item] = if case .lowStorage(let available)? = MenuBarNotice.current(
            lastUndoable: nil, storage: storage, now: now) { [.lowStorage(available: available)] } else { [] }
        return Array((warning + dated.sorted { $0.0 > $1.0 }.map(\.1)).prefix(limit))
    }
}

/// One live reading that can sit beside Mrigora's icon in the menu bar.
public enum MenuBarReading: String, CaseIterable, Sendable, Identifiable {
    case processor, memory, network, battery

    public static let key = "menuBarReadingKinds"
    private static let defaults: [MenuBarReading] = [.processor, .memory]
    private static let kilo = 1_000.0, mega = 1_000_000.0, tenMega = 10_000_000.0

    public var id: Self { self }

    /// The small label above the value.
    public var title: String {
        switch self {
        case .processor: "CPU"
        case .memory: "MEM"
        case .network: "NET ↓"
        case .battery: "BAT"
        }
    }

    public var settingsName: String {
        switch self {
        case .processor: "Processor"
        case .memory: "Memory"
        case .network: "Network download speed"
        case .battery: "Battery"
        }
    }

    /// Saved as names joined by commas, always in menu order.
    public static func save(_ readings: Set<MenuBarReading>) -> String {
        allCases.filter(readings.contains).map(\.rawValue).joined(separator: ",")
    }

    /// Unknown names are skipped; nothing usable saved means processor and memory.
    public static func load(_ saved: String?) -> [MenuBarReading] {
        let chosen = Set((saved ?? "").split(separator: ",").compactMap { MenuBarReading(rawValue: String($0)) })
        return chosen.isEmpty ? defaults : allCases.filter(chosen.contains)
    }

    public static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    /// Bytes per second as "4K" or "1.3M": the menu bar has room for about four characters.
    public static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond >= tenMega { return "\(Int((bytesPerSecond / mega).rounded()))M" }
        if bytesPerSecond >= mega { return "\(((bytesPerSecond / mega) * 10).rounded() / 10)M" }
        return "\(Int((bytesPerSecond / kilo).rounded(.down)))K"
    }
}
