import Darwin
import Foundation

/// Copies a file or folder like Finder: an instant clone on the same APFS
/// disk, otherwise byte by byte with progress, and stoppable part way.
public enum FileCopier {
    /// Called with the bytes copied so far for this item; return false to stop.
    public typealias Progress = (_ bytesDone: Int64) -> Bool

    /// Copies `source` to `target`, which must not exist yet. A stopped or
    /// failed copy leaves nothing behind at `target`.
    /// - Throws: `CancellationError` when `progress` returns false.
    public static func copy(from source: URL, to target: URL, progress: Progress) throws {
        guard !FileManager.default.fileExists(atPath: target.path) else { throw CocoaError(.fileWriteFileExists) }
        guard progress(0) else { throw CancellationError() }
        let result = withoutActuallyEscaping(progress) { progress in
            run(source: source, target: target, progress: progress)
        }
        switch result {
        case .copied:
            _ = progress(FileMover.size(of: source))
        case .cancelled:
            try? FileManager.default.removeItem(at: target)
            throw CancellationError()
        case .failed(let code):
            try? FileManager.default.removeItem(at: target)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)])
        }
    }

    private enum Result { case copied, cancelled, failed(Int32) }

    /// What the copyfile callback needs: progress so far and whether to stop.
    private final class Context {
        let progress: Progress
        /// Bytes of files already finished, plus the one being copied.
        var finished: Int64 = 0
        var current: Int64 = 0
        var cancelled = false

        init(progress: @escaping Progress) { self.progress = progress }
    }

    private static func run(source: URL, target: URL, progress: @escaping Progress) -> Result {
        guard let state = copyfile_state_alloc() else { return .failed(ENOMEM) }
        defer { copyfile_state_free(state) }
        let context = Context(progress: progress)
        let callback: copyfile_callback_t = { what, stage, state, _, _, info in
            guard let info else { return COPYFILE_CONTINUE }
            let context = Unmanaged<Context>.fromOpaque(info).takeUnretainedValue()
            if what == COPYFILE_RECURSE_FILE && stage == COPYFILE_FINISH {
                context.finished += context.current
                context.current = 0
            } else if what == COPYFILE_COPY_DATA && stage == COPYFILE_PROGRESS {
                var copied: off_t = 0
                copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
                context.current = Int64(copied)
                if !context.progress(context.finished + context.current) {
                    context.cancelled = true
                    return COPYFILE_QUIT
                }
            }
            return COPYFILE_CONTINUE
        }
        let pointer = Unmanaged.passUnretained(context).toOpaque()
        return withExtendedLifetime(context) {
            // copyfile stores the function pointer itself, not a pointer to it.
            copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
            copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), pointer)
            let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_CLONE | COPYFILE_EXCL
                                         | COPYFILE_NOFOLLOW_SRC)
            let status = copyfile(source.path, target.path, state, flags)
            if context.cancelled { return .cancelled }
            return status == 0 ? .copied : .failed(errno)
        }
    }
}
