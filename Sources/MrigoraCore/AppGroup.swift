import Foundation

/// One app with all its helper processes added together, like Activity
/// Monitor's "All Processes, Hierarchically" collapsed to the app.
public struct AppGroup: Sendable, Identifiable, Equatable {
    /// The app's bundle path, or "pid:<n>" for a process outside any app.
    public let id: String
    public let name: String
    public let bundlePath: String?
    /// The app's own process when it's running, else its lowest pid.
    public let mainPID: Int32
    public let processCount: Int
    /// Share of one core, summed over the app's processes.
    public let cpu: Double
    public let memory: Int64
    /// Disk bytes per second and power in watts, summed over the app's processes.
    public let disk: Double
    public let watts: Double

    public init(id: String, name: String, bundlePath: String?, mainPID: Int32, processCount: Int,
                cpu: Double, memory: Int64, disk: Double = 0, watts: Double = 0) {
        self.id = id
        self.name = name
        self.bundlePath = bundlePath
        self.mainPID = mainPID
        self.processCount = processCount
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.watts = watts
    }

    /// The outermost `.app` the executable sits in: helpers nested deep in
    /// a framework still belong to the app the user opened.
    public static func bundlePath(forExecutable path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    /// Groups processes by their app. `paths` maps pid to executable path;
    /// a process without one, or outside any app, stays on its own.
    public static func grouping(_ usages: [ProcessUsage], paths: [Int32: String]) -> [AppGroup] {
        let byKey = Dictionary(grouping: usages) { usage in
            paths[usage.pid].flatMap(bundlePath(forExecutable:)) ?? "pid:\(usage.pid)"
        }
        return byKey.map { key, members in
            let bundle = key.hasPrefix("pid:") ? nil : key
            let main = bundle.flatMap { bundle in
                members.filter { isMainExecutable(paths[$0.pid], of: bundle) }.min { $0.pid < $1.pid }
            } ?? members.min { $0.pid < $1.pid }!
            let name = bundle.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? main.name
            return AppGroup(id: key, name: name, bundlePath: bundle, mainPID: main.pid, processCount: members.count,
                            cpu: members.reduce(0) { $0 + $1.cpu }, memory: members.reduce(0) { $0 + $1.memory },
                            disk: members.reduce(0) { $0 + $1.disk }, watts: members.reduce(0) { $0 + $1.watts })
        }
    }

    /// True for the app's own binary, `<bundle>/Contents/MacOS/<name>`, not a nested helper.
    private static func isMainExecutable(_ path: String?, of bundle: String) -> Bool {
        guard let path, path.hasPrefix(bundle + "/Contents/MacOS/") else { return false }
        return !path.dropFirst(bundle.count).contains(".app/")
    }
}
