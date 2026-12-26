import MrigoraCore
import SwiftUI

/// The Make Space lists that are plain lists of files.
enum CleanupList: String, CaseIterable, Hashable {
    case forgottenDownloads, oldScreenshots, oldInstallers, bigOldVideos, unusedApps

    var title: String {
        switch self {
        case .forgottenDownloads: "Idle Downloads"
        case .oldScreenshots: "Past Screenshots"
        case .oldInstallers: "Leftover Installers"
        case .bigOldVideos: "Unwatched Videos"
        case .unusedApps: "Idle Apps"
        }
    }

    var symbol: String {
        switch self {
        case .forgottenDownloads: "arrow.down.circle"
        case .oldScreenshots: "camera.viewfinder"
        case .oldInstallers: "shippingbox"
        case .bigOldVideos: "film"
        case .unusedApps: "app.dashed"
        }
    }

    var explanation: String {
        switch self {
        case .forgottenDownloads:
            "Files in Downloads you haven't opened or changed in \(FileItem.forgottenAfterDays) days."
        case .oldScreenshots: "Screenshots older than \(FileItem.oldScreenshotAfterDays) days."
        case .oldInstallers:
            "Disk images and installer packages older than a week. The app is usually installed by then."
        case .bigOldVideos:
            "Videos over 100 MB you haven't opened in \(FileItem.oldVideoAfterDays / 30) months."
        case .unusedApps:
            "Apps in Applications you haven't opened in \(FileItem.unusedAppAfterDays / 30) months. Some need your password to remove."
        }
    }

    func items(in stats: LibraryStats) -> [FileItem] {
        switch self {
        case .forgottenDownloads: stats.forgottenDownloads
        case .oldScreenshots: stats.oldScreenshots
        case .oldInstallers: stats.oldInstallers
        case .bigOldVideos: stats.bigOldVideos
        case .unusedApps: stats.unusedApps
        }
    }
}

/// One Make Space list: what's in it, why, and one button to clear it.
struct CleanupListView: View {
    let list: CleanupList
    let items: [FileItem]
    let isLoading: Bool
    @Environment(ActivityModel.self) private var activity
    @State private var confirmsTrash = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                FileGrid(items: items, isLoading: isLoading, emptySymbol: "checkmark.seal",
                         emptyMessage: "Nothing to clear here right now.")
            }
            .padding(24)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(list.title).font(.largeTitle.weight(.semibold))
                CountPill(text: items.count.formatted())
                Spacer()
                if !items.isEmpty {
                    Button("Move All to Trash…") { confirmsTrash = true }
                        .confirmationDialog(
                            "Move \(Plural.count(items.count, "item")) (\(ByteFormat.string(items.totalBytes))) to the Trash?",
                            isPresented: $confirmsTrash
                        ) {
                            Button("Move to Trash", role: .destructive) {
                                activity.trash(items.map(\.url), title: list.title)
                            }
                        } message: {
                            Text("You can undo this with ⌘Z or from Activity.")
                        }
                }
            }
            Text(list.explanation).foregroundStyle(.secondary)
            if !items.isEmpty {
                Text("\(ByteFormat.string(items.totalBytes)) to reclaim")
                    .font(.callout.weight(.semibold)).foregroundStyle(.green)
            }
        }
    }
}
