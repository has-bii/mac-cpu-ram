import Darwin
import Foundation

func sampleTopApps() async -> TopAppsSampling.Sample {
    let processes = sampleProcesses()
    // Close the interval after reading counters, in the same Mach ticks as rusage.
    return (mach_absolute_time(), processes)
}

func sampleRAM() -> RAMBreakdown? {
    let installedBytes = ProcessInfo.processInfo.physicalMemory
    guard installedBytes > 0 else { return nil }

    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    var pageSize: vm_size_t = 0
    guard host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }

    var stats = vm_statistics64_data_t()
    let expectedCount = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
    var count = expectedCount
    let result = withUnsafeMutablePointer(to: &stats) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(expectedCount)) {
            host_statistics64(host, HOST_VM_INFO64, $0, &count)
        }
    }
    guard result == KERN_SUCCESS, count == expectedCount else { return nil }

    // Internal pages exclude file-backed cache. Count physical compressor pages, not their uncompressed contents.
    let appPages = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
    return RAMBreakdown(
        app: UInt64(appPages) * UInt64(pageSize),
        wired: UInt64(stats.wire_count) * UInt64(pageSize),
        compressed: UInt64(stats.compressor_page_count) * UInt64(pageSize),
        installed: installedBytes
    )
}

private func readProcessUsage(_ pid: pid_t) -> rusage_info_v2? {
    var usage = rusage_info_v2()
    let status = withUnsafeMutableBytes(of: &usage) {
        proc_pid_rusage(pid, RUSAGE_INFO_V2, $0.baseAddress?.assumingMemoryBound(to: rusage_info_t?.self))
    }
    return status == 0 ? usage : nil
}

private struct ProcessWallStart: Equatable {
    let seconds: UInt64
    let microseconds: UInt64
}

private func readProcessWallStart(_ pid: pid_t) -> ProcessWallStart? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
          info.pbi_start_tvsec != 0 || info.pbi_start_tvusec != 0 else { return nil }
    return ProcessWallStart(seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
}

private func sampleProcesses() -> (footprints: [ProcessFootprint], cpuTimes: [ProcessCPUTime])? {
    let estimated = proc_listallpids(nil, 0)
    guard estimated > 0 else { return nil }
    var pids = [pid_t](repeating: 0, count: Int(estimated) * 2)
    let capacity = Int32(pids.count * MemoryLayout<pid_t>.stride)
    let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, capacity) }
    guard count > 0 else { return nil }
    var pathBytes = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    var footprints: [ProcessFootprint] = []
    var cpuTimes: [ProcessCPUTime] = []
    for pid in pids.prefix(Int(count)) where pid > 0 {
        if Task.isCancelled { return nil }
        // Bracket the path lookup so a recycled PID cannot pair an old path with new counters.
        guard let start = readProcessUsage(pid)?.ri_proc_start_abstime else { continue }
        let wallStart = start == 0 ? readProcessWallStart(pid) : nil
        let capacity = UInt32(pathBytes.count)
        let length = pathBytes.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, capacity) }
        guard length > 0, let usage = readProcessUsage(pid), usage.ri_proc_start_abstime == start else { continue }
        // A verified wall-clock start can keep RAM attribution, but cannot date CPU ticks.
        if start == 0 {
            guard let wallStart, wallStart == readProcessWallStart(pid) else { continue }
        }
        let executablePath = String(decoding: pathBytes.prefix(Int(length)), as: UTF8.self)
        let attributionKey = ProcessAttributionKey(pid: pid, executablePath: executablePath)
        footprints.append(ProcessFootprint(attributionKey: attributionKey, bytes: usage.ri_phys_footprint))
        if start != 0 {
            cpuTimes.append(ProcessCPUTime(attributionKey: attributionKey, startAbstime: start,
                                           cpuTicks: usage.ri_user_time + usage.ri_system_time))
        }
    }
    return (footprints, cpuTimes)
}

func sampleCPU() -> CPUTicks? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    var stats = host_cpu_load_info_data_t()
    let expectedCount = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
    var count = expectedCount
    let result = withUnsafeMutablePointer(to: &stats) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(expectedCount)) {
            host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
        }
    }
    guard result == KERN_SUCCESS, count == expectedCount else { return nil }

    // Mach tuple order: CPU_STATE_USER, CPU_STATE_SYSTEM, CPU_STATE_IDLE, CPU_STATE_NICE.
    let (user, system, idle, nice) = stats.cpu_ticks
    return CPUTicks(user: user, system: system, nice: nice, idle: idle)
}

func sampleLogicalCPUs() -> [CPUTicks]? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    var cpuCount: natural_t = 0
    var info: processor_info_array_t?
    var count: mach_msg_type_number_t = 0
    guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &count) == KERN_SUCCESS,
          let info else { return nil }
    defer { vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride)) }

    let stride = Int(CPU_STATE_MAX)
    guard cpuCount > 0, Int(count) == Int(cpuCount) * stride else { return nil }
    return (0..<Int(cpuCount)).map { cpu in
        let ticks = info.advanced(by: cpu * stride)
        return CPUTicks(
            user: UInt32(bitPattern: ticks[Int(CPU_STATE_USER)]),
            system: UInt32(bitPattern: ticks[Int(CPU_STATE_SYSTEM)]),
            nice: UInt32(bitPattern: ticks[Int(CPU_STATE_NICE)]),
            idle: UInt32(bitPattern: ticks[Int(CPU_STATE_IDLE)])
        )
    }
}
