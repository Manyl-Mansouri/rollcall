import SwiftUI

@MainActor @Observable final class PanelState {
    var expanded: String?
    var machines: [Machine] = []
    var contentHeight: CGFloat = 400   // remembered so the panel opens at the right size
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var addMachine: () -> Void = {}
    @ObservationIgnored var expandedChanged: () -> Void = {}
}

struct PanelView: View {
    @Bindable var state: PanelState
    var maxHeight: CGFloat = 10_000

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(state.machines) { m in
                        MachineView(machine: m, open: state.expanded == m.id) {
                            state.expanded = state.expanded == m.id ? nil : m.id
                            state.expandedChanged()
                        }
                        if m.id != state.machines.last?.id { Divider() }
                    }
                    if state.machines.count == 1 {
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Watch your other computers here too: any Mac, Linux or Windows machine you can reach over SSH.")
                                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button("Add a machine") { state.addMachine() }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { state.contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(state.contentHeight, maxHeight - 40))
            Divider()
            HStack {
                Button("Settings") { state.openSettings() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 16).frame(height: 39)
        }
        .frame(width: 340)
    }
}

private struct MachineView: View {
    let machine: Machine, open: Bool, toggle: () -> Void
    private var s: Sample { machine.sample }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    Image(systemName: machine.icon).font(.system(size: 17)).frame(width: 24)
                        .foregroundStyle(machine.link == .live ? Color.primary : Color.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(machine.title).font(.system(size: 13, weight: .semibold))
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if machine.link == .live {
                        Text(uptime(s.boot)).font(.system(size: 11)).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary).rotationEffect(.degrees(open ? 90 : 0))
                    }
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(machine.link != .live)

            switch machine.link {
            case .connecting: EmptyView()
            case .offline:
                Text(machine.problem).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 34)
            case .live:
                if let (level, text) = machine.notice {
                    Label(text, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12))
                        .foregroundStyle(level == .bad ? Color.red : Color.orange)
                }
                VStack(spacing: 6) {
                    Meter(name: "CPU", share: s.cpu / 100, value: percent(s.cpu), color: .blue)
                    Meter(name: "Memory", share: ratio(s.memUsed, s.memTotal), value: "\(bytes(s.memUsed)) of \(bytes(s.memTotal))", color: .purple)
                    if let g = s.gpu { Meter(name: "GPU", share: g / 100, value: percent(g), color: .green) }
                    ForEach(s.disks, id: \.name) { d in
                        Meter(name: d.name, share: ratio(d.used, d.total), value: "\(bytes(d.total - d.used)) free", color: .gray)
                    }
                }
                if open { details }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var subtitle: String {
        switch machine.link {
        case .connecting: "Connecting…"
        case .offline: "Not reachable"
        case .live: "\(s.chip), \(bytes(s.ram))"
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CPU over the last 5 minutes").font(.system(size: 11)).foregroundStyle(.secondary)
                Spark(values: machine.history).frame(height: 34)
            }
            HStack(alignment: .top, spacing: 16) {
                list("Using the most CPU", s.procs.sorted { $0.cpu > $1.cpu }) { percent($0.cpu) }
                list("Using the most memory", s.procs.sorted { $0.mem > $1.mem }) { bytes($0.mem) }
            }
            VStack(spacing: 3) {
                fact("Download", rate(machine.down)); fact("Upload", rate(machine.up))
                if s.swap > 0 { fact("Swapped to disk", bytes(s.swap)) }
                if let t = s.gpuTemp { fact("GPU temperature", "\(Int(t)) °C") }
                if let u = s.gpuMemUsed, let t = s.gpuMemTotal { fact("GPU memory", "\(bytes(u)) of \(bytes(t))") }
            }
        }.padding(.top, 4)
    }

    private func list(_ title: String, _ rows: [Proc], _ value: @escaping (Proc) -> String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            ForEach(rows.prefix(4)) { p in
                HStack(spacing: 6) {
                    Text(p.name).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    Text(value(p)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }.font(.system(size: 11))
            }
            if rows.isEmpty { Text("Reading…").font(.system(size: 11)).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func fact(_ name: String, _ value: String) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }.font(.system(size: 11))
    }
    private func percent(_ v: Double) -> String { v > 0 && v < 1 ? "<1%" : "\(Int(v.rounded()))%" }
    private func ratio(_ a: Double, _ b: Double) -> Double { b > 0 ? a / b : 0 }
}

private struct Meter: View {
    let name: String, share: Double, value: String, color: Color
    var body: some View {
        HStack(spacing: 10) {
            Text(name).lineLimit(1).truncationMode(.tail).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(color).frame(width: max(share > 0 ? 5 : 0, g.size.width * min(1, share)))
                }
            }.frame(height: 5)
            Text(value).monospacedDigit().frame(width: 104, alignment: .trailing)
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(value)
    }
}

private struct Spark: View {
    let values: [Double]
    var body: some View {
        Canvas { c, size in
            let step = size.width / 29, x0 = size.width - step * Double(max(0, values.count - 1))
            func y(_ v: Double) -> Double { size.height - 1 - (size.height - 2) * v / 100 }
            c.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(.primary.opacity(0.1)))
            guard values.count > 1 else { return }
            var line = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: x0 + step * Double(i), y: y(v))
                i == 0 ? line.move(to: p) : line.addLine(to: p)
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height)); area.addLine(to: CGPoint(x: x0, y: size.height)); area.closeSubpath()
            c.fill(area, with: .color(.blue.opacity(0.15))); c.stroke(line, with: .color(.blue), lineWidth: 1.5)
        }
    }
}
