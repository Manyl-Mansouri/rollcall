import Foundation
import Observation

struct Disk { var name: String; var used: Double; var total: Double }
struct Proc: Identifiable { var name: String; var cpu: Double; var mem: Double; var id: String { name } }

struct Sample {
    var chip = "", ram = 0.0, boot = 0.0
    var cpu = 0.0, memUsed = 0.0, memTotal = 0.0, swap = 0.0, pressure = 1
    var gpu: Double?, gpuTemp: Double?, gpuMemUsed: Double?, gpuMemTotal: Double?
    var disks: [Disk] = [], netIn = 0.0, netOut = 0.0, procs: [Proc] = []

    mutating func read(_ line: Substring) {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        func n(_ i: Int) -> Double { i < f.count ? Double(f[i].trimmingCharacters(in: .whitespaces)) ?? 0 : 0 }
        switch f[0] {
        case "info" where f.count > 2: chip = f[1]; ram = n(2)
        case "boot": boot = n(1)
        case "cpu": cpu = min(100, n(1))
        case "mem": memUsed = n(1); memTotal = n(2)
        case "swap": swap = n(1)
        case "pressure": pressure = Int(n(1))
        case "gpu":
            gpu = n(1)
            if f.count > 4 { gpuTemp = n(2); gpuMemUsed = n(3); gpuMemTotal = n(4) }
        case "disk" where f.count > 3: disks.append(Disk(name: f[1], used: n(2), total: n(3)))
        case "net": netIn = n(1); netOut = n(2)
        case "proc" where f.count > 3: procs.append(Proc(name: f[1], cpu: n(2), mem: n(3)))
        default: break
        }
    }
}

enum Level { case ok, warn, bad }

@MainActor @Observable
final class Machine: Identifiable {
    enum Link { case connecting, live, offline }
    let id: String
    var title: String
    var icon: String
    var system = ""
    var link = Link.connecting
    var sample = Sample()
    var history: [Double] = []
    var down = 0.0
    var up = 0.0
    var problem = ""
    @ObservationIgnored private var lastAt: Date?

    init(id: String, title: String, icon: String) { self.id = id; self.title = title; self.icon = icon }

    func take(_ s: Sample) {
        let now = Date()
        if let lastAt, link == .live, s.netIn >= sample.netIn, s.netOut >= sample.netOut {
            let dt = max(0.5, now.timeIntervalSince(lastAt))
            down = (s.netIn - sample.netIn) / dt; up = (s.netOut - sample.netOut) / dt
        }
        lastAt = now; sample = s; link = .live; problem = ""
        history.append(s.cpu); if history.count > 60 { history.removeFirst() }
    }

    /// The one thing worth saying about this machine, if any. A busy CPU is normal, so it isn't a warning.
    var notice: (Level, String)? {
        guard link == .live else { return nil }
        let full = sample.disks.filter { $0.total > 0 && $0.used / $0.total > 0.9 }.max { $0.used / $0.total < $1.used / $1.total }
        if sample.pressure >= 4 { return (.bad, "Out of memory, everything will be slow") }
        if let d = full {
            return (d.used / d.total > 0.96 ? .bad : .warn, "\(d.name) is almost full, \(bytes(d.total - d.used)) left")
        }
        if sample.pressure >= 2 || (sample.memTotal > 0 && sample.memUsed / sample.memTotal > 0.95) { return (.warn, "Memory is running low") }
        return nil
    }
    var level: Level { notice?.0 ?? .ok }
}

func bytes(_ b: Double) -> String {
    let gb = b / 1_073_741_824
    if gb >= 1000 { return String(format: "%.1f TB", gb / 1024) }
    if gb >= 10 || abs(gb - gb.rounded()) < 0.01 && gb >= 1 { return String(format: "%.0f GB", gb) }
    if gb >= 1 { return String(format: "%.1f GB", gb) }
    return String(format: "%.0f MB", b / 1_048_576)
}
func rate(_ b: Double) -> String {
    b >= 1_048_576 ? String(format: "%.1f MB/s", b / 1_048_576) : String(format: "%.0f KB/s", b / 1024)
}
func uptime(_ boot: Double) -> String {
    guard boot > 0 else { return "" }
    let m = Int(Date().timeIntervalSince1970 - boot) / 60
    if m < 60 { return "Up \(m) min" }
    if m < 2880 { return "Up \(m / 60) h" }
    return "Up \(m / 1440) days"
}
