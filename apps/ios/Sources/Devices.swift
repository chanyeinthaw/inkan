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
        let devices = vault.devices.filter { kind == nil || $0.kind == kind }
        CardPage {
            if !devices.isEmpty {
                Card {
                    ForEach(devices) { device in
                        Button { opened = device } label: { Line(device.name, device.isThis ? "This iPhone" : device.isPrimary ? "Primary" : "", icon: device.kind.icon, style: .color) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay { if devices.isEmpty { Text("No Devices").foregroundStyle(.secondary) } }
        .onPage()
        .navigationTitle(kind == .extension ? "Extension" : "Devices")
        .toolbar { if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { IconButton("Add Device", "scan") { isScanning = true } } } }
        .sheet(isPresented: $isScanning) { ScanSheet { try await vault.open(link: $0) } }
        .sheet(item: $opened) { DeviceSheet(device: $0) }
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
                        try await vault.change("Add \(device.name)") { try await $0.approveJoin(link, canApprove: canApprove, keys: $1) }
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
    @State private var isPromoting = false
    @State private var url = ""

    var body: some View {
        FittedSheet {
            VStack(spacing: 12) {
                Icon(name: device.kind.icon, style: .color, side: 60)
                Text(device.name).font(.title3.weight(.semibold))
            }
            Card {
                Line("Kind", device.kind.name)
                Line(label: "Key") { Text(device.fingerprint).font(.callout.monospaced()) }
                Line("Can approve", device.isApprover ? "Yes" : "No")
                if device.isPrimary { Line("Primary", device.url ?? "") }
            }
            if vault.keys.isHere, !device.isPrimary, !device.isThis {
                HStack(spacing: 10) {
                    WideButton("Remove", look: .quiet) { isRemoving = true }
                    // Only these can serve a vault.
                    if device.kind == .cli || device.kind == .mac { WideButton("Make Primary") { isPromoting = true } }
                }
            }
        }
        .acting(action)
        .alert("Remove \(device.name)?", isPresented: $isRemoving) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { run("Remove \(device.name)") { try await $0.removeDevice(device.id, keys: $1) } }
        }
        .alert("Address of \(device.name)", isPresented: $isPromoting) {
            TextField("vault.example.com", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Make Primary") { run("Make \(device.name) the primary") { try await $0.promote(device.id, url: address(url), keys: $1) } }
        }
        .onAppear { url = device.url ?? "" }
    }

    private func run(_ reason: String, _ work: @escaping (Core, String) async throws -> Void) {
        action.run {
            try await vault.change(reason, work)
            close()
        }
    }
}

/// The standbys, which hold a copy of the vault and can become the primary.
struct BackupsPage: View {
    @Environment(Vault.self) private var vault
    @State private var action = Action()
    @State private var chosen: Device?
    @State private var url = ""

    var body: some View {
        let devices = vault.devices.filter { ($0.kind == .cli || $0.kind == .mac) && !$0.isPrimary }
        CardPage {
            if !devices.isEmpty {
                Card {
                    ForEach(devices) { device in
                        Toggle(isOn: .init { device.url != nil } set: { isOn in
                            if isOn { (url, chosen) = ("", device) } else { set(device, "") }
                        }) { DeviceLabel(name: device.name, kind: device.kind) }
                            .tint(.green).padding(.horizontal, 16).frame(minHeight: 50).disabled(!vault.keys.isHere)
                    }
                }
            }
        }
        .overlay { if devices.isEmpty { Text("No Devices").foregroundStyle(.secondary) } }
        .onPage()
        .acting(action)
        .navigationTitle("Backups")
        .alert("Address of \(chosen?.name ?? "")", isPresented: .init { chosen != nil } set: { if !$0 { chosen = nil } }, presenting: chosen) { device in
            TextField("vault.example.com", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Turn On") { set(device, address(url)) }.disabled(url.isEmpty)
        }
    }

    private func set(_ device: Device, _ url: String) {
        action.run { try await vault.change("Change Backups") { try await $0.setStandby(device.id, url: url, keys: $1) } }
    }
}

/// A server's address as typed, in full.
func address(_ typed: String) -> String {
    let text = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/\/+$/, with: "")
    return text.contains("://") ? text : "https://\(text)"
}
