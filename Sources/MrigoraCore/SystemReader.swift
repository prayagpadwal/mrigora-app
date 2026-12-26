import Darwin
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

/// Reads the Mac's live state from public macOS interfaces. Every reader
/// returns nothing rather than failing when macOS won't say.
public enum SystemReader {
    /// Processor ticks for each core, in core order.
    public static func cpuTicks() -> [CPUTicks] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(count)).map { core in
            let base = core * Int(CPU_STATE_MAX)
            let tick = { (state: Int32) in UInt64(UInt32(bitPattern: info[base + Int(state)])) }
            return CPUTicks(user: tick(CPU_STATE_USER), system: tick(CPU_STATE_SYSTEM),
                            idle: tick(CPU_STATE_IDLE), nice: tick(CPU_STATE_NICE))
        }
    }

    /// Performance and efficiency cores; a Mac without both reports all as performance.
    public static func coreCounts() -> (performance: Int, efficiency: Int) {
        let performance = sysctlInt("hw.perflevel0.logicalcpu")
        let efficiency = sysctlInt("hw.perflevel1.logicalcpu")
        guard let performance, let efficiency else { return (ProcessInfo.processInfo.processorCount, 0) }
        return (performance, efficiency)
    }

    public static func memory() -> MemoryReading? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapUsed = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 ? Int64(swap.xsu_used) : 0
        return MemoryReading(
            pageSize: Int64(sysconf(_SC_PAGESIZE)), total: Int64(ProcessInfo.processInfo.physicalMemory),
            internalPages: Int64(stats.internal_page_count), purgeablePages: Int64(stats.purgeable_count),
            wiredPages: Int64(stats.wire_count), compressorPages: Int64(stats.compressor_page_count),
            externalPages: Int64(stats.external_page_count), swapUsed: swapUsed)
    }

    public static func memoryPressure() -> MemoryPressure {
        MemoryPressure(kernelLevel: sysctlInt("kern.memorystatus_vm_pressure_level") ?? 1)
    }

    /// Space on the startup disk, counted as Finder counts it.
    public static func storage() -> (available: Int64, total: Int64)? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let available = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity else { return nil }
        return (available, Int64(total))
    }

    /// Bytes received and sent by every network interface since boot,
    /// from the 64-bit counters (the 32-bit ones wrap at 4 GB).
    public static func networkBytes() -> (received: UInt64, sent: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return (0, 0) }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                if Int32(header.ifm_type) == RTM_IFINFO2 {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    // Skip the loopback interface: traffic within the Mac isn't network use.
                    if message.ifm_data.ifi_type != UInt8(IFT_LOOP) {
                        received &+= message.ifm_data.ifi_ibytes
                        sent &+= message.ifm_data.ifi_obytes
                    }
                }
                guard header.ifm_msglen > 0 else { break }
                offset += Int(header.ifm_msglen)
            }
        }
        return (received, sent)
    }

    /// One reading of a process: its processor time so far and its memory.
    public struct ProcessSnapshot: Sendable {
        public let pid: Int32
        public let name: String
        public let cpuNanos: UInt64
        public let memory: Int64
        /// Disk bytes read plus written, and energy used, since the process started.
        public let diskBytes: UInt64
        public let energyNanojoules: UInt64
        /// The executable's path, which tells which app a helper belongs to.
        public let path: String?
    }

    /// Every process this user can read. Processes owned by macOS that
    /// it won't describe are left out.
    public static func processes() -> [ProcessSnapshot] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [Int32](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<Int32>.size)))
        guard count > 0 else { return [] }
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return pids.prefix(count).compactMap { pid in
            guard pid > 0 else { return nil }
            var usage = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            guard status == 0 else { return nil }
            var nameBuffer = [CChar](repeating: 0, count: 256)
            proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
            // Processor times are in Mach time units, nanoseconds only on Intel.
            let ticks = usage.ri_user_time &+ usage.ri_system_time
            let nanos = ticks &* UInt64(timebase.numer) / UInt64(max(timebase.denom, 1))
            return ProcessSnapshot(pid: pid, name: String(decoding: nameBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), cpuNanos: nanos,
                                   memory: Int64(usage.ri_phys_footprint),
                                   diskBytes: usage.ri_diskio_bytesread &+ usage.ri_diskio_byteswritten,
                                   energyNanojoules: usage.ri_energy_nj, path: executablePath(pid))
        }
    }

    /// An app or process keeping the Mac (or its display) awake, and why.
    public struct AwakeReason: Sendable, Equatable {
        public let pid: Int32
        public let processName: String
        public let reason: String
        public let keepsDisplayOn: Bool

        public init(pid: Int32, processName: String, reason: String, keepsDisplayOn: Bool) {
            self.pid = pid
            self.processName = processName
            self.reason = reason
            self.keepsDisplayOn = keepsDisplayOn
        }

        /// The app a macOS service holds the Mac awake for, from reasons such as
        /// "… Background Assertion 1234 for com.example.App(FinishTask)".
        public var onBehalfOfBundleID: String? {
            guard let range = reason.range(of: #" for ([A-Za-z0-9.\-]+)\("#, options: .regularExpression) else { return nil }
            return String(reason[range].dropFirst(5).dropLast())
        }
    }

    public static func awakeReasons() -> [AwakeReason] {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let byProcess = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        let systemTypes: Set<String> = ["PreventUserIdleSystemSleep", "NoIdleSleepAssertion", "PreventSystemSleep"]
        let displayTypes: Set<String> = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]
        return byProcess.flatMap { pid, assertions in
            assertions.compactMap { assertion -> AwakeReason? in
                guard let type = assertion["AssertType"] as? String,
                      systemTypes.contains(type) || displayTypes.contains(type) else { return nil }
                let processName = assertion["Process Name"] as? String ?? "pid \(pid)"
                // powerd's own "while the display is on" hold isn't something an app is doing.
                guard processName != "powerd" else { return nil }
                return AwakeReason(pid: pid.int32Value, processName: processName,
                                   reason: assertion["AssertName"] as? String ?? "",
                                   keepsDisplayOn: displayTypes.contains(type))
            }
        }
        .sorted { $0.processName < $1.processName }
    }

    /// The internal battery, or nil on a Mac without one.
    public static func battery() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let percent = description[kIOPSCurrentCapacityKey] as? Int else { continue }
            let minutes = description[kIOPSTimeToEmptyKey] as? Int
            let smart = smartBattery()
            return BatteryReading(
                percent: percent, isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                isPluggedIn: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                minutesLeft: (minutes ?? -1) > 0 ? minutes : nil,
                cycleCount: smart["CycleCount"], maxCapacity: smart["NominalChargeCapacity"] ?? smart["AppleRawMaxCapacity"],
                designCapacity: smart["DesignCapacity"])
        }
        return nil
    }

    private static func smartBattery() -> [String: Int] {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return [:] }
        defer { IOObjectRelease(service) }
        var result: [String: Int] = [:]
        // Nominal charge capacity is what System Settings' Maximum Capacity uses.
        for key in ["CycleCount", "NominalChargeCapacity", "AppleRawMaxCapacity", "DesignCapacity"] {
            if let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int {
                result[key] = value
            }
        }
        return result
    }

    private static func executablePath(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : nil
    }
}
