import AppKit
import ServiceManagement
import SwiftUI

@main @MainActor
final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    static func main() { let a = App(); NSApplication.shared.delegate = a; withExtendedLifetime(a) { NSApplication.shared.run() } }

    private let local = Machine(id: "local", title: "This Mac", icon: LocalReader.isLaptop ? "laptopcomputer" : "desktopcomputer")
    private var machines: [Machine] { state.machines }
    private let settings = SettingsState(Entry.load())
    private var window: NSWindow?
    private var remotes: [RemoteReader] = []
    private let reader = LocalReader(), state = PanelState()
    private var popover: NSPopover?   // only exists while the panel is open
    private var drawn = "", said = ""   // what the menu bar shows now, so it is only redrawn when that changes
    private var item: NSStatusItem!, timer: Timer?, term: DispatchSourceSignal?, rendering = false

    func applicationDidFinishLaunching(_ n: Notification) {
        signal(SIGPIPE, SIG_IGN); signal(SIGTERM, SIG_IGN)
        let t = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)   // close the connections even when killed
        t.setEventHandler { NSApp.terminate(nil) }; t.resume(); term = t
        RemoteReader.clearOrphans(); RemoteReader.loadCollectors()
        // Opening at login can be tied to another copy of the app, such as a build folder's. Tie it to the installed one.
        if Bundle.main.bundlePath.hasPrefix("/Applications/"), SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.register() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(toggle)
        state.expandedChanged = { [weak self] in self?.tick() }

        state.openSettings = { [weak self] in self?.showSettings() }
        state.addMachine = { [weak self] in
            guard let self else { return }
            if self.settings.draft.isEmpty { self.settings.draft.append(Entry()) }
            self.showSettings()
        }
        NSApp.mainMenu = Self.menu()
        apply(settings.saved)
        let w = NSWorkspace.shared.notificationCenter
        w.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        w.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        _ = reader.read(withProcesses: false)   // first CPU reading needs something to compare with
        schedule(every: 10); drawIcon()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.tick() }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(to: CommandLine.arguments[i + 1]); return
        }
        if CommandLine.arguments.contains("--settings") { showSettings() }
        // The very first time, open the panel: there's no Dock icon, and one small bar is easy to miss.
        let first = settings.saved.isEmpty && !UserDefaults.standard.bool(forKey: "opened")
        UserDefaults.standard.set(true, forKey: "opened")
        if first || CommandLine.arguments.contains("--open") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.toggle() } }
    }
    func applicationWillTerminate(_ n: Notification) { remotes.forEach { $0.stop() } }

    @objc private func sleep() { timer?.invalidate(); remotes.forEach { $0.stop() } }
    @objc private func wake() {
        _ = reader.read(withProcesses: false); schedule(every: 10); remotes.forEach { $0.start() }
    }

    /// Matches the list of machines to the saved one, leaving connections that didn't change alone.
    private func apply(_ entries: [Entry]) {
        let old = remotes
        remotes = entries.map { e in
            if let r = old.first(where: { $0.machine.id == e.id && $0.host == e.host }) {
                r.machine.title = e.name; r.machine.icon = e.icon; return r
            }
            return RemoteReader(Machine(id: e.id, title: e.name, icon: e.icon), host: e.host)
        }
        for r in old where !remotes.contains(where: { $0 === r }) { r.stop() }
        for r in remotes where !old.contains(where: { $0 === r }) { r.start() }
        state.machines = [local] + remotes.map(\.machine)
        drawIcon()
    }

    private func settingsView() -> SettingsView {
        SettingsView(state: settings, machine: { [weak self] id in self?.machines.first { $0.id == id } }, save: { [weak self] draft in
            guard let self else { return }
            let tidy = draft.map(\.tidy)
            Entry.save(tidy); self.settings.saved = tidy; self.settings.draft = tidy; self.apply(tidy)
        })
    }
    private func showSettings() {
        popover?.performClose(nil)
        if window == nil {
            let host = NSHostingController(rootView: settingsView()); host.sizingOptions = .preferredContentSize
            let w = NSWindow(contentViewController: host)
            w.title = "Rollcall Settings"; w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false
            w.setContentSize(host.view.fittingSize); w.center(); w.delegate = self; window = w
        }
        NSApp.activate(); window?.makeKeyAndOrderFront(nil)
    }

    /// Never visible, but without it copy, paste and close don't work from the keyboard.
    private static func menu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let m = NSMenu(title: title), i = NSMenuItem(); i.submenu = m; bar.addItem(i)
            for (t, a, k) in items { m.addItem(withTitle: t, action: a, keyEquivalent: k) }
        }
        add("Rollcall", [("Quit Rollcall", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        return bar
    }

    private func schedule(every s: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: s, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = s / 5; RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func tick() {
        local.take(reader.read(withProcesses: (popover != nil || rendering) && state.expanded == local.id))
        remotes.forEach { $0.check() }
        drawIcon()
    }

    @objc private func toggle() {
        if let popover { popover.performClose(nil); return }
        guard let b = item.button else { return }
        let host = NSHostingController(rootView: PanelView(state: state, maxHeight: (b.window?.screen?.visibleFrame.height ?? 800) - 30))
        host.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .transient; popover.animates = false; popover.delegate = self
        popover.contentViewController = host; self.popover = popover
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        guard popover.isShown else { self.popover = nil; return }   // no place in the menu bar to open from
        NSApp.activate(); popover.contentViewController?.view.window?.makeKey()
        tick()
    }
    /// For checking the look: draws the panel with live data in both appearances, then quits.
    private func snapshot(to folder: String) {
        func draw(_ view: some View, _ look: NSAppearance.Name, _ file: String) async {
            let v = NSHostingView(rootView: view.environment(\.displayScale, 2).background(Color(nsColor: .windowBackgroundColor)))
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: look); w.contentView = v
            try? await Task.sleep(for: .seconds(0.5)); w.setContentSize(v.fittingSize); v.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .seconds(0.3))
            let size = v.bounds.size   // twice the size, for sharp pictures
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = size
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(file).png"))
        }
        Task {
            state.expanded = "local"; rendering = true
            try? await Task.sleep(for: .seconds(max(20, UserDefaults.standard.integer(forKey: "wait"))))   // -wait 300 fills the chart
            await draw(PanelView(state: state), .aqua, "panel-light")
            state.expanded = machines.last?.id; await draw(PanelView(state: state), .darkAqua, "panel-dark")
            await draw(PanelView(state: state, maxHeight: 400), .aqua, "panel-short")
            await draw(settingsView(), .aqua, "settings-light"); await draw(settingsView(), .darkAqua, "settings-dark")
            for (look, back) in [(NSAppearance.Name.aqua, NSColor.white), (.darkAqua, .black)] {
                NSAppearance(named: look)!.performAsCurrentDrawingAppearance {
                    let big = NSImage(size: NSSize(width: 56 * machines.count, height: 128))
                    big.lockFocus(); back.setFill(); NSRect(x: 0, y: 0, width: 56 * machines.count, height: 128).fill()
                    item.button?.image?.draw(in: NSRect(x: 0, y: 0, width: 56 * machines.count, height: 128)); big.unlockFocus()
                    try? big.tiffRepresentation?.write(to: URL(fileURLWithPath: folder + (back == .black ? "/icon-dark.tiff" : "/icon-light.tiff")))
                }
            }
            print(item.button?.toolTip ?? ""); NSApp.terminate(nil)
        }
    }
    // The panel and the settings window are thrown away when they close, and their memory goes back to the system.
    func popoverDidClose(_ n: Notification) { popover?.contentViewController = nil; popover = nil; giveBackMemory() }
    func windowWillClose(_ n: Notification) { window = nil; giveBackMemory() }
    private func giveBackMemory() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { malloc_zone_pressure_relief(nil, 0) }
    }

    /// One bar per machine, in panel order, filled to its CPU load. Orange or red means it needs a look; faint means unreachable.
    private func drawIcon() {
        let bars = machines.map { (live: $0.link == .live, cpu: $0.sample.cpu / 100, level: $0.level) }
        let words = machines.map { m in m.link == .live ? "\(m.title): CPU \(Int(m.sample.cpu.rounded()))%" + (m.notice.map { ", \($0.1)" } ?? "") : "\(m.title): not reachable" }
        if words.joined() != said {
            said = words.joined()
            item.button?.toolTip = words.joined(separator: "\n")
            item.button?.setAccessibilityLabel("Rollcall. " + words.joined(separator: ". "))
        }
        let look = bars.map { "\($0.live) \($0.level) \(Int(28 * min(1, $0.cpu)))" }.joined(separator: "|")   // half a point is the smallest visible step
        guard look != drawn else { return }
        drawn = look
        let plain = bars.allSatisfy { $0.level == .ok }
        let image = NSImage(size: NSSize(width: 7 * bars.count, height: 16), flipped: false) { _ in
            for (i, b) in bars.enumerated() {
                let box = NSRect(x: 1 + Double(i) * 7, y: 1, width: 5, height: 14)
                let color: NSColor = b.level == .bad ? .systemRed : b.level == .warn ? .systemOrange : plain ? .black : .labelColor
                let shape = NSBezierPath(roundedRect: box, xRadius: 1.5, yRadius: 1.5)
                color.withAlphaComponent(b.live ? 0.3 : 0.15).setFill(); shape.fill()
                guard b.live else { continue }
                NSGraphicsContext.saveGraphicsState(); shape.addClip(); color.setFill()
                NSRect(x: box.minX, y: box.minY, width: 5, height: max(2, 14 * min(1, b.cpu))).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }
        image.isTemplate = plain
        item.button?.image = image
    }
}
