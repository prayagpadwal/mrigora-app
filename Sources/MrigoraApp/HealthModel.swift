import AppKit
import MrigoraCore
import Observation

/// Samples the Mac every second: processor, memory, heat, network,
/// storage, what keeps it awake, the battery, and the busiest apps.
@MainActor @Observable
final class HealthModel {
    static let historyURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mrigora/health-history.json")
    /// Every second while someone is looking (the Health screen or the menu
    /// bar readings); otherwise only every ten seconds, for the history.
    private static let watchedInterval: Duration = .seconds(1)
    private static let idleInterval: Duration = .seconds(10)
    /// Processes are the slowest to read: every 2 s, and only while watched.
    private static let processEvery = 2
    private static let hourEvery: TimeInterval = 10, dayEvery: TimeInterval = 300, weekEvery: TimeInterval = 3_600

    enum Span: String, CaseIterable, Identifiable {
        case hour = "Hour", day = "Day", week = "Week"
        var id: Self { self }
    }

    struct Histories: Codable {
        var hour = HealthHistory(capacity: 360)
        var day = HealthHistory(capacity: 288)
        var week = HealthHistory(capacity: 168)
    }

    /// One app with its helpers added in, and its icon.
    struct AppUsage: Identifiable {
        let usage: AppGroup
        let icon: NSImage?
        var id: String { usage.id }
    }

    private(set) var cores: [Double] = []
    private(set) var cpu = 0.0
    let coreCounts = SystemReader.coreCounts()
    private(set) var memory: MemoryReading?
    private(set) var pressure = MemoryPressure.normal
    private(set) var heat = Heat.normal
    private(set) var storage: (available: Int64, total: Int64)?
    private(set) var download = 0.0
    private(set) var upload = 0.0
    private(set) var awake: [SystemReader.AwakeReason] = []
    private(set) var battery: BatteryReading?
    private(set) var busiest: [AppUsage] = []
    private(set) var histories = Histories()
    private(set) var hasSampled = false

    var score: HealthScore {
        let free = storage.map { Double($0.available) / Double(max($0.total, 1)) } ?? 1
        return HealthScore(cpu: cpu, pressure: pressure, heat: heat, storageFree: free)
    }

    func history(_ span: Span) -> HealthHistory {
        switch span {
        case .hour: histories.hour
        case .day: histories.day
        case .week: histories.week
        }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lastTicks: [CPUTicks] = []
    @ObservationIgnored private var lastNetwork: (received: UInt64, sent: UInt64)?
    @ObservationIgnored private var lastProcesses: [Int32: SystemReader.ProcessSnapshot] = [:]
    @ObservationIgnored private var lastProcessDate = Date()
    @ObservationIgnored private var lastSampleDate = Date()
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var lastHourSample = Date.distantPast
    @ObservationIgnored private var lastDaySample = Date()
    @ObservationIgnored private var lastWeekSample = Date()
    /// How many places show live readings now; sampling slows to a crawl at zero.
    @ObservationIgnored private var watchers = 0

    func watch() {
        watchers += 1
        if watchers == 1 { sample() }
    }

    func unwatch() {
        watchers = max(0, watchers - 1)
    }

    private var isWatched: Bool {
        watchers > 0 || UserDefaults.standard.bool(forKey: MenuBarReadings.key)
    }
    @ObservationIgnored private let persists: Bool

    init(persists: Bool = true) {
        self.persists = persists
        if persists, let data = try? Data(contentsOf: Self.historyURL),
           let saved = try? JSONDecoder().decode(Histories.self, from: data) {
            histories = saved
        }
    }

    func start() {
        guard task == nil else { return }
        lastTicks = SystemReader.cpuTicks()
        lastNetwork = SystemReader.networkBytes()
        lastProcesses = Dictionary(SystemReader.processes().map { ($0.pid, $0) }) { first, _ in first }
        lastSampleDate = Date()
        lastProcessDate = lastSampleDate
        task = Task { [weak self] in
            while !Task.isCancelled {
                let watched = self?.isWatched ?? false
                try? await Task.sleep(for: watched ? Self.watchedInterval : Self.idleInterval)
                guard let self else { return }
                // Reading the system (storage, every process) takes tens of
                // milliseconds, so it happens off the main thread.
                let readsProcesses = self.isWatched && self.tick.isMultiple(of: Self.processEvery)
                let readings = await Task.detached(priority: .utility) {
                    Readings.read(includingProcesses: readsProcesses)
                }.value
                self.apply(readings)
            }
        }
    }

    /// Everything one reading needs from the system, gathered off the main thread.
    private struct Readings: Sendable {
        let date: Date
        let ticks: [CPUTicks]
        let memory: MemoryReading?
        let pressure: MemoryPressure
        let storage: (available: Int64, total: Int64)?
        let network: (received: UInt64, sent: UInt64)
        /// Cheap enough to read every time, so the popover never shows "–".
        let battery: BatteryReading?
        /// Only read while Health is on screen.
        let processes: (awake: [SystemReader.AwakeReason], snapshots: [SystemReader.ProcessSnapshot])?

        static func read(includingProcesses: Bool) -> Readings {
            Readings(date: Date(), ticks: SystemReader.cpuTicks(), memory: SystemReader.memory(),
                     pressure: SystemReader.memoryPressure(), storage: SystemReader.storage(),
                     network: SystemReader.networkBytes(), battery: SystemReader.battery(),
                     processes: includingProcesses
                         ? (SystemReader.awakeReasons(), SystemReader.processes()) : nil)
        }
    }

    /// Takes one reading now; the report uses it without the timer.
    func sample() {
        apply(Readings.read(includingProcesses: isWatched && tick.isMultiple(of: Self.processEvery)))
    }

    private func apply(_ readings: Readings) {
        let now = readings.date
        let seconds = now.timeIntervalSince(lastSampleDate)
        lastSampleDate = now

        cores = CPUUsage.fractions(from: lastTicks, to: readings.ticks)
        lastTicks = readings.ticks
        cpu = CPUUsage.average(cores)

        memory = readings.memory
        pressure = readings.pressure
        heat = Heat(thermalState: ProcessInfo.processInfo.thermalState)
        storage = readings.storage
        let network = readings.network
        if let lastNetwork {
            download = Rate.perSecond(from: lastNetwork.received, to: network.received, seconds: seconds)
            upload = Rate.perSecond(from: lastNetwork.sent, to: network.sent, seconds: seconds)
        }
        lastNetwork = network
        battery = readings.battery

        if let processes = readings.processes {
            awake = processes.awake
            sampleProcesses(processes.snapshots, at: now)
        }
        recordHistory(at: now)
        tick += 1
        hasSampled = true
    }

    private func sampleProcesses(_ snapshots: [SystemReader.ProcessSnapshot], at now: Date) {
        let seconds = now.timeIntervalSince(lastProcessDate)
        lastProcessDate = now
        let usages = snapshots.map { snapshot in
            let last = lastProcesses[snapshot.pid] ?? snapshot
            return ProcessUsage(pid: snapshot.pid, name: snapshot.name,
                                cpu: ProcessUsage.cpuShare(fromNanos: last.cpuNanos, toNanos: snapshot.cpuNanos, seconds: seconds),
                                memory: snapshot.memory,
                                disk: ProcessUsage.diskRate(fromBytes: last.diskBytes, toBytes: snapshot.diskBytes, seconds: seconds),
                                watts: ProcessUsage.watts(fromNanojoules: last.energyNanojoules,
                                                          toNanojoules: snapshot.energyNanojoules, seconds: seconds))
        }
        lastProcesses = Dictionary(snapshots.map { ($0.pid, $0) }) { first, _ in first }
        let paths = Dictionary(snapshots.compactMap { snapshot in snapshot.path.map { (snapshot.pid, $0) } }) { first, _ in first }
        busiest = AppGroup.grouping(usages, paths: paths).map { group in
            let app = NSRunningApplication(processIdentifier: group.mainPID)
            let named = AppGroup(id: group.id, name: app?.localizedName ?? group.name, bundlePath: group.bundlePath,
                                 mainPID: group.mainPID, processCount: group.processCount,
                                 cpu: group.cpu, memory: group.memory, disk: group.disk, watts: group.watts)
            return AppUsage(usage: named, icon: app?.icon ?? group.bundlePath.map(Self.icon(forBundle:)))
        }
    }

    /// Icons of apps whose own process isn't running (only helpers are), read once each.
    private static var bundleIcons: [String: NSImage] = [:]

    private static func icon(forBundle path: String) -> NSImage {
        if let cached = bundleIcons[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        bundleIcons[path] = icon
        return icon
    }

    private func recordHistory(at now: Date) {
        let sample = HealthSample(date: now, cpu: cpu, memory: memory?.usedFraction ?? 0)
        if now.timeIntervalSince(lastHourSample) >= Self.hourEvery - 0.5 {
            histories.hour = histories.hour.appending(sample)
            lastHourSample = now
        }
        // Longer spans store the average since their last point, not one instant.
        if now.timeIntervalSince(lastDaySample) >= Self.dayEvery {
            histories.day = histories.day.appending(averaged(histories.hour, last: Int(Self.dayEvery / Self.hourEvery), at: now))
            lastDaySample = now
            save()
        }
        if now.timeIntervalSince(lastWeekSample) >= Self.weekEvery {
            histories.week = histories.week.appending(averaged(histories.day, last: Int(Self.weekEvery / Self.dayEvery), at: now))
            lastWeekSample = now
        }
    }

    private func averaged(_ history: HealthHistory, last count: Int, at date: Date) -> HealthSample {
        let recent = history.samples.suffix(count)
        return HealthSample(date: date, cpu: CPUUsage.average(recent.map(\.cpu)),
                            memory: CPUUsage.average(recent.map(\.memory)))
    }

    private func save() {
        guard persists else { return }
        do {
            try FileManager.default.createDirectory(at: Self.historyURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(histories).write(to: Self.historyURL, options: .atomic)
        } catch {
            NSLog("Mrigora: couldn't save Health history: \(error)")
        }
    }
}
