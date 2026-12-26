import MrigoraCore
import SwiftUI

struct CachesView: View {
    @Bindable var model: CachesModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .task { if model.phase == .idle { model.scan() } }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Toolchain Caches").font(.title2.bold())
                Text("Xcode, simulators and package managers. Each one rebuilds what it needs.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Rescan", action: model.scan)
                .keyboardShortcut("r")
                .disabled(model.phase == .scanning)
        }
        .padding()
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle, .scanning:
            ProgressView("Measuring caches…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done where model.entries.isEmpty:
            ContentUnavailableView("No caches found", systemImage: "sparkles",
                                   description: Text("Nothing from Xcode or package managers takes up space."))
        case .done:
            cacheTable
        }
    }

    private var cacheTable: some View {
        Table(model.entries, selection: $model.selection) {
            TableColumn("Cache") { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.location.name)
                    Text(entry.location.explanation)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                .contextMenu {
                    Button("Show in Finder") { model.reveal(entry) }
                }
            }
            TableColumn("Tool") { Text($0.location.tool) }.width(90)
            TableColumn("Cleanup") { entry in
                if entry.location.cleanup == .trash {
                    Text("Safe").foregroundStyle(.green)
                } else {
                    Button("Review") { model.reveal(entry) }.buttonStyle(.link)
                }
            }.width(70)
            TableColumn("Size") { Text(ByteFormat.string($0.bytes)).monospacedDigit() }.width(80)
        }
    }

    private var footer: some View {
        HStack {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            } else {
                Text("\(model.entries.count) caches · \(ByteFormat.string(model.totalBytes))")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(ByteFormat.trashLabel(model.selectedTrashable.isEmpty ? nil : model.selectedBytes),
                   role: .destructive, action: model.trashSelected)
                .disabled(model.selectedTrashable.isEmpty)
        }
        .padding()
    }
}
