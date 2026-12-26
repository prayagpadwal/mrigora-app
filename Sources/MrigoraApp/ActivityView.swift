import MrigoraCore
import SwiftUI

/// Everything Mrigora changed, newest first, each with Undo.
struct ActivityView: View {
    let activity: ActivityModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Activity").font(.largeTitle.weight(.semibold))
                    Text("Every change Mrigora made on this Mac. Files moved to the Trash can be put back until you empty it.")
                        .foregroundStyle(.secondary)
                }
                if let problem = activity.problem {
                    Text(problem).font(.callout).foregroundStyle(.red)
                }
                if activity.log.entries.isEmpty {
                    ContentUnavailableView("Nothing yet", systemImage: "clock.arrow.circlepath",
                                           description: Text("Files you move to the Trash with Mrigora show up here."))
                        .frame(minHeight: 300)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(activity.log.entries) { entry in
                            ActivityRow(entry: entry) { activity.undo(entry) }
                        }
                    }
                }
            }
            .padding(28)
        }
    }
}

private struct ActivityRow: View {
    let entry: ActivityEntry
    let undo: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: entry.isUndone ? "arrow.uturn.backward.circle"
                  : entry.kind == .trash ? "trash.circle" : entry.kind == .copy ? "doc.on.doc" : "folder.circle")
                .font(.title2).foregroundStyle(entry.isUndone ? Color.secondary : Color.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.headline)
                Text(entry.summary)
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Text(entry.items.prefix(4).map { (entry.kind == .copy ? $0.trashed : $0.original).lastPathComponent }.joined(separator: ", ")
                     + (entry.items.count > 4 ? " and \(entry.items.count - 4) more" : ""))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if !entry.failures.isEmpty {
                    Text("\(Plural.count(entry.failures.count, "item")) couldn't be moved and stayed where they were.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(entry.date.formatted(.relative(presentation: .named)))
                    .font(.caption).foregroundStyle(.secondary)
                if entry.isUndone {
                    Text("Undone").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                } else {
                    Button("Undo", action: undo)
                }
            }
        }
        .padding(16)
        .background(.background, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// "Moved 3 items to the Trash · Undo", shown for a few seconds after a change.
struct ActivityBanner: View {
    let activity: ActivityModel
    private static let visibleFor: Duration = .seconds(8)

    var body: some View {
        if let problem = activity.problem, activity.banner == nil {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(problem)
                if activity.problemNeedsAppManagement {
                    Button("Open Settings") { activity.openAppManagementSettings() }
                }
                Button { activity.dismissProblem() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: .capsule)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
            .shadow(radius: 8, y: 2)
            .padding(.bottom, 18)
            .task(id: problem) {
                guard !activity.problemNeedsAppManagement else { return }
                try? await Task.sleep(for: Self.visibleFor)
                if activity.problem == problem { activity.dismissProblem() }
            }
        } else if let entry = activity.banner {
            HStack(spacing: 12) {
                Image(systemName: entry.kind == .trash ? "trash" : entry.kind == .copy ? "doc.on.doc" : "folder").foregroundStyle(.secondary)
                Text(entry.summary).monospacedDigit()
                Button("Undo") { activity.undo(entry) }
                Button { activity.dismissBanner() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: .capsule)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
            .shadow(radius: 8, y: 2)
            .padding(.bottom, 18)
            .task(id: entry.id) {
                try? await Task.sleep(for: Self.visibleFor)
                if activity.banner?.id == entry.id { activity.dismissBanner() }
            }
        }
    }
}

extension ActivityEntry {
    /// One item that stayed in its folder under a new name.
    var isRename: Bool {
        items.count == 1 && items[0].original.deletingLastPathComponent() == items[0].trashed.deletingLastPathComponent()
    }

    /// "Moved 3 items (1.2 GB) to the Trash" or "Moved 5 items into folders".
    var summary: String {
        let count = Plural.count(items.count, "item")
        let folders = Set(items.map { $0.trashed.deletingLastPathComponent().lastPathComponent })
        return switch kind {
        case .trash: "Moved \(count) (\(ByteFormat.string(bytes))) to the Trash"
        case .move where isRename: "Renamed to \(items[0].trashed.lastPathComponent)"
        case .move where folders.count == 1: "Moved \(count) into \(folders.first ?? "a folder")"
        case .move: "Moved \(count) into \(folders.count) folders"
        // New Folder, Compress and Make Alias record what they made as its own original.
        case .copy where items.allSatisfy({ $0.original == $0.trashed }):
            items.count == 1 ? "Made “\(items[0].trashed.lastPathComponent)”" : "Made \(count)"
        case .copy where items.allSatisfy({ $0.original.deletingLastPathComponent() == $0.trashed.deletingLastPathComponent() }):
            "Duplicated \(count)"
        case .copy: "Copied \(count) into \(folders.first ?? "a folder")"
        }
    }
}
