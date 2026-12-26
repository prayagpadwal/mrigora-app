import Foundation
import Testing
@testable import MrigoraCore

private let gb: Int64 = 1_073_741_824

@Suite struct CPUUsageTests {
    @Test func measuresBusyTimeBetweenTwoReadingsPerCore() {
        let before = [CPUTicks(user: 100, system: 50, idle: 850, nice: 0), CPUTicks(user: 0, system: 0, idle: 1_000, nice: 0)]
        let after = [CPUTicks(user: 160, system: 90, idle: 950, nice: 0), CPUTicks(user: 10, system: 0, idle: 1_090, nice: 0)]

        let cores = CPUUsage.fractions(from: before, to: after)

        #expect(cores == [0.5, 0.1])
        #expect(abs(CPUUsage.average(cores) - 0.3) < 0.000_001)
    }

    @Test func treatsACoreWithNoTicksAsIdle() {
        let same = [CPUTicks(user: 5, system: 5, idle: 5, nice: 0)]
        #expect(CPUUsage.fractions(from: same, to: same) == [0])
        #expect(CPUUsage.fractions(from: [], to: same).isEmpty)
    }
}

@Suite struct MemoryReadingTests {
    @Test func addsUpUsedMemoryTheWayActivityMonitorDoes() {
        let page: Int64 = 16_384
        let memory = MemoryReading(pageSize: page, total: 16 * gb, internalPages: 600_000, purgeablePages: 10_000,
                                   wiredPages: 180_000, compressorPages: 50_000, externalPages: 100_000,
                                   swapUsed: 2 * gb)

        #expect(memory.app == 590_000 * page)
        #expect(memory.wired == 180_000 * page)
        #expect(memory.compressed == 50_000 * page)
        #expect(memory.used == memory.app + memory.wired + memory.compressed)
        #expect(memory.cachedFiles == 110_000 * page)
        #expect(abs(memory.usedFraction - Double(memory.used) / Double(16 * gb)) < 0.0001)
    }
}

@Suite struct PlainWordsTests {
    @Test func describesHeatFromMacOSThermalState() {
        #expect(Heat(thermalState: .nominal) == .normal)
        #expect(Heat(thermalState: .fair) == .warm)
        #expect(Heat(thermalState: .serious) == .hot)
        #expect(Heat(thermalState: .critical) == .veryHot)
        #expect(Heat.normal.title == "Normal")
    }

    @Test func describesMemoryPressureFromTheKernelLevel() {
        #expect(MemoryPressure(kernelLevel: 1) == .normal)
        #expect(MemoryPressure(kernelLevel: 2) == .tight)
        #expect(MemoryPressure(kernelLevel: 4) == .critical)
        #expect(MemoryPressure(kernelLevel: 99) == .normal)
    }
}

@Suite struct RateTests {
    @Test func turnsCounterGrowthIntoAPerSecondRate() {
        #expect(Rate.perSecond(from: 1_000, to: 3_000, seconds: 2) == 1_000)
    }

    @Test func treatsACounterThatWentBackwardsAsZero() {
        // Interfaces reset their counters when they reconnect.
        #expect(Rate.perSecond(from: 5_000, to: 100, seconds: 1) == 0)
        #expect(Rate.perSecond(from: 0, to: 100, seconds: 0) == 0)
    }
}

@Suite struct HealthScoreTests {
    @Test func aQuietMacIsExcellent() {
        let score = HealthScore(cpu: 0.1, pressure: .normal, heat: .normal, storageFree: 0.4)
        #expect(score.value == 100)
        #expect(score.rating == .excellent)
        #expect(score.advice == nil)
    }

    @Test func tightMemoryCostsMostAndIsWhatTheAdviceNames() {
        let score = HealthScore(cpu: 0.6, pressure: .tight, heat: .normal, storageFree: 0.4)
        #expect(score.value < 80)
        #expect(score.rating == .fair || score.rating == .good)
        #expect(score.advice?.contains("memory") == true)
    }

    @Test func aHotBusyNearlyFullMacIsPoorAndNeverBelowZero() {
        let score = HealthScore(cpu: 1.0, pressure: .critical, heat: .veryHot, storageFree: 0.02)
        #expect(score.rating == .poor)
        #expect(score.value >= 0)
    }

    @Test func lowStorageIsCalledOut() {
        let score = HealthScore(cpu: 0.1, pressure: .normal, heat: .normal, storageFree: 0.04)
        #expect(score.advice?.contains("storage") == true)
    }
}

@Suite struct ProcessUsageTests {
    @Test func measuresProcessorShareAsActivityMonitorDoes() {
        // 1.5 s of processor time in 1 s of wall time is 150%: one and a half cores.
        #expect(ProcessUsage.cpuShare(fromNanos: 1_000_000_000, toNanos: 2_500_000_000, seconds: 1) == 1.5)
        #expect(ProcessUsage.cpuShare(fromNanos: 5, toNanos: 1, seconds: 1) == 0)
    }

    @Test func picksTheBusiestFirst() {
        let list = [ProcessUsage(pid: 1, name: "a", cpu: 0.1, memory: 9 * gb),
                    ProcessUsage(pid: 2, name: "b", cpu: 1.2, memory: 1 * gb),
                    ProcessUsage(pid: 3, name: "c", cpu: 0.5, memory: 3 * gb)]
        #expect(ProcessUsage.top(list, by: \.cpu, count: 2).map(\.name) == ["b", "c"])
        #expect(ProcessUsage.top(list, by: \.memory, count: 1).map(\.name) == ["a"])
    }
}

@Suite struct BatteryReadingTests {
    @Test func healthIsTheMostItHoldsNowAgainstNew() {
        let battery = BatteryReading(percent: 72, isCharging: false, isPluggedIn: false, minutesLeft: 240,
                                     cycleCount: 214, maxCapacity: 4_550, designCapacity: 5_000)
        #expect(battery.healthPercent == 91)
        #expect(battery.condition == "Normal")
        #expect(BatteryReading(percent: 50, isCharging: false, isPluggedIn: false, minutesLeft: nil,
                               cycleCount: 1_200, maxCapacity: 3_500, designCapacity: 5_000).condition == "Service recommended")
    }
}

@Suite struct HealthHistoryTests {
    @Test func keepsTheNewestSamplesUpToItsCapacity() {
        let start = Date(timeIntervalSince1970: 0)
        let history = (0..<10).reduce(HealthHistory(capacity: 4)) { history, i in
            history.appending(HealthSample(date: start.addingTimeInterval(Double(i)), cpu: Double(i) / 10, memory: 0.5))
        }
        #expect(history.samples.count == 4)
        #expect(history.samples.first?.cpu == 0.6)
        #expect(abs(history.averageCPU - 0.75) < 0.0001)
        #expect(history.peakCPU == 0.9)
    }
}

/// The real readers on this Mac return believable numbers.
@Suite struct SystemReaderTests {
    @Test func readsThisMac() throws {
        let cores = SystemReader.cpuTicks()
        #expect(cores.count == ProcessInfo.processInfo.processorCount)

        let memory = try #require(SystemReader.memory())
        #expect(memory.total == Int64(ProcessInfo.processInfo.physicalMemory))
        #expect(memory.used > 0 && memory.used <= memory.total)

        let storage = try #require(SystemReader.storage())
        #expect(storage.available > 0 && storage.available < storage.total)

        let network = SystemReader.networkBytes()
        #expect(network.received > 0)

        let processes = SystemReader.processes()
        #expect(processes.contains { $0.pid == ProcessInfo.processInfo.processIdentifier })
        #expect(SystemReader.coreCounts().performance + SystemReader.coreCounts().efficiency
                == ProcessInfo.processInfo.processorCount)
    }
}

@Suite struct AwakeReasonTests {
    @Test func findsTheAppASystemServiceIsKeepingAwakeFor() {
        let held = SystemReader.AwakeReason(
            pid: 100, processName: "runningboardd",
            reason: "app<application.com.example.App.1234(501)>:Shared Background Assertion 1234 for com.example.App(FinishTask)",
            keepsDisplayOn: false)
        #expect(held.onBehalfOfBundleID == "com.example.App")

        let direct = SystemReader.AwakeReason(pid: 1, processName: "Example", reason: "Playing audio", keepsDisplayOn: false)
        #expect(direct.onBehalfOfBundleID == nil)
    }
}
