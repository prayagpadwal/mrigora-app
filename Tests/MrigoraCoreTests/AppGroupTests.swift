import Foundation
import Testing
@testable import MrigoraCore

@Suite struct AppGroupTests {
    private let chrome = "/Applications/Google Chrome.app"
    private var helper: String {
        chrome + "/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
    }

    @Test func aHelperBelongsToTheOutermostApp() {
        #expect(AppGroup.bundlePath(forExecutable: helper) == chrome)
        #expect(AppGroup.bundlePath(forExecutable: chrome + "/Contents/MacOS/Google Chrome") == chrome)
        #expect(AppGroup.bundlePath(forExecutable: "/usr/sbin/bluetoothd") == nil)
    }

    @Test func groupsAddUpProcessorAndMemoryAndCountHelpers() {
        let usages = [
            ProcessUsage(pid: 10, name: "Google Chrome", cpu: 0.2, memory: 300),
            ProcessUsage(pid: 11, name: "Google Chrome Helper (Renderer)", cpu: 0.5, memory: 700),
            ProcessUsage(pid: 12, name: "Google Chrome Helper", cpu: 0.1, memory: 100),
            ProcessUsage(pid: 20, name: "bluetoothd", cpu: 0.05, memory: 50),
        ]
        let paths: [Int32: String] = [
            10: chrome + "/Contents/MacOS/Google Chrome",
            11: helper,
            12: chrome + "/Contents/Frameworks/x.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper",
            20: "/usr/sbin/bluetoothd",
        ]

        let groups = AppGroup.grouping(usages, paths: paths)
        let browser = groups.first { $0.name == "Google Chrome" }

        #expect(groups.count == 2)
        #expect(browser?.processCount == 3)
        #expect(abs((browser?.cpu ?? 0) - 0.8) < 0.0001)
        #expect(browser?.memory == 1_100)
        #expect(browser?.mainPID == 10)
        #expect(browser?.bundlePath == chrome)
        #expect(groups.first { $0.name == "bluetoothd" }?.processCount == 1)
    }

    @Test func helpersWithoutTheirMainProcessStillGroupUnderTheAppName() {
        let usages = [ProcessUsage(pid: 31, name: "Helper", cpu: 0, memory: 5),
                      ProcessUsage(pid: 30, name: "Helper", cpu: 0, memory: 5)]
        let paths: [Int32: String] = [30: helper, 31: helper]

        let groups = AppGroup.grouping(usages, paths: paths)

        #expect(groups.map(\.name) == ["Google Chrome"])
        #expect(groups.first?.mainPID == 30)
    }

    @Test func processesWithNoPathStayAlone() {
        let usages = [ProcessUsage(pid: 1, name: "launchd", cpu: 0, memory: 1),
                      ProcessUsage(pid: 2, name: "kernel_task", cpu: 0, memory: 1)]

        #expect(AppGroup.grouping(usages, paths: [:]).count == 2)
    }
}

@Suite struct EnergyAndDiskTests {
    @Test func energyBecomesWattsAndDiskBecomesBytesPerSecond() {
        // 3 J over 2 s is 1.5 W; 4 MB over 2 s is 2 MB/s.
        #expect(ProcessUsage.watts(fromNanojoules: 1_000_000_000, toNanojoules: 4_000_000_000, seconds: 2) == 1.5)
        #expect(ProcessUsage.diskRate(fromBytes: 1_000_000, toBytes: 5_000_000, seconds: 2) == 2_000_000)
    }

    @Test func aCounterThatWentBackwardsCountsAsZero() {
        // A pid reused by a new process starts its counters again.
        #expect(ProcessUsage.watts(fromNanojoules: 9, toNanojoules: 1, seconds: 1) == 0)
    }

    @Test func groupsAddUpEnergyAndDisk() {
        let usages = [ProcessUsage(pid: 1, name: "A", cpu: 0, memory: 0, disk: 100, watts: 0.5),
                      ProcessUsage(pid: 2, name: "A Helper", cpu: 0, memory: 0, disk: 300, watts: 1.0)]
        let paths: [Int32: String] = [1: "/Applications/A.app/Contents/MacOS/A",
                                      2: "/Applications/A.app/Contents/XPCServices/H.xpc/Contents/MacOS/H"]

        let group = AppGroup.grouping(usages, paths: paths).first

        #expect(group?.disk == 400)
        #expect(group?.watts == 1.5)
    }
}
