import AppKit
import MrigoraCore
import Observation
import UserNotifications

/// Tidy Desktop on request, and the two optional rules: file screenshots
/// by month as they land, and a morning reminder about old installers.
/// Both rules are off until the user turns them on.
@MainActor @Observable
final class TidyModel {
    private static let screenshotsKey = "rule.fileScreenshots"
    private static let installersKey = "rule.installerReminder"
    private static let lastReminderKey = "rule.installerReminder.lastShown"
    private static let autoTrashKey = "rule.trashInstallersForInstalledApps"
    private static let lastAutoTrashKey = "rule.trashInstallersForInstalledApps.lastRun"
    private static let checkEvery: Duration = .seconds(60)

    let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    let screenshotFolder = ScreenshotRule.folder(
        setting: UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
        home: FileManager.default.homeDirectoryForCurrentUser)
    private(set) var plan = TidyPlan(moves: [])

    var filesScreenshots: Bool {
        didSet { UserDefaults.standard.set(filesScreenshots, forKey: Self.screenshotsKey); runRules() }
    }
    var remindsAboutInstallers: Bool {
        didSet {
            UserDefaults.standard.set(remindsAboutInstallers, forKey: Self.installersKey)
            if remindsAboutInstallers { requestNotifications() }
        }
    }
    /// Off by default: once a day, installers for apps already installed go to the Trash.
    var trashesInstalledInstallers: Bool {
        didSet {
            UserDefaults.standard.set(trashesInstalledInstallers, forKey: Self.autoTrashKey)
            if trashesInstalledInstallers { requestNotifications() }
        }
    }
    private(set) var notificationsDenied = false

    @ObservationIgnored private let activity: ActivityModel
    @ObservationIgnored private let index: LibraryIndex
    @ObservationIgnored private var task: Task<Void, Never>?

    init(activity: ActivityModel, index: LibraryIndex) {
        self.activity = activity
        self.index = index
        filesScreenshots = UserDefaults.standard.bool(forKey: Self.screenshotsKey)
        remindsAboutInstallers = UserDefaults.standard.bool(forKey: Self.installersKey)
        trashesInstalledInstallers = UserDefaults.standard.bool(forKey: Self.autoTrashKey)
    }

    func refreshPlan() {
        plan = TidyPlan.desktop(desktop)
    }

    func tidyDesktop() {
        refreshPlan()
        guard !plan.moves.isEmpty else { return }
        activity.move(plan.moves, title: "Tidy Desktop")
        refreshPlan()
    }

    /// Checks the rules every minute for as long as Mrigora runs.
    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.runRules()
                try? await Task.sleep(for: Self.checkEvery)
            }
        }
    }

    func runRules(now: Date = Date()) {
        if filesScreenshots {
            let moves = ScreenshotRule.moves(in: screenshotFolder, now: now)
            if !moves.isEmpty { activity.move(moves, title: "Filed screenshots by month") }
        }
        if remindsAboutInstallers { remindAboutInstallers(now: now) }
        if trashesInstalledInstallers { trashInstalledInstallers(now: now) }
    }

    /// Once a day, after the Library has loaded. Everything is recorded in
    /// Activity, and a notification says what moved so it can be undone.
    private func trashInstalledInstallers(now: Date) {
        let lastRun = UserDefaults.standard.object(forKey: Self.lastAutoTrashKey) as? Date
        guard !index.isLoading, DailyReminder.isDue(lastShown: lastRun, now: now) else { return }
        UserDefaults.standard.set(now, forKey: Self.lastAutoTrashKey)
        let urls = AutoClean.installersForInstalledApps(stats: index.stats, items: index.items)
        guard !urls.isEmpty else { return }
        let entry = activity.trash(urls, title: "Cleared installers for apps you have", asksForPassword: false)
        guard !entry.items.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "Moved \(Plural.count(entry.items.count, "installer")) to the Trash"
        content.body = "\(ByteFormat.string(entry.bytes)) of installers for apps you already have. Open Activity to undo."
        content.userInfo = ["screen": NotificationRouter.activityScreen]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "auto-trash-installers", content: content, trigger: nil))
    }

    private func remindAboutInstallers(now: Date) {
        let lastShown = UserDefaults.standard.object(forKey: Self.lastReminderKey) as? Date
        let installers = index.stats.oldInstallers
        guard !index.isLoading, !installers.isEmpty, DailyReminder.isDue(lastShown: lastShown, now: now) else { return }
        UserDefaults.standard.set(now, forKey: Self.lastReminderKey)
        let content = UNMutableNotificationContent()
        content.title = "\(Plural.count(installers.count, "old installer")) to clear"
        content.body = "\(ByteFormat.string(installers.totalBytes)) of disk images and packages you've likely installed already. Open Mrigora to review them."
        content.userInfo = ["screen": CleanupList.oldInstallers.rawValue]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "old-installers", content: content, trigger: nil))
    }

    private func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
            Task { @MainActor in self.notificationsDenied = !granted }
        }
    }
}

/// Opens the list a Mrigora notification is about when it's clicked.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let activityScreen = "activity"
    private let navigation: Navigation

    @MainActor init(navigation: Navigation) {
        self.navigation = navigation
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let screen = response.notification.request.content.userInfo["screen"] as? String
        await MainActor.run {
            if screen == Self.activityScreen { navigation.screen = .activity }
            else if let screen, let list = CleanupList(rawValue: screen) { navigation.screen = .cleanupList(list) }
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
