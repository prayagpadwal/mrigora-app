import Foundation

/// Arrow-key movement through a grid laid out row by row.
public enum GridNavigation {
    public enum Direction: Sendable {
        case left, right, up, down
    }

    /// Shift-click: every item from `anchor` to `target` in list order,
    /// whichever comes first. With no anchor in the list, just `target`.
    public static func range(from anchor: URL?, to target: URL, in order: [URL]) -> [URL] {
        guard let anchor, let start = order.firstIndex(of: anchor),
              let end = order.firstIndex(of: target) else { return [target] }
        return Array(order[min(start, end)...max(start, end)])
    }

    /// The index selected after pressing an arrow key, clamped to the grid.
    /// With nothing selected, any arrow selects the first item.
    public static func index(after current: Int?, moving direction: Direction, columns: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current else { return 0 }
        let step = switch direction {
        case .left: -1
        case .right: 1
        case .up: -max(columns, 1)
        case .down: max(columns, 1)
        }
        let target = current + step
        if direction == .up, target < 0 { return current }
        return min(max(target, 0), count - 1)
    }

    /// How many columns an adaptive grid fits into `width`.
    public static func columns(fitting width: Double, minimumItemWidth: Double, spacing: Double) -> Int {
        max(1, Int((width + spacing) / (minimumItemWidth + spacing)))
    }
}

/// Extra facts about one file for the Inspector, read from Spotlight.
public struct FileDetails: Sendable {
    public struct Row: Hashable, Sendable {
        public let label: String
        public let value: String
    }

    public let rows: [Row]

    public init(attributes: [String: Any]) {
        var rows: [Row] = []
        if let width = Self.int(attributes["kMDItemPixelWidth"]), let height = Self.int(attributes["kMDItemPixelHeight"]) {
            rows.append(Row(label: "Dimensions", value: "\(width) × \(height)"))
        }
        if let seconds = (attributes["kMDItemDurationSeconds"] as? NSNumber)?.doubleValue, seconds > 0 {
            rows.append(Row(label: "Duration", value: Self.duration(seconds)))
        }
        if let pages = Self.int(attributes["kMDItemNumberOfPages"]) {
            rows.append(Row(label: "Pages", value: "\(pages)"))
        }
        let make = attributes["kMDItemAcquisitionMake"] as? String
        let model = attributes["kMDItemAcquisitionModel"] as? String
        if let camera = Self.camera(make: make, model: model) {
            rows.append(Row(label: "Camera", value: camera))
        }
        self.rows = rows
    }

    /// Spotlight attribute names the Inspector asks for.
    public static let attributeNames = [
        "kMDItemPixelWidth", "kMDItemPixelHeight", "kMDItemDurationSeconds", "kMDItemNumberOfPages",
        "kMDItemAcquisitionMake", "kMDItemAcquisitionModel",
    ]

    private static func int(_ value: Any?) -> Int? {
        (value as? NSNumber).map(\.intValue).flatMap { $0 > 0 ? $0 : nil }
    }

    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        let (hours, minutes, secs) = (total / 3_600, total % 3_600 / 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    private static func camera(make: String?, model: String?) -> String? {
        switch (make, model) {
        case let (make?, model?): model.hasPrefix(make) ? model : "\(make) \(model)"
        case let (make?, nil): make
        case let (nil, model?): model
        default: nil
        }
    }
}

/// Card size in grids, changed with ⌘+ and ⌘−; 1 is the standard size.
public enum CardScale {
    public static let steps: [Double] = [0.75, 1, 1.25, 1.5, 1.75]
    public static let standard = 1.0
    public static var smallest: Double { steps[0] }
    public static var largest: Double { steps[steps.count - 1] }

    public static func clamped(_ scale: Double) -> Double {
        min(max(scale, smallest), largest)
    }

    public static func bigger(than scale: Double) -> Double {
        steps.first { $0 > scale } ?? largest
    }

    public static func smaller(than scale: Double) -> Double {
        steps.last { $0 < scale } ?? smallest
    }
}
