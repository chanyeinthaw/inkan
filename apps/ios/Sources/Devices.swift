import SwiftUI

extension DeviceKind {
    var icon: String {
        switch self {
        case .mac: "laptop"
        case .iphone: "devices"
        case .cli: "server"
        case .extension: "browser"
        }
    }

    var name: String {
        switch self {
        case .mac: "Mac app"
        case .iphone: "iPhone app"
        case .cli: "Command line"
        case .extension: "Browser extension"
        }
    }
}

struct DeviceLabel: View {
    let name: String
    let kind: DeviceKind

    var body: some View {
        HStack(spacing: 12) {
            Icon(name: kind.icon, style: .color, side: 25)
            Text(name).lineLimit(1)
        }
    }
}

/// All devices, or those of one kind.
struct DevicesPage: View {
    var kind: DeviceKind?
    @Environment(Vault.self) private var vault
    @State private var isScanning = false
    @State private var opened: Device?

    var body: some View {
        let devices = vault.devices.computers.filter { kind == nil || $0.kind == kind }
        CardPage {
            if !devices.isEmpty {
                Card {
                    ForEach(devices) { device in
                        Button { opened = device } label: { DeviceRow(device: device, server: vault.devices.server(of: device)) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .refreshable { await vault.pull() }
        .overlay {
            if devices.isEmpty {
                EmptyPage(title: "No Devices", icon: "devices", style: .color) { if vault.keys.isHere { WideButton("Add Device", icon: "scan", fits: true) { isScanning = true } } }
            }
        }
        .onPage()
        .navigationTitle("Devices")
        .toolbar { if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { IconButton("Add Device", "scan") { isScanning = true } } } }
        .sheet(isPresented: $isScanning) { ScanSheet { try await vault.open(link: $0) } }
        .sheet(item: $opened) { DeviceSheet(device: $0) }
    }
}

/// A device in a list: what it is, what it may do, and what it is to this vault.
private struct DeviceRow: View {
    let device: Device
    let server: Device

    private var role: String? { device.isThis ? "This iPhone" : server.url != nil ? "Meeting point" : nil }

    var body: some View {
        HStack(spacing: 14) {
            Icon(name: device.kind.icon, style: .color, side: 30)
                .frame(width: 46, height: 46)
                .background(Color.page, in: .rect(cornerRadius: 13))
                .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(Color.edge, lineWidth: .hairline) }
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).fontWeight(.medium).lineLimit(1)
                Text([server.id == device.id ? device.kind.name : "Mac app and server", device.isApprover ? "Approves" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let role {
                Text(role).font(.caption.weight(.semibold)).foregroundStyle(.secondary).fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.fill, in: .capsule)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(.rect)
    }
}

/// Asks before a device joins.
struct AddDeviceSheet: View {
    let link: String
    let device: Newcomer
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var canApprove: Bool
    @State private var action = Action()

    init(link: String, device: Newcomer) {
        (self.link, self.device) = (link, device)
        canApprove = device.kind == .mac || device.kind == .iphone
    }

    var body: some View {
        FittedSheet {
            VStack(spacing: 12) {
                Icon(name: device.kind.icon, style: .color, side: 60)
                Text("Add \(device.name)?").font(.title3.weight(.semibold))
            }
            Card {
                Line("Kind", device.kind.name)
                Line(label: "Key") { Text(device.fingerprint).font(.callout.monospaced()) }
                Toggle("Can approve", isOn: $canApprove).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            }
            HStack(spacing: 10) {
                WideButton("Cancel", look: .quiet) { close() }
                WideButton("Add", icon: "face") {
                    action.run {
                        let new = Device(id: link, name: device.name, kind: device.kind, fingerprint: device.fingerprint, isApprover: canApprove, isThis: false)
                        try await vault.act("Add \(device.name)") { shown in
                            if !shown.devices.contains(where: { $0.fingerprint == new.fingerprint }) { shown.devices.append(new) }
                        } _: { try await $0.approveJoin(link, canApprove: canApprove, keys: $1) }
                        close()
                    }
                }
            }
        }
        .acting(action)
    }
}

/// Asks before a new computer gets the vault and becomes a meeting point.
struct SetUpSheet: View {
    let url: String
    let code: String
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var action = Action()

    private var host: String { url.replacing("https://", with: "") }

    var body: some View {
        FittedSheet {
            VStack(spacing: 12) {
                Icon(name: DeviceKind.cli.icon, style: .color, side: 60)
                Text("Set Up \(host)?").font(.title3.weight(.semibold))
            }
            HStack(spacing: 10) {
                WideButton("Cancel", look: .quiet) { close() }
                WideButton("Set Up", icon: "face") {
                    action.run {
                        try await vault.act("Set up \(host)") { _ in } _: { try await $0.setUp(url: url, code: code, keys: $1) }
                        close()
                    }
                }
            }
        }
        .acting(action)
    }
}

private struct DeviceSheet: View {
    let device: Device
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var action = Action()
    @State private var isRemoving = false
    @State private var isTyping = false
    /// Where it says it answers, if it runs a server.
    @State private var server: String?
    /// Nobody says where a machine answers without a meeting point, and then the owner has to.
    @State private var isOffline = false
    @State private var url = ""

    /// The one that serves, which on a Mac is beside the app.
    private var host: Device { vault.devices.server(of: device) }
    /// The last meeting point cannot go.
    private var isOnly: Bool { host.url != nil && vault.devices.points.count == 1 }
    private var known: String? { host.url ?? server }

    var body: some View {
        FittedSheet {
            VStack(spacing: 12) {
                Icon(name: device.kind.icon, style: .color, side: 60)
                Text(device.name).font(.title3.weight(.semibold))
            }
            Card {
                Line("Kind", host.id == device.id ? device.kind.name : "Mac app and server")
                Line(label: "Key") { Text(device.fingerprint).font(.callout.monospaced()) }
                if host.id != device.id { Line(label: "Server's key") { Text(host.fingerprint).font(.callout.monospaced()) } }
                Line("Can approve", device.isApprover ? "Yes" : "No")
                if host.kind == .cli {
                    Line("Server", known.map { $0.replacing("https://", with: "") } ?? "Not reachable")
                    if let known, vault.keys.isHere, !isOnly {
                        Toggle("Meeting point", isOn: .init { host.url != nil } set: { isOn in
                            run(isOn ? "Make \(device.name) a meeting point" : "End \(device.name) as a meeting point") { $0.device(host.id) { $0.url = isOn ? known : nil } } _: { try await $0.setPoint(host.id, url: isOn ? known : "", keys: $1) }
                        })
                        .tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
                    }
                    if host.url != nil, !isOnly { Line("Used first", host.isFirst ? "Yes" : "No") }
                }
            }
            if vault.keys.isHere {
                HStack(spacing: 10) {
                    if !isOnly, !device.isThis { WideButton("Remove", look: .quiet) { isRemoving = true } }
                    if host.url != nil, !host.isFirst { WideButton("Use First") { run("Use \(device.name) first") { $0.putFirst(host.id) } _: { try await $0.putFirst(host.id, keys: $1) } } }
                    if host.kind == .cli, known == nil, isOffline { WideButton("Make Meeting Point") { isTyping = true } }
                }
            }
        }
        .acting(action)
        .alert("Remove \(device.name)?", isPresented: $isRemoving) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { run("Remove \(device.name)") { $0.remove(device: device.id) } _: { try await $0.removeDevice(device.id, keys: $1) } }
        }
        .alert("Where does \(device.name) answer?", isPresented: $isTyping) {
            TextField("vault.example.com", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Make Meeting Point") { run("Make \(device.name) a meeting point") { $0.device(host.id) { $0.url = address(url) } } _: { try await $0.setPoint(host.id, url: address(url), keys: $1) } }
        }
        .task {
            guard host.kind == .cli, host.url == nil else { return }
            do { server = try await vault.core.servers()[host.id] } catch { isOffline = true }
        }
    }

    private func run(_ reason: String, _ change: @escaping (inout Shown) -> Void, _ work: @escaping (Core, String) async throws -> Void) {
        action.run {
            try await vault.act(reason, change, work)
            close()
        }
    }
}

/// A server's address as typed, in full.
func address(_ typed: String) -> String {
    let text = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/\/+$/, with: "")
    return text.contains("://") ? text : "https://\(text)"
}
