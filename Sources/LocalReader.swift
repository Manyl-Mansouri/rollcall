import Foundation
import IOKit

/// Reads this Mac through system calls, so nothing is launched while the panel is closed.
final class LocalReader {
    private var ticks: (busy: UInt64, all: UInt64)?
    private let chip: String, ram: Double, boot: Double

    /// Only laptops have a battery.
    static var isLaptop: Bool {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return false }
        IOObjectRelease(battery); return true
    }

    init() {
        chip = Self.string("machdep.cpu.brand_string")
        ram = Double(ProcessInfo.processInfo.physicalMemory)
        var tv = timeval(); var size = MemoryLayout<timeval>.size
        sysctlbyname("kern.boottime", &tv, &size, nil, 0)
        boot = Double(tv.tv_sec)
    }

    func read(withProcesses: Bool) -> Sample {
        var s = Sample()
        s.chip = chip; s.ram = ram; s.boot = boot; s.memTotal = ram
        s.cpu = cpu()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        var vm = vm_statistics64(); var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &vm) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) } }
        let pages = Double(vm.internal_page_count) - Double(vm.purgeable_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
        s.memUsed = max(0, pages) * Double(getpagesize())

        var swap = xsw_usage(); var size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0); s.swap = Double(swap.xsu_used)
        var p: Int32 = 1; size = 4
        sysctlbyname("kern.memorystatus_vm_pressure_level", &p, &size, nil, 0); s.pressure = Int(p)

        var fs = statfs()
        if statfs("/System/Volumes/Data", &fs) == 0 {
            let b = Double(fs.f_bsize)
            s.disks = [Disk(name: "Disk", used: Double(fs.f_blocks - fs.f_bavail) * b, total: Double(fs.f_blocks) * b)]
        }
        s.gpu = gpu()
        (s.netIn, s.netOut) = net()
        if withProcesses { s.procs = processes() }
        return s
    }

    private func cpu() -> Double {
        var info = host_cpu_load_info(); var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) } }
        let t = info.cpu_ticks   // user, system, idle, nice
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3), all = busy + UInt64(t.2)
        defer { ticks = (busy, all) }
        guard let old = ticks, all > old.all, busy >= old.busy else { return 0 }
        return 100 * Double(busy - old.busy) / Double(all - old.all)
    }

    private func gpu() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
        return (stats?["Device Utilization %"] as? NSNumber)?.doubleValue
    }

    /// 64-bit counters for the physical (en*) interfaces.
    private func net() -> (Double, Double) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]; var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0 else { return (0, 0) }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return (0, 0) }
        var i = 0, inb = 0.0, outb = 0.0
        buf.withUnsafeBytes { raw in
            while i + MemoryLayout<if_msghdr>.size <= len {
                let h = raw.loadUnaligned(fromByteOffset: i, as: if_msghdr.self)
                guard h.ifm_msglen > 0 else { break }
                if Int32(h.ifm_type) == RTM_IFINFO2, i + MemoryLayout<if_msghdr2>.size <= len {
                    let m = raw.loadUnaligned(fromByteOffset: i, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(m.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        inb += Double(m.ifm_data.ifi_ibytes); outb += Double(m.ifm_data.ifi_obytes)
                    }
                }
                i += Int(h.ifm_msglen)
            }
        }
        return (inb, outb)
    }

    private func processes() -> [Proc] {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-Aceo", "pcpu=,rss=,comm="]
        p.environment = ["LC_ALL": "C"]; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
        let cores = Double(ProcessInfo.processInfo.processorCount)
        var all: [String: Proc] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let c = Double(f[0]), let r = Double(f[1]) else { continue }
            var name = f[2].trimmingCharacters(in: .whitespaces)
            if let cut = name.range(of: " Helper") { name = String(name[..<cut.lowerBound]) }
            all[name, default: Proc(name: name, cpu: 0, mem: 0)].cpu += c / cores
            all[name]!.mem += r * 1024
        }
        return Array(all.values)
    }

    private static func string(_ key: String) -> String {
        var n = 0; sysctlbyname(key, nil, &n, nil, 0)
        var b = [CChar](repeating: 0, count: max(1, n)); sysctlbyname(key, &b, &n, nil, 0)
        return String(cString: b)
    }
}
