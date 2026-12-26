import Foundation

/// Back and Forward, like a browser: visiting somewhere new drops the
/// forward trail; going back and forward moves along it.
public struct NavigationHistory<Entry: Equatable> {
    public private(set) var current: Entry
    private var back: [Entry] = []
    private var forward: [Entry] = []
    private static var limit: Int { 100 }

    public init(start: Entry) {
        current = start
    }

    public var canGoBack: Bool { !back.isEmpty }
    public var canGoForward: Bool { !forward.isEmpty }

    public mutating func visit(_ entry: Entry) {
        guard entry != current else { return }
        back = Array((back + [current]).suffix(Self.limit))
        forward = []
        current = entry
    }

    public mutating func goBack() -> Entry? {
        guard let previous = back.popLast() else { return nil }
        forward.append(current)
        current = previous
        return previous
    }

    public mutating func goForward() -> Entry? {
        guard let next = forward.popLast() else { return nil }
        back.append(current)
        current = next
        return next
    }
}

extension NavigationHistory: Sendable where Entry: Sendable {}
