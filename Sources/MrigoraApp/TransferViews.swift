import MrigoraCore
import SwiftUI

/// Copies and moves in progress, at the bottom of the window, each with Cancel.
struct TransferPanel: View {
    let queue: TransferQueue

    var body: some View {
        let shown = queue.jobs.filter(\.isShown)
        if !shown.isEmpty {
            VStack(spacing: 10) {
                ForEach(shown) { job in row(job) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(width: 380)
            .background(.regularMaterial, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.1)))
            .shadow(radius: 8, y: 2)
            .padding(.bottom, 18)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func row(_ job: TransferQueue.Job) -> some View {
        HStack(spacing: 12) {
            Image(systemName: job.isCopy ? "doc.on.doc" : "folder").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.title).lineLimit(1).truncationMode(.middle)
                if job.isRunning {
                    ProgressView(value: job.fraction)
                    Text(detail(job)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                } else {
                    Text("Waiting…").font(.caption).foregroundStyle(.secondary)
                }
            }
            Button { queue.cancel(job.id) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .disabled(job.isCancelling)
                .help("Stop. What's already copied stays, and Undo removes it.")
        }
        .font(.callout)
    }

    private func detail(_ job: TransferQueue.Job) -> String {
        if job.isCancelling { return "Stopping…" }
        let items = Plural.count(job.count, "item")
        guard job.totalBytes > 0 else { return items }
        return "\(items) · \(ByteFormat.string(job.doneBytes)) of \(ByteFormat.string(job.totalBytes))"
    }
}

/// "An item named … is already in …": Stop (Esc), Skip, Replace or Keep
/// Both (Return). A sheet, not an alert: macOS alerts drop a fourth button,
/// and Esc then picked Keep Both instead of stopping.
struct ClashPrompt: ViewModifier {
    @Bindable var queue: TransferQueue

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { queue.clash }, set: { _ in })) { clash in
            ClashSheet(clash: clash) { queue.resolve($0) }
        }
    }
}

private struct ClashSheet: View {
    let clash: TransferQueue.Clash
    let answer: (Transfer.ClashChoice?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "doc.on.doc").font(.system(size: 30)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if clash.taken.count > 1 {
                        Text(names).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Keep Both adds a number to the new name. Replace moves what's there to the Trash. "
                         + "Undo reverses either.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button("Stop") { answer(nil) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(clash.taken.count == 1 ? "Skip" : "Skip These") { answer(.skip) }
                    .help("Leave \(clash.taken.count == 1 ? "this item" : "these items") where \(clash.taken.count == 1 ? "it is" : "they are"); the rest still go.")
                Button("Replace") { answer(.replace) }
                Button("Keep Both") { answer(.keepBoth) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var title: String {
        let folder = clash.destination.lastPathComponent
        return clash.taken.count == 1
            ? "An item named “\(clash.taken[0].lastPathComponent)” is already in “\(folder)”."
            : "\(clash.taken.count) items with these names are already in “\(folder)”."
    }

    private var names: String {
        clash.taken.prefix(5).map(\.lastPathComponent).joined(separator: ", ")
            + (clash.taken.count > 5 ? " and \(clash.taken.count - 5) more" : "")
    }
}
