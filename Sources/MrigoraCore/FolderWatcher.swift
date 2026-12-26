import Foundation

/// Tells when files are added to, removed from or renamed in one folder,
/// so a view can read it again at once, like Finder. Changes that come in a
/// burst (a download, a big copy) are reported once, after `delay` of quiet.
/// Stops when released.
public final class FolderWatcher: @unchecked Sendable {
    private let source: DispatchSourceFileSystemObject?
    private let queue = DispatchQueue(label: "app.mrigora.folder-watcher")
    private var pending: DispatchWorkItem?

    /// - Parameter onChange: called on the main queue.
    public init(folder: URL, delay: DispatchTimeInterval = .milliseconds(300),
                onChange: @escaping @Sendable () -> Void) {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            source = nil
            return
        }
        // Only entries added, removed or renamed. Not .attrib: reading the
        // folder touches its access time, so every reload set off another.
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: queue)
        self.source = source
        source.setEventHandler { [weak self] in
            guard let self else { return }
            pending?.cancel()
            let work = DispatchWorkItem { DispatchQueue.main.async(execute: onChange) }
            pending = work
            queue.asyncAfter(deadline: .now() + delay, execute: work)
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    /// True when the folder could be opened for watching.
    public var isWatching: Bool { source != nil }

    deinit {
        pending?.cancel()
        source?.cancel()
    }
}
