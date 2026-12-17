import AppKit
import Observation
import ServiceManagement
import SwiftUI

/// One remote machine, as saved in the app's settings.
struct Entry: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name = "", icon = "server.rack", host = ""

    static func load() -> [Entry] {
        guard let text = UserDefaults.standard.string(forKey: "machines") else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: Data(text.utf8))) ?? []
    }
    static func save(_ all: [Entry]) {
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(String(decoding: d, as: UTF8.self), forKey: "machines") }
    }
    /// Spaces trimmed, and the address used as the name if none was given.
    var tidy: Entry {
        var e = self
        e.host = host.trimmingCharacters(in: .whitespaces)
        if e.host.hasPrefix("ssh ") { e.host = String(e.host.dropFirst(4)).trimmingCharacters(in: .whitespaces) }
        e.name = name.trimmingCharacters(in: .whitespaces)
        if e.name.isEmpty { e.name = e.host }
        return e
    }
}

@MainActor @Observable final class SettingsState {
    var draft: [Entry]
    var saved: [Entry]
    var opensAtLogin = SMAppService.mainApp.status == .enabled
    init(_ e: [Entry]) { draft = e; saved = e }
    var changed: Bool { draft != saved }
}

struct SettingsView: View {
    @Bindable var state: SettingsState
    let machine: (String) -> Machine?
    let save: ([Entry]) -> Void
    private static let icons = [("server.rack", "Server"), ("desktopcomputer", "Desktop"), ("pc", "PC"), ("macmini", "Mac mini"),
                                ("macstudio", "Mac Studio"), ("laptopcomputer", "Laptop"), ("externaldrive", "Storage"), ("cpu", "Board"), ("cloud", "Cloud")]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Machines to watch").font(.system(size: 13, weight: .semibold))
                Text("Macs, Linux and Windows PCs you can sign in to over SSH with a key. This Mac is always shown.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !state.draft.isEmpty {
                VStack(spacing: 0) {
                    ForEach($state.draft) { $e in
                        row($e)
                        if e.id != state.draft.last?.id { Divider() }
                    }
                }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
            }
            Button("Add machine", systemImage: "plus") { state.draft.append(Entry()) }
            Divider()
            HStack {
                Toggle("Open at login", isOn: Binding(get: { state.opensAtLogin }, set: { on in
                    if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                    state.opensAtLogin = SMAppService.mainApp.status == .enabled
                })).toggleStyle(.checkbox)
                Spacer()
                if state.changed { Button("Undo changes") { state.draft = state.saved } }
                Button("Save") { save(state.draft) }.keyboardShortcut(.defaultAction)
                    .disabled(!state.changed || state.draft.contains { $0.tidy.host.isEmpty })
            }
        }
        .font(.system(size: 13))
        .padding(20).frame(width: 520).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ e: Binding<Entry>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Icon", selection: e.icon) {
                        ForEach(Self.icons, id: \.0) { i in Label(i.1, systemImage: i.0).tag(i.0) }
                    }.pickerStyle(.inline).labelsHidden()
                } label: { Image(systemName: e.wrappedValue.icon) }
                    .menuStyle(.borderlessButton).frame(width: 44).accessibilityLabel("Icon")
                TextField("Name", text: e.name).frame(width: 130)
                TextField("SSH name or user@address", text: e.host).autocorrectionDisabled()
                Button { move(e.wrappedValue, -1) } label: { Image(systemName: "chevron.up") }
                    .disabled(state.draft.first?.id == e.wrappedValue.id).help("Move up").accessibilityLabel("Move up")
                Button { state.draft.removeAll { $0.id == e.wrappedValue.id } } label: { Image(systemName: "trash") }
                    .help("Remove").accessibilityLabel("Remove")
            }
            .textFieldStyle(.roundedBorder).buttonStyle(.borderless)
            status(e.wrappedValue).font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).padding(.leading, 52)
        }.padding(10)
    }

    @ViewBuilder private func status(_ e: Entry) -> some View {
        if let m = machine(e.id), state.saved.contains(where: { $0.id == e.id && $0.host == e.host }) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Circle().fill(m.link == .live ? Color.green : m.link == .offline ? Color.red : Color.gray).frame(width: 6, height: 6)
                Text(m.link == .live ? "Connected, \(m.system)" : m.link == .offline ? m.problem : "Connecting…").textSelection(.enabled)
            }
        } else { Text("Save to connect") }
    }
    private func move(_ e: Entry, _ by: Int) {
        guard let i = state.draft.firstIndex(where: { $0.id == e.id }), state.draft.indices.contains(i + by) else { return }
        state.draft.swapAt(i, i + by)
    }
}
