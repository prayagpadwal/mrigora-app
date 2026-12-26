import Foundation

/// Processor time one core spent in each state, in ticks since boot.
public struct CPUTicks: Sendable, Equatable {
    public let user, system, idle, nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    var busy: UInt64 { user &+ system &+ nice }
}

public enum CPUUsage {
    /// How busy each core was between two readings, 0...1.
    public static func fractions(from old: [CPUTicks], to new: [CPUTicks]) -> [Double] {
        zip(old, new).map { before, after in
            let busy = Double(after.busy &- before.busy)
            let total = busy + Double(after.idle &- before.idle)
            return total > 0 ? busy / total : 0
        }
    }

    public static func average(_ cores: [Double]) -> Double {
        cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count)
    }
}

/// Memory as Activity Monitor counts it.
public struct MemoryReading: Sendable, Equatable {
    public let total: Int64
    /// Memory apps are using.
    public let app: Int64
    /// Memory macOS keeps for itself and can't move.
    public let wired: Int64
    /// Memory squeezed to make room.
    public let compressed: Int64
    /// Copies of files kept to open them faster; given back when needed.
    public let cachedFiles: Int64
    public let swapUsed: Int64

    public init(pageSize: Int64, total: Int64, internalPages: Int64, purgeablePages: Int64, wiredPages: Int64,
                compressorPages: Int64, externalPages: Int64, swapUsed: Int64) {
        self.total = total
        app = (internalPages - purgeablePages) * pageSize
        wired = wiredPages * pageSize
        compressed = compressorPages * pageSize
        cachedFiles = (externalPages + purgeablePages) * pageSize
        self.swapUsed = swapUsed
    }

    public var used: Int64 { app + wired + compressed }
    public var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

public enum MemoryPressure: Int, Sendable {
    case normal = 1, tight = 2, critical = 4

    public init(kernelLevel: Int) {
        self = MemoryPressure(rawValue: kernelLevel) ?? .normal
    }

    public var title: String {
        switch self {
        case .normal: "Normal"
        case .tight: "Tight"
        case .critical: "Critical"
        }
    }

    public var explanation: String {
        switch self {
        case .normal: "Apps have the memory they need."
        case .tight: "macOS is squeezing memory to make room, so things can slow down."
        case .critical: "Memory has run out; apps will be slow until some quit."
        }
    }
}

public enum Heat: Int, Sendable, CaseIterable {
    case normal, warm, hot, veryHot

    public init(thermalState: ProcessInfo.ThermalState) {
        self = switch thermalState {
        case .nominal: .normal
        case .fair: .warm
        case .serious: .hot
        case .critical: .veryHot
        @unknown default: .normal
        }
    }

    public var title: String {
        switch self {
        case .normal: "Normal"
        case .warm: "Warm"
        case .hot: "Hot"
        case .veryHot: "Very hot"
        }
    }

    public var explanation: String {
        switch self {
        case .normal: "The chip is running cool."
        case .warm: "The chip is warm; fans may spin up."
        case .hot: "The chip is hot, so macOS is slowing it down to cool off."
        case .veryHot: "The chip is very hot and running much slower to protect itself."
        }
    }
}

public enum Rate {
    /// Growth of a counter per second; a counter that went back (it was reset) counts as zero.
    public static func perSecond(from old: UInt64, to new: UInt64, seconds: Double) -> Double {
        guard seconds > 0, new >= old else { return 0 }
        return Double(new - old) / seconds
    }
}

/// One number for how the Mac is doing, and what would help most.
public struct HealthScore: Sendable, Equatable {
    public enum Rating: String, Sendable {
        case excellent = "Excellent", good = "Good", fair = "Fair", poor = "Poor"
    }

    public let value: Int
    public let rating: Rating
    /// What would help most, or nil when nothing needs doing.
    public let advice: String?

    /// - Parameters:
    ///   - cpu: average processor use, 0...1.
    ///   - storageFree: share of the disk still available, 0...1.
    public init(cpu: Double, pressure: MemoryPressure, heat: Heat, storageFree: Double) {
        let penalties: [(Double, String)] = [
            (max(0, cpu - 0.5) * 60, "The processor is busy. The apps listed under Using the Most are doing the work."),
            (pressure == .critical ? 50 : pressure == .tight ? 25 : 0,
             "Your memory is running short. Quitting apps you aren't using would help most."),
            ([0, 10, 25, 40][heat.rawValue], "Your Mac is running hot. Give it air and close heavy apps."),
            (storageFree < 0.05 ? 35 : storageFree < 0.1 ? 20 : 0,
             "Your storage is nearly full. The Make Space lists show what can go."),
        ]
        value = Int(max(0, min(100, 100 - penalties.map(\.0).reduce(0, +))).rounded())
        rating = value >= 90 ? .excellent : value >= 75 ? .good : value >= 50 ? .fair : .poor
        advice = penalties.filter { $0.0 > 0 }.max { $0.0 < $1.0 }?.1
    }
}

/// One process's share of the processor and memory.
public struct ProcessUsage: Sendable, Identifiable, Equatable {
    public let pid: Int32
    public let name: String
    /// Share of one core: 1.5 means one and a half cores, as Activity Monitor shows 150%.
    public let cpu: Double
    public let memory: Int64
    /// Bytes read from and written to disk per second.
    public let disk: Double
    /// Power the process draws, as macOS measures it.
    public let watts: Double

    public var id: Int32 { pid }

    public init(pid: Int32, name: String, cpu: Double, memory: Int64, disk: Double = 0, watts: Double = 0) {
        self.pid = pid
        self.name = name
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.watts = watts
    }

    public static func watts(fromNanojoules old: UInt64, toNanojoules new: UInt64, seconds: Double) -> Double {
        Rate.perSecond(from: old, to: new, seconds: seconds) / 1_000_000_000
    }

    public static func diskRate(fromBytes old: UInt64, toBytes new: UInt64, seconds: Double) -> Double {
        Rate.perSecond(from: old, to: new, seconds: seconds)
    }

    public static func cpuShare(fromNanos old: UInt64, toNanos new: UInt64, seconds: Double) -> Double {
        Rate.perSecond(from: old, to: new, seconds: seconds) / 1_000_000_000
    }

    public static func top<Value: Comparable>(_ list: [ProcessUsage], by value: KeyPath<ProcessUsage, Value>,
                                              count: Int) -> [ProcessUsage] {
        Array(list.sorted { $0[keyPath: value] > $1[keyPath: value] }.prefix(count))
    }
}

public struct BatteryReading: Sendable, Equatable {
    public let percent: Int
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let minutesLeft: Int?
    public let cycleCount: Int?
    public let maxCapacity: Int?
    public let designCapacity: Int?

    public init(percent: Int, isCharging: Bool, isPluggedIn: Bool, minutesLeft: Int?, cycleCount: Int?,
                maxCapacity: Int?, designCapacity: Int?) {
        self.percent = percent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.minutesLeft = minutesLeft
        self.cycleCount = cycleCount
        self.maxCapacity = maxCapacity
        self.designCapacity = designCapacity
    }

    /// The most it holds now against new, as a percentage.
    public var healthPercent: Int? {
        guard let maxCapacity, let designCapacity, designCapacity > 0 else { return nil }
        return min(100, Int((Double(maxCapacity) / Double(designCapacity) * 100).rounded()))
    }

    /// Apple suggests service once a battery holds under 80% of new.
    public var condition: String {
        guard let healthPercent else { return "Unknown" }
        return healthPercent >= 80 ? "Normal" : "Service recommended"
    }
}

public struct HealthSample: Sendable, Equatable, Codable {
    public let date: Date
    public let cpu: Double
    public let memory: Double

    public init(date: Date, cpu: Double, memory: Double) {
        self.date = date
        self.cpu = cpu
        self.memory = memory
    }
}

/// Recent readings, oldest first, capped so it never grows without end.
public struct HealthHistory: Sendable, Equatable, Codable {
    public let capacity: Int
    public private(set) var samples: [HealthSample] = []

    public init(capacity: Int) {
        self.capacity = capacity
    }

    public func appending(_ sample: HealthSample) -> HealthHistory {
        var copy = self
        copy.samples = Array((samples + [sample]).suffix(capacity))
        return copy
    }

    public var averageCPU: Double { CPUUsage.average(samples.map(\.cpu)) }
    public var peakCPU: Double { samples.map(\.cpu).max() ?? 0 }
    public var averageMemory: Double { CPUUsage.average(samples.map(\.memory)) }
}
