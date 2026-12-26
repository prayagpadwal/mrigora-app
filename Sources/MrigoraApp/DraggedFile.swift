import AppKit
import os
import SwiftUI

/// Dragging files out of Mrigora, the way Finder does: an AppKit drag whose
/// items are links to the original files.
///
/// SwiftUI's own drag (`.draggable`, `dragContainer`, any Transferable) made
/// a copy of every file in ~/Library/Caches/com.apple.SwiftUI.Drag-* for apps
/// such as a browser, so a 5 GB video meant a 5 GB copy per drag.
/// Offering only the file's contents instead made those apps reject the drop.
extension View {
    /// Starts a drag of `urls()` (worked out when the drag begins, so it can
    /// be the current selection) once the mouse moves a few points.
    func dragsFiles(_ urls: @escaping () -> [URL]) -> some View {
        modifier(FileDragOut(urls: urls))
    }
}

private struct FileDragOut: ViewModifier {
    let urls: () -> [URL]
    private static let startDistance: CGFloat = 6

    func body(content: Content) -> some View {
        // Once AppKit's drag starts it takes the mouse, so SwiftUI may never
        // see this gesture end; the source knows when the drag is over.
        content.simultaneousGesture(
            DragGesture(minimumDistance: Self.startDistance)
                .onChanged { _ in FileDragSource.shared.begin(urls()) })
    }
}

/// Hands each file to the receiving app as a file link (`public.file-url`).
@MainActor
final class FileDragSource: NSObject, NSDraggingSource {
    static let shared = FileDragSource()
    /// One drag at a time: the gesture reports every mouse move.
    private var isDragging = false
    private static let iconSize: CGFloat = 48
    private static let stackOffset: CGFloat = 6
    private static let maxStacked = 5

    func begin(_ urls: [URL]) {
        guard !isDragging else { return }
        Self.log.debug("File drag of \(urls.count) item(s), event \(NSApp.currentEvent?.type.rawValue ?? 0)")
        guard !urls.isEmpty, let event = Self.dragEvent(), let view = event.window?.contentView else {
            Self.log.error("File drag not started: no mouse event or window")
            return
        }
        let point = view.convert(event.locationInWindow, from: nil)
        let items = urls.enumerated().map { index, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let offset = CGFloat(min(index, Self.maxStacked)) * Self.stackOffset
            let frame = NSRect(x: point.x - Self.iconSize / 2 + offset, y: point.y - Self.iconSize / 2 - offset,
                               width: Self.iconSize, height: Self.iconSize)
            item.setDraggingFrame(frame, contents: index < Self.maxStacked ? TypeIcon.icon(for: url) : nil)
            return item
        }
        let session = view.beginDraggingSession(with: items, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
        isDragging = true
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                                     operation: NSDragOperation) {
        MainActor.assumeIsolated { isDragging = false }
    }

    private static let log = Logger(subsystem: "app.mrigora.mac", category: "drag")

    /// AppKit starts a drag from a mouse event. SwiftUI calls the gesture
    /// after that event has been handled, so when the current event isn't
    /// the mouse drag, make one at the pointer in the key window.
    private static func dragEvent() -> NSEvent? {
        if let event = NSApp.currentEvent, event.type == .leftMouseDragged || event.type == .leftMouseDown,
           event.window != nil {
            return event
        }
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return nil }
        return NSEvent.mouseEvent(with: .leftMouseDragged, location: window.mouseLocationOutsideOfEventStream,
                                  modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                  clickCount: 1, pressure: 1)
    }

    nonisolated func draggingSession(_ session: NSDraggingSession,
                                     sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // The receiver decides, as with a Finder drag: Finder moves on the same
        // disk and copies otherwise; Mail attaches; Workspaces pin.
        [.copy, .move, .generic, .link]
    }
}

/// A file in a list or grid: dragging it drags the whole selection when it's
/// part of it, else just this file, as in Finder.
struct SelectionDragItem: ViewModifier {
    let url: URL
    @Environment(Selection.self) private var selection: Selection?

    func body(content: Content) -> some View {
        content.dragsFiles {
            guard let selected = selection?.selected, selected.contains(url) else { return [url] }
            return selected.sorted { $0.path < $1.path }
        }
    }
}
