import MrigoraCore
import SwiftUI

/// Every file Mrigora would clear, in two groups: safe ones ticked, the
/// user's call unticked, each with its reason. One button trashes what's ticked.
struct SmartCleanView: View {
    let plan: SmartClean
    let isLoading: Bool
    @Environment(ActivityModel.self) private var activity
    /// Files the user unticked from Safe, or ticked in Your Call.
    @State private var flipped: Set<URL> = []
    @State private var confirmsTrash = false

    private var ticked: [FileItem] {
        (plan.safe.filter { !flipped.contains($0.id) } + plan.yourCall.filter { flipped.contains($0.id) })
            .map(\.file)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if isLoading && plan.safe.isEmpty && plan.yourCall.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                } else if plan.safe.isEmpty && plan.yourCall.isEmpty {
                    ContentUnavailableView("All tidy", systemImage: "checkmark.seal",
                                           description: Text("Nothing to clear right now."))
                } else {
                    group("Safe to clear", detail: "Copies and installers you no longer need.",
                          items: plan.safe, bytes: plan.safeBytes, tint: .green)
                    group("Your call", detail: "Your own files. Tick only what you're sure about.",
                          items: plan.yourCall, bytes: plan.yourCallBytes, tint: .orange)
                }
            }
            .padding(24)
        }
    }

    private var header: some View {
        let files = ticked
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Smart Clean").font(.largeTitle.weight(.semibold))
                Spacer()
                Button("Move \(Plural.count(files.count, "item")) to Trash…") { confirmsTrash = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(files.isEmpty)
                    .confirmationDialog(
                        "Move \(Plural.count(files.count, "item")) (\(ByteFormat.string(files.totalBytes))) to the Trash?",
                        isPresented: $confirmsTrash
                    ) {
                        Button("Move to Trash", role: .destructive) {
                            activity.trash(files.map(\.url), title: "Smart Clean")
                            flipped = []
                        }
                    } message: {
                        Text("You can undo this with ⌘Z or from Activity.")
                    }
            }
            Text("Mrigora ticks only what is safe to clear. Everything else waits for you.")
                .foregroundStyle(.secondary)
            if !files.isEmpty {
                Text("\(ByteFormat.string(files.totalBytes)) to reclaim")
                    .font(.callout.weight(.semibold)).foregroundStyle(.green)
                    .contentTransition(.numericText())
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, detail: String, items: [SmartClean.Item], bytes: Int64,
                       tint: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(tint).frame(width: 8, height: 8)
                    Text(title).font(.title2.weight(.semibold))
                    CountPill(text: items.count.formatted())
                    Text(ByteFormat.string(bytes)).foregroundStyle(.secondary).monospacedDigit()
                }
                Text(detail).font(.callout).foregroundStyle(.secondary)
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        SmartCleanRow(item: item, isTicked: isTicked(item)) { toggle(item) }
                    }
                }
                .padding(6)
                .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
            }
        }
    }

    private func isTicked(_ item: SmartClean.Item) -> Bool {
        item.reason.isSafe != flipped.contains(item.id)
    }

    private func toggle(_ item: SmartClean.Item) {
        if flipped.contains(item.id) { flipped.remove(item.id) } else { flipped.insert(item.id) }
    }
}

private struct SmartCleanRow: View {
    let item: SmartClean.Item
    let isTicked: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isTicked }, set: { _ in toggle() }))
                .toggleStyle(.checkbox).labelsHidden()
            ThumbnailView(url: item.file.url, side: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.file.name).lineLimit(1).truncationMode(.middle)
                Text(item.reason.explanation).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(ByteFormat.string(item.file.bytes)).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .contentShape(.rect)
        .onClicks(single: toggle, double: { FileActions.open(item.file) })
        .contextMenu {
            Button("Open") { FileActions.open(item.file) }
            Button("Show in Finder") { FileActions.reveal(item.file) }
        }
        .dragsFiles { [item.file.url] }
        .help((item.file.url.path as NSString).abbreviatingWithTildeInPath)
    }
}
