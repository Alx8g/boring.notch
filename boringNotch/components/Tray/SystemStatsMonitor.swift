//
//  SystemStatsMonitor.swift
//  boringNotch
//
//  Live CPU, memory, disk and network readings for the Tray's stats strip.
//  Sampled once a second, and only while started (the strip starts it on appear and stops it on disappear).
//

import Foundation
import Darwin

@MainActor
final class SystemStatsMonitor: ObservableObject {
    /// 0...1
    @Published private(set) var cpu: Double = 0
    /// 0...1, "memory used" the way Activity Monitor counts it (app + wired + compressed).
    @Published private(set) var memory: Double = 0
    @Published private(set) var diskFreeBytes: Int64 = 0
    @Published private(set) var downBytesPerSecond: Double = 0
    @Published private(set) var upBytesPerSecond: Double = 0

    private var timer: Timer?
    private var lastCPU: (busy: UInt64, total: UInt64)?
    private var lastNetwork: (down: UInt64, up: UInt64, at: Date)?

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        lastCPU = nil
        lastNetwork = nil
    }

    private func sample() {
        if let ticks = Self.cpuTicks() {
            if let last = lastCPU, ticks.total > last.total {
                cpu = Double(ticks.busy - last.busy) / Double(ticks.total - last.total)
            }
            lastCPU = ticks
        }
        if let used = Self.memoryUsedFraction() {
            memory = used
        }
        diskFreeBytes = Self.diskFree()
        if let net = Self.networkBytes() {
            let now = Date()
            if let last = lastNetwork {
                let elapsed = now.timeIntervalSince(last.at)
                if elapsed > 0 {
                    // The kernel's interface counters are 32-bit and wrap; a wrapped sample just reads as zero.
                    downBytesPerSecond = net.down >= last.down ? Double(net.down - last.down) / elapsed : 0
                    upBytesPerSecond = net.up >= last.up ? Double(net.up - last.up) / elapsed : 0
                }
            }
            lastNetwork = (net.down, net.up, now)
        }
    }

    // MARK: - Readings

    private static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0)
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)
        return (user + system + nice, user + system + idle + nice)
    }

    private static func memoryUsedFraction() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let pageSize = Double(sysconf(Int32(_SC_PAGESIZE)))
        let appPages = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        let usedPages = appPages + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        return min(1, Double(usedPages) * pageSize / total)
    }

    private static func diskFree() -> Int64 {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    /// Bytes in and out across Wi-Fi / Ethernet / cellular interfaces (VPN tunnels and loopback are skipped, so traffic isn't counted twice).
    private static func networkBytes() -> (down: UInt64, up: UInt64)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }

        var down: UInt64 = 0
        var up: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_LINK),
                  entry.pointee.ifa_flags & UInt32(IFF_UP) != 0,
                  entry.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = entry.pointee.ifa_data else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            down += UInt64(counters.ifi_ibytes)
            up += UInt64(counters.ifi_obytes)
        }
        return (down, up)
    }
}
