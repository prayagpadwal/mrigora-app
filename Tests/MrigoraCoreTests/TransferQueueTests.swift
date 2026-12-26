import Foundation
import Testing
@testable import MrigoraCore

/// Name clashes (keep both, replace, skip), copies with progress and Cancel,
/// and watching a folder for changes.
@Suite struct TransferClashTests {
    @Test func listsItemsWhoseNameIsAlreadyTakenThere() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.pdf"), b = try box.file("left/b.txt")
        try box.file("right/a.pdf")

        let plan = Transfer.plan([a, b], into: box.root.appendingPathComponent("right"))

        #expect(plan.clashes == [a])
    }

    @Test func keepBothIsTheDefaultAndNumbersTheName() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.pdf")
        try box.file("right/a.pdf")

        let plan = Transfer.plan([a], into: box.root.appendingPathComponent("right"), onClash: .keepBoth)

        #expect(plan.moves.map(\.to.lastPathComponent) == ["a 2.pdf"])
        #expect(plan.replaced.isEmpty)
    }

    @Test func skipLeavesClashingItemsAloneAndMovesTheRest() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.pdf"), b = try box.file("left/b.txt")
        try box.file("right/a.pdf")
        let right = box.root.appendingPathComponent("right")

        let plan = Transfer.plan([a, b], into: right, onClash: .skip)

        #expect(plan.moves == [FileMove(from: b, to: right.appendingPathComponent("b.txt"))])
        #expect(plan.skipped == [a])
    }

    @Test func replaceTakesTheNameAndListsWhatGoesToTheTrash() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.pdf")
        let old = try box.file("right/a.pdf")
        let right = box.root.appendingPathComponent("right")

        let plan = Transfer.plan([a], into: right, onClash: .replace)

        #expect(plan.moves == [FileMove(from: a, to: right.appendingPathComponent("a.pdf"))])
        #expect(plan.replaced == [old])
    }

    @Test func replaceNeverTrashesAFolderHoldingOneOfTheItems() throws {
        let box = try Sandbox()
        // right/x/x copied into right would replace right/x, which holds it.
        let inner = try box.file("right/x/x/keep.txt").deletingLastPathComponent()
        let right = box.root.appendingPathComponent("right")

        let plan = Transfer.plan([inner], into: right, onClash: .replace)

        #expect(plan.moves.isEmpty)
        #expect(plan.replaced.isEmpty)
        #expect(plan.skipped == [inner])
    }
}

@Suite struct FileCopierTests {
    @Test func copiesAFileAndReportsEveryByte() throws {
        let box = try Sandbox()
        let source = try box.file("a.bin", bytes: 3_000_000)
        let target = box.root.appendingPathComponent("b.bin")
        var reported: Int64 = 0

        try FileCopier.copy(from: source, to: target) { done in
            reported = done
            return true
        }

        #expect(FileManager.default.contentsEqual(atPath: source.path, andPath: target.path))
        #expect(reported == 3_000_000)
    }

    @Test func copiesAFolderWithEverythingInIt() throws {
        let box = try Sandbox()
        try box.file("src/one.txt", text: "1")
        try box.file("src/deep/two.txt", text: "22")
        let target = box.root.appendingPathComponent("dst")

        try FileCopier.copy(from: box.root.appendingPathComponent("src"), to: target) { _ in true }

        #expect(try String(contentsOf: target.appendingPathComponent("deep/two.txt"), encoding: .utf8) == "22")
        #expect(try String(contentsOf: target.appendingPathComponent("one.txt"), encoding: .utf8) == "1")
    }

    @Test func cancellingLeavesNoHalfCopyBehind() throws {
        let box = try Sandbox()
        let source = try box.file("big.bin", bytes: 8_000_000)
        let target = box.root.appendingPathComponent("copy.bin")

        #expect(throws: CancellationError.self) {
            try FileCopier.copy(from: source, to: target) { _ in false }
        }
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func aCancelledCopyRecordsOnlyWhatFinished() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.bin", bytes: 1000), b = try box.file("left/b.bin", bytes: 1000)
        let right = box.root.appendingPathComponent("right")
        try FileManager.default.createDirectory(at: right, withIntermediateDirectories: true)
        let moves = Transfer.plan([a, b], into: right).moves
        var started = 0

        let entry = FileMover.copy(moves, title: "Copy") { _ in
            started += 1
            return started == 1  // Keep going through the first file only.
        }

        #expect(entry.items.map(\.original) == [a])
        #expect(entry.failures.isEmpty)
        #expect(entry.wasCancelled)
        #expect(!FileManager.default.fileExists(atPath: right.appendingPathComponent("b.bin").path))
    }

    @Test func aMoveReportsProgressAndCanBeUndone() throws {
        let box = try Sandbox()
        let a = try box.file("left/a.bin", bytes: 500)
        let right = box.root.appendingPathComponent("right")
        try FileManager.default.createDirectory(at: right, withIntermediateDirectories: true)
        var total: Int64 = 0

        let entry = FileMover.move(Transfer.plan([a], into: right).moves, title: "Move") { done in
            total = done
            return true
        }

        #expect(entry.items.count == 1)
        #expect(total == 500)
        _ = FileMover.undo(entry)
        #expect(FileManager.default.fileExists(atPath: a.path))
    }
}

@Suite struct FolderWatcherTests {
    @Test func tellsWhenAFileIsAddedToTheFolder() async throws {
        let box = try Sandbox()
        let changed = AsyncStream<Void>.makeStream()
        let watcher = FolderWatcher(folder: box.root, delay: .milliseconds(50)) { changed.continuation.yield() }
        try box.file("new.txt", text: "hi")

        let heard = await withTaskGroup(of: Bool.self) { group in
            group.addTask { for await _ in changed.stream { return true }; return false }
            group.addTask { try? await Task.sleep(for: .seconds(3)); return false }
            let first = await group.next() ?? false
            group.cancelAll()
            changed.continuation.finish()
            return first
        }
        #expect(heard)
        withExtendedLifetime(watcher) {}
    }

    /// Reading a folder touches its access time; that must not count as a
    /// change, or a view reloads itself forever (it broke clicks in Dual Pane).
    @Test func readingTheFolderIsNotAChange() async throws {
        let box = try Sandbox()
        try box.file("a.txt", text: "a")
        let counter = Counter()
        let watcher = FolderWatcher(folder: box.root, delay: .milliseconds(50)) { counter.add() }
        for _ in 0..<5 {
            _ = FolderListing.contents(of: [box.root], library: [])
            _ = try FileManager.default.contentsOfDirectory(at: box.root, includingPropertiesForKeys: [.fileSizeKey])
        }
        try await Task.sleep(for: .milliseconds(600))
        #expect(counter.value == 0)
        withExtendedLifetime(watcher) {}
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}
