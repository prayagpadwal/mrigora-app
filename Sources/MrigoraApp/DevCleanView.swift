import MrigoraCore
import SwiftUI

struct DevCleanView: View {
    @Bindable var model: DevCleanModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Code Projects").font(.title2.bold())
                Text(model.rootsDescription ?? "Find node_modules, build folders and other regenerable junk.")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button("Choose Folder…", action: model.chooseFolder)
                .keyboardShortcut("o")
        }
        .padding()
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle:
            ContentUnavailableView("Pick a folder to scan", systemImage: "folder.badge.gearshape",
                                   description: Text("Your Developer or code folder is a good start."))
        case .scanning:
            ProgressView("Scanning…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done where model.projects.isEmpty:
            ContentUnavailableView("Nothing to clean", systemImage: "sparkles",
                                   description: Text("No projects with regenerable folders here."))
        case .done:
            projectTable
        }
    }

    private var projectTable: some View {
        Table(model.projects, selection: $model.selection) {
            TableColumn("Project") { project in
                Text(project.name).contextMenu {
                    Button("Show in Finder") { model.reveal(project) }
                }
            }
            TableColumn("Kind") { Text($0.kind.displayName) }.width(80)
            TableColumn("Junk") { project in
                Text(project.junk.map(\.url.lastPathComponent).joined(separator: ", "))
                    .foregroundStyle(.secondary)
            }
            TableColumn("Last changed") { project in
                Text(project.lastModified.map { $0.formatted(.relative(presentation: .named)) } ?? "–")
            }.width(110)
            TableColumn("Size") { Text(ByteFormat.string($0.reclaimableBytes)).monospacedDigit() }
                .width(80)
        }
    }

    private var footer: some View {
        HStack {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            } else {
                Text("\(model.projects.count) projects · \(ByteFormat.string(model.totalReclaimable)) reclaimable")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(ByteFormat.trashLabel(model.selection.isEmpty ? nil : model.selectedReclaimable),
                   role: .destructive, action: model.trashSelected)
                .disabled(model.selection.isEmpty)
        }
        .padding()
    }
}

enum ByteFormat {
    static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Memory is counted in 1,024s, so a 16 GB Mac shows 16 GB.
    static func memory(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }

    /// "Move to Trash" with nothing selected, "Move 2 GB to Trash" otherwise.
    static func trashLabel(_ selectedBytes: Int64?) -> String {
        selectedBytes.map { "Move \(string($0)) to Trash" } ?? "Move to Trash"
    }
}

enum Plural {
    /// "1 project", "3 projects".
    static func count(_ count: Int, _ noun: String, plural: String? = nil) -> String {
        "\(count.formatted()) \(count == 1 ? noun : plural ?? noun + "s")"
    }
}
