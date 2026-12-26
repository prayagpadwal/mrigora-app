import Foundation

/// Copying or moving items into a folder: Dual Pane, Paste and drops.
public enum Transfer {
    /// What to do with an item whose name is already taken in the destination.
    public enum ClashChoice: Sendable, CaseIterable {
        /// "name 2", like Finder's Keep Both.
        case keepBoth
        /// The item takes the name; what was there goes to the Trash first.
        case replace
        /// The item stays where it is.
        case skip
    }

    public struct Plan: Sendable, Equatable {
        public let moves: [FileMove]
        /// Items left alone: already in that folder, a folder going into
        /// itself, or a clash that was skipped.
        public let skipped: [URL]
        /// Items whose name was already taken in the destination.
        public let clashes: [URL]
        /// What's in the way of a replacing item; it goes to the Trash first.
        public let replaced: [URL]
    }

    /// Where each item goes in `destination`. A taken name becomes "name 2"
    /// like Finder unless `onClash` says to replace or skip.
    public static func plan(_ items: [URL], into destination: URL, onClash: ClashChoice = .keepBoth) -> Plan {
        let target = destination.standardizedFileURL.path
        let sources = items.map { $0.standardizedFileURL.path }
        var taken: Set<String> = []
        var moves: [FileMove] = []
        var skipped: [URL] = []
        var clashes: [URL] = []
        var replaced: [URL] = []
        for item in items {
            let path = item.standardizedFileURL.path
            let isAlreadyThere = item.deletingLastPathComponent().standardizedFileURL.path == target
            let isIntoItself = target == path || target.hasPrefix(path + "/")
            if isAlreadyThere || isIntoItself {
                skipped.append(item)
                continue
            }
            let place = destination.appendingPathComponent(item.lastPathComponent)
            let isTaken = FileManager.default.fileExists(atPath: place.path) || taken.contains(place.path)
            if isTaken { clashes.append(item) }
            switch (isTaken, onClash) {
            case (true, .skip):
                skipped.append(item)
            case (true, .replace):
                // Never trash a folder that holds one of the items being moved.
                let holdsAnItem = sources.contains { $0.hasPrefix(place.standardizedFileURL.path + "/") }
                if holdsAnItem || taken.contains(place.path) {
                    skipped.append(item)
                } else {
                    replaced.append(place)
                    taken.insert(place.path)
                    moves.append(FileMove(from: item, to: place))
                }
            default:
                moves.append(FileMove(from: item, to: TidyPlan.freeName(for: item.lastPathComponent,
                                                                        in: destination, taken: &taken)))
            }
        }
        return Plan(moves: moves, skipped: skipped, clashes: clashes, replaced: replaced)
    }

    /// Finder's Duplicate: "report copy.pdf" next to the original, then
    /// "report copy 2.pdf" if that's taken. Folders become "Photos copy".
    public static func duplicates(of items: [URL]) -> [FileMove] {
        var taken: Set<String> = []
        return items.map { item in
            let folder = item.deletingLastPathComponent()
            let ext = item.pathExtension
            let isFolder = (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            let base = isFolder || ext.isEmpty ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
            let suffix = isFolder || ext.isEmpty ? "" : "." + ext
            var number = 1
            var candidate = folder.appendingPathComponent("\(base) copy\(suffix)")
            while taken.contains(candidate.path) || FileManager.default.fileExists(atPath: candidate.path) {
                number += 1
                candidate = folder.appendingPathComponent("\(base) copy \(number)\(suffix)")
            }
            taken.insert(candidate.path)
            return FileMove(from: item, to: candidate)
        }
    }
}

