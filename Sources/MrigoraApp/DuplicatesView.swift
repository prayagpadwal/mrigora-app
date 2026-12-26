import MrigoraCore
import SwiftUI

/// Identical files, grouped, with the copy to keep marked in each group.
struct DuplicatesView: View {
    let model: DuplicatesModel
    @State private var confirmsTrashAll = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let error = model.errorMessage {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
                content
            }
            .padding(28)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Duplicates").font(.largeTitle.weight(.semibold))
            Spacer()
            if model.reclaimableBytes > 0 {
                Text("\(ByteFormat.string(model.reclaimableBytes)) to reclaim")
                    .font(.callout.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                Button("Trash All Copies…") { confirmsTrashAll = true }
                    .confirmationDialog(
                        "Move \(Plural.count(model.extraCount, "copy", plural: "copies")) to the Trash?",
                        isPresented: $confirmsTrashAll
                    ) {
                        Button("Move to Trash", role: .destructive) { model.trashAllExtras() }
                    } message: {
                        Text("One file from each group stays where it is. You can restore the rest from the Trash.")
                    }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle, .scanning:
            ProgressView("Looking for identical files…")
                .frame(maxWidth: .infinity, minHeight: 300)
        case .done where model.groups.isEmpty && model.similarGroups.isEmpty:
            ContentUnavailableView("No duplicates", systemImage: "checkmark.seal",
                                   description: Text("Every file in your Library is one of a kind."))
                .frame(minHeight: 300)
        case .done:
            if !model.groups.isEmpty {
                section(title: "Identical Files",
                        note: "Exactly the same content. Click a file to keep it instead; the others go to the Trash.",
                        groups: model.groups, isSimilar: false)
            }
            if !model.similarGroups.isEmpty {
                section(title: "Look-alike Photos",
                        note: "Photos that look the same but aren't identical, such as edits, bursts and re-saved copies. Check before you trash; the largest is kept by default.",
                        groups: model.similarGroups, isSimilar: true)
            }
        }
    }

    private func section(title: String, note: String, groups: [DuplicateGroup], isSimilar: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.title2.weight(.semibold))
                CountPill(text: groups.count.formatted())
            }
            Text(note).font(.callout).foregroundStyle(.secondary)
            LazyVStack(spacing: 16) {
                ForEach(groups) { group in
                    DuplicateGroupCard(group: group, model: model, isSimilar: isSimilar)
                }
            }
        }
    }
}

private struct DuplicateGroupCard: View {
    let group: DuplicateGroup
    let model: DuplicatesModel
    let isSimilar: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.keeper.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text(isSimilar
                         ? "\(group.files.count) look-alike photos · \(ByteFormat.string(group.files.totalBytes))"
                         : "\(group.files.count) identical files · \(ByteFormat.string(group.bytesPerFile)) each")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                let noun = isSimilar ? Plural.count(group.extras.count, "Other") : Plural.count(group.extras.count, "Copy", plural: "Copies")
                Button("Trash \(noun) · \(ByteFormat.string(group.reclaimableBytes))") {
                    model.trashExtras(of: group)
                }
            }
            VStack(spacing: 4) {
                ForEach(group.files) { file in
                    DuplicateRow(file: file, isKeeper: file == group.keeper) { model.keep(file, in: group) }
                }
            }
        }
        .padding(18)
        .background(.background, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.08)))
    }
}

private struct DuplicateRow: View {
    let file: FileItem
    let isKeeper: Bool
    let keep: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(url: file.url, side: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).lineLimit(1).truncationMode(.middle)
                Text(Self.folder(of: file)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.head)
            }
            Spacer()
            Text(file.relevantDate.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "–")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Text(isKeeper ? "Keep" : "Trash")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 2)
                .foregroundStyle(isKeeper ? .white : .secondary)
                .background(isKeeper ? AnyShapeStyle(.green) : AnyShapeStyle(.quaternary), in: .capsule)
                .frame(width: 56)
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(isKeeper ? Color.green.opacity(0.08) : .clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onClicks(single: keep, double: { FileActions.open(file) })
        .contextMenu {
            Button("Keep This One", action: keep)
            Button("Open") { FileActions.open(file) }
            Button("Show in Finder") { FileActions.reveal(file) }
        }
        .dragsFiles { [file.url] }
    }

    private static func folder(of file: FileItem) -> String {
        (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}
