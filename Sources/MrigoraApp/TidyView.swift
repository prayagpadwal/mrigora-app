import MrigoraCore
import SwiftUI

/// Tidy Desktop, and the rules that keep things tidy by themselves.
struct TidyView: View {
    @Bindable var tidy: TidyModel
    @State private var confirmsTidy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tidy Up").font(.largeTitle.weight(.semibold))
                    Text("Nothing is ever deleted here. Every move shows up in Activity, and Undo puts each file back.")
                        .foregroundStyle(.secondary)
                }
                desktopCard
                rulesCard
            }
            .padding(28)
        }
        .onAppear { tidy.refreshPlan() }
    }

    private var desktopCard: some View {
        let counts = tidy.plan.countsByFolder.sorted { $0.key < $1.key }
        return VStack(alignment: .leading, spacing: 12) {
            Label("Tidy Desktop", systemImage: "menubar.dock.rectangle").font(.title3.weight(.semibold))
            if tidy.plan.moves.isEmpty {
                Text("Your Desktop is tidy. Folders, aliases, links and apps always stay where they are.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Loose files on your Desktop are sorted by kind into folders on the Desktop.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(counts, id: \.key) { folder, count in
                        VStack(spacing: 4) {
                            Image(systemName: "folder.fill").font(.title).foregroundStyle(.blue)
                            Text(folder).font(.callout.weight(.medium))
                            Text(Plural.count(count, "file")).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 90)
                    }
                }
                Button("Tidy Desktop…") { confirmsTidy = true }
                    .confirmationDialog(
                        "Move \(Plural.count(tidy.plan.moves.count, "file")) into \(Plural.count(counts.count, "folder")) on your Desktop?",
                        isPresented: $confirmsTidy
                    ) {
                        Button("Tidy Desktop") { tidy.tidyDesktop() }
                    } message: {
                        Text("Nothing is deleted. Undo puts every file back.")
                    }
            }
        }
        .healthCardStyle()
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Rules", systemImage: "gearshape.2").font(.title3.weight(.semibold))
            Text("Rules start switched off and only work while Mrigora is open. They move files, at most to the Trash, and Activity can undo each move.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle(isOn: $tidy.filesScreenshots) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("File new screenshots by month")
                    Text("Into Screenshots/\(Self.thisMonth) in \(tidy.screenshotFolder.lastPathComponent), a couple of minutes after you take them.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle(isOn: $tidy.remindsAboutInstallers) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remind me about old installers each morning")
                    Text("A notification at \(DailyReminder.hour) AM when disk images or packages over a week old are waiting.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle(isOn: $tidy.trashesInstalledInstallers) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Move installers for apps I already have to the Trash")
                    Text("Once a day: disk images and packages over a week old whose app is in Applications, like Smart Clean's “Safe to clear”. A notification says what moved.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if tidy.notificationsDenied {
                Text("Notifications are off for Mrigora. Turn them on in System Settings › Notifications.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .toggleStyle(.switch)
        .healthCardStyle()
    }

    private static var thisMonth: String {
        let month = Calendar.current.dateComponents([.year, .month], from: Date())
        return String(format: "%04d-%02d", month.year ?? 0, month.month ?? 0)
    }
}
