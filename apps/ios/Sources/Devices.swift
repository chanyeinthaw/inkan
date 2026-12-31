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
                        Button { opened = device } label: { DeviceRow(device: device) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay { if devices.isEmpty { Text("No Devices").foregroundStyle(.secondary) } }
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

    private var role: (text: String, tint: Color)? {
        if device.isThis { return ("This \(device.kind == .iphone ? "iPhone" : "device")", .secondary) }
        if device.isPrimary { return ("Primary", .seal) }
        if device.url != nil { return ("Standby", .link) }
        return nil
    }

    var body: some View {
        HStack(spacing: 14) {
            Icon(name: device.kind.icon, style: .color, side: 30)
                .frame(width: 46, height: 46)
                .background(Color.page, in: .rect(cornerRadius: 13))
                .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(Color.primary.opacity(0.08)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).fontWeight(.medium).lineLimit(1)
                Text([device.kind.name, device.isApprover ? "Approves" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let role {
                Text(role.text).font(.caption.weight(.semibold)).foregroundStyle(role.tint)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(role.tint.opacity(0.12), in: .capsule)
            }
            Icon(name: "chev", side: 17).foregroundStyle(.tertiary)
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
    @State private var isAskingAddress = false
    @State private var url = ""

    /// Only these can serve a vault, and so wait to take over.
    private var canServe: Bool { (device.kind == .cli || device.kind == .mac) && !device.isPrimary }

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
                if canServe {
                    Toggle("Standby", isOn: .init { device.url != nil } set: { isOn in
                        if isOn { (url, isAskingAddress) = ("", true) } else { run("End standby of \(device.name)") { try await $0.setStandby(device.id, url: "", keys: $1) } }
                    })
                    .tint(.green).padding(.horizontal, 16).frame(minHeight: 50).disabled(!vault.keys.isHere || device.isThis)
                }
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
        .alert("Address of \(device.name)", isPresented: $isAskingAddress) {
            TextField("vault.example.com", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Turn On") { run("Make \(device.name) a standby") { try await $0.setStandby(device.id, url: address(url), keys: $1) } }.disabled(url.isEmpty)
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

/// A server's address as typed, in full.
func address(_ typed: String) -> String {
    let text = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/\/+$/, with: "")
    return text.contains("://") ? text : "https://\(text)"
}
