import Foundation

/// Keeps one ssh connection open to a machine and reads the collector's output from it.
/// Reconnects by itself, waiting longer each time up to a minute.
@MainActor
final class RemoteReader {
    let machine: Machine, host: String
    private var kind: Kind?   // found out on the first connection, then remembered
    private var process: Process?, run = 0, failures = 0
    private var lastSample = Date(), retry: Task<Void, Never>?

    private enum Kind {
        case mac, linux, windows
        var name: String { switch self { case .mac: "Mac"; case .linux: "Linux"; case .windows: "Windows" } }
        var collector: String { switch self { case .mac: "mac.sh"; case .linux: "linux.sh"; case .windows: "windows.ps1" } }
        var command: String {
            switch self {
            case .mac: "/bin/zsh"
            case .linux: "/bin/sh"
            case .windows: "powershell -NoProfile -Command \"iex ([Console]::In.ReadToEnd())\""
            }
        }
        /// From the output of `uname -s`. Windows has no such command, or a Unix-like one from Git.
        init?(uname: String) {
            let words = uname.split(whereSeparator: \.isWhitespace)
            if words.contains("Darwin") { self = .mac } else if words.contains("Linux") { self = .linux }
            else if words.isEmpty || uname.contains("_NT") || uname.contains("uname") { self = .windows } else { return nil }
        }
    }

    init(_ machine: Machine, host: String) { self.machine = machine; self.host = host }

    private static let tag = "Tag=rollcall-app"

    /// Read once at launch, so reconnecting still works if the app is moved, replaced or deleted while it runs.
    private static var collectors: [String: Data] = [:]
    static func loadCollectors() {
        for k in [Kind.mac, .linux, .windows] {
            collectors[k.collector] = Bundle.main.resourceURL.flatMap { try? Data(contentsOf: $0.appendingPathComponent(k.collector)) }
        }
    }

    /// If the app crashed, its ssh connections carry on without it. Close those (and only those) at launch.
    static func clearOrphans() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        p.arguments = ["-P", "1", "-f", "^/usr/bin/ssh .*\(tag)"]
        if (try? p.run()) != nil { p.waitUntilExit() }
    }

    func start() {
        stop(); lastSample = Date()
        if let kind { connect(kind) } else { identify() }
    }

    private func identify() {
        let me = run, out = Tail()
        launch("uname -s", script: nil, output: { out.add($0) }) { [weak self] code, why in
            guard let self, me == self.run else { return }
            if code == 255 { self.fail(why); return }
            guard let k = Kind(uname: out.text) else { self.fail("It runs a system this app can't read"); return }
            self.kind = k; self.machine.system = k.name; self.start()
        }
    }

    private func connect(_ kind: Kind) {
        let me = run
        guard let script = Self.collectors[kind.collector], !script.isEmpty else { fail("Rollcall is missing some of its own files. Install it again"); return }
        let parser = Parser { [weak self] s in Task { @MainActor in self?.got(s, me) } }
        launch(kind.command, script: script, output: { parser.feed($0) }) { [weak self] _, why in
            if let self, me == self.run { self.fail(why) }
        }
    }

    private func launch(_ command: String, script: Data?, output: @escaping @Sendable (Data) -> Void, ended: @escaping @MainActor (Int32, String) -> Void) {
        let p = Process(), out = Pipe(), err = Pipe(), input = Pipe(), errors = Tail(), finished = DispatchGroup()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        p.arguments = ["-T", "-a", "-x", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "ControlPath=none", "-o", Self.tag,
                       "-o", "ServerAliveInterval=10", "-o", "ServerAliveCountMax=2"]
        // For testing with a separate ssh configuration: Rollcall -sshConfig <file>
        if let f = UserDefaults.standard.string(forKey: "sshConfig") { p.arguments! += ["-F", f] }
        p.arguments! += ["--", host, command]
        p.standardOutput = out; p.standardError = err; p.standardInput = input
        for (pipe, use) in [(out, output), (err, { errors.add($0) })] {
            finished.enter()
            pipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; finished.leave() } else { use(d) }
            }
        }
        finished.enter()
        p.terminationHandler = { _ in finished.leave() }
        do { try p.run() } catch { ended(255, error.localizedDescription); return }
        process = p
        finished.notify(queue: .main) { MainActor.assumeIsolated { ended(p.terminationStatus, errors.text) } }
        DispatchQueue.global().async {
            if let script { try? input.fileHandleForWriting.write(contentsOf: script) }
            try? input.fileHandleForWriting.close()
        }
    }

    func stop() {
        retry?.cancel(); retry = nil; run += 1
        if let process, process.isRunning { process.terminate() }
        process = nil
    }

    /// Called regularly: a connection that has gone quiet is dead even if ssh hasn't noticed.
    func check() { if process != nil, Date().timeIntervalSince(lastSample) > 35 { fail("No answer") } }

    private func got(_ s: Sample, _ r: Int) {
        guard r == run else { return }
        lastSample = Date(); failures = 0; machine.take(s)
    }

    private func fail(_ why: String) {
        stop(); failures += 1
        machine.link = .offline; machine.problem = plain(why)
        let wait = min(60, 5 * failures)
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.start() }
        }
    }

    private func plain(_ e: String) -> String {
        if e.contains("No route to host") { return "Off, or Local Network access is turned off for Rollcall in System Settings" }
        if e.contains("REMOTE HOST IDENTIFICATION") { return "Its SSH identity has changed since you last connected, so the app won't sign in" }
        if e.contains("Host key verification failed") { return "First connection: run \u{201C}ssh \(host)\u{201D} once in Terminal and accept its key" }
        if e.contains("Permission denied") { return "It refused the sign-in. It needs an SSH key that works without typing a password" }
        if e.contains("Connection refused") { return "It's on, but SSH is turned off" }
        if e.contains("invalid characters") { return "That isn't an address. Use user@address, or a name from ~/.ssh/config for a custom port" }
        if e.contains("Could not resolve") { return "Off, not on this network, or the address is wrong" }
        if e.contains("timed out") || e.contains("No answer") || e.isEmpty { return "Off, or not on this network" }
        return String(e.split(separator: "\n").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Both run only on their pipe's own queue.
private final class Parser: @unchecked Sendable {
    private var buffer = Data(), sample = Sample(); private let done: @Sendable (Sample) -> Void
    init(done: @escaping @Sendable (Sample) -> Void) { self.done = done }
    func feed(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 10) {
            let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self).trimmingCharacters(in: ["\r"])
            buffer = Data(buffer[(nl + 1)...])
            if line == "end" { done(sample); sample = Sample() } else if line == "skip" { sample = Sample() } else if !line.isEmpty { sample.read(line[...]) }
        }
    }
}
private final class Tail: @unchecked Sendable {
    private let lock = NSLock(); private var data = Data()
    func add(_ d: Data) { lock.withLock { data.append(d); if data.count > 4000 { data = Data(data.suffix(4000)) } } }
    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
}
