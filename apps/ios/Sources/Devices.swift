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

/// The devices of the vault, and the relay that connects them.
struct DevicesPage: View {
    @Environment(Vault.self) private var vault
    @State private var opened: Device?
    @State private var isFull = false
    @Environment(\.openURL) private var openURL

    private var relay: String? { vault.status?.relay }
    private var places: Standing.Places? { vault.standing.places }

    var body: some View {
        let isAlone = relay == nil && vault.devices.count == 1
        CardPage {
            if !vault.guests.isEmpty {
                Card {
                    ForEach(vault.guests) { guest in
                        Button { vault.asked = .guest(guest) } label: {
                            DeviceRow(name: guest.name, note: "Wants to join", kind: guest.kind) { Circle().fill(Color.seal).frame(width: 9, height: 9) }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Card {
                ForEach(vault.devices.sorted { $0.isThis && !$1.isThis }) { device in
                    Button { opened = device } label: {
                        DeviceRow(name: device.name, note: note(device), kind: device.kind) { if relay != nil, device.through == nil { OnlineMark(device: device) } }
                    }
                    .buttonStyle(.plain)
                }
            }
            if !isAlone {
                Card(title: "Relay") {
                    if vault.keys.isHere { Button { vault.asked = .reach } label: { through }.buttonStyle(.plain) } else { through }
                    if relay == Relay.inkan, let account = Account.email { Line("Account", account) }
                    if let places { Line("Devices", "\(places.taken) of \(places.most)") }
                    if let moving = vault.standing.moving { Line("Moving from", "\(Relay.name(moving.from)) · \(moving.done) of \(moving.total)") }
                }
                if !vault.now.problem.isEmpty { Text(vault.now.problem).font(.footnote).foregroundStyle(.secondary) }
                // Without a place it cannot free one by itself.
                if vault.standing.hasNoPlace { WideButton("Free a Place") { openURL(Relay.account) } }
                if vault.unsent > 0 { Card { Line("Only on this iPhone", vault.unsent == 1 ? "1 entry" : "\(vault.unsent) entries") } }
                if vault.keys.isHere, relay != nil {
                    WideButton("Add Device") { if let places, places.taken >= places.most { isFull = true } else { vault.asked = .invite } }
                }
            }
        }
        .refreshable { await vault.pull() }
        .overlay {
            if isAlone { EmptyPage(title: "No Other Devices", icon: "devices", style: .color) { if vault.keys.isHere { WideButton("Connect", fits: true) { vault.asked = .reach } } } }
        }
        .onPage()
        .navigationTitle("Devices")
        .sheet(item: $opened) { DeviceSheet(device: $0) }
        .alert("\(places?.taken ?? 0) of \(places?.most ?? 0) devices", isPresented: $isFull) {
            Button("Use My Cloudflare") { vault.asked = .reach }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var through: some View {
        Line(label: "Through") {
            Text(relay.map(Relay.name) ?? "Not connected")
            if vault.keys.isHere { Icon(name: "chev", side: 17) }
        }
    }

    private func note(_ device: Device) -> String {
        if let host = vault.devices.first(where: { $0.id == device.through }) { return "Through \(host.name)" }
        return [device.isThis ? "This iPhone" : "", device.isApprover ? "Approves" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A device in a list. Its icon says what it is.
private struct DeviceRow<End: View>: View {
    let name: String
    let note: String
    let kind: DeviceKind
    @ViewBuilder let end: End

    var body: some View {
        HStack(spacing: 14) {
            Icon(name: kind.icon, style: .color, side: 30)
                .frame(width: 46, height: 46)
                .background(Color.page, in: .rect(cornerRadius: 13))
                .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(Color.edge, lineWidth: .hairline) }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.medium).lineLimit(1)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            end
        }
        .padding(.horizontal, 14).padding(.vertical, 11).frame(minHeight: 68)
        .contentShape(.rect)
    }
}

/// Whether a device is there, or when it was last.
private struct OnlineMark: View {
    let device: Device
    @Environment(Vault.self) private var vault

    var body: some View {
        let isOnline = vault.isOnline(device)
        HStack(spacing: 7) {
            Text(isOnline ? "Online" : device.isThis ? "Offline" : device.seenAt.timeIntervalSince1970 == 0 ? "Waiting" : device.seenAt.formatted(.relative(presentation: .named)))
                .font(.subheadline).foregroundStyle(.secondary)
            Circle().fill(isOnline ? Color.green : Color.secondary.opacity(0.4)).frame(width: 7, height: 7).accessibilityHidden(true)
        }
        .fixedSize()
    }
}

/// Shows the code that a new device scans. Once one came, its sheet takes the place of this one.
struct InviteSheet: View {
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var link = ""
    @State private var copies = 0
    @State private var action = Action()

    var body: some View {
        FittedSheet {
            Text("Add a Device").font(.title3.weight(.semibold))
            QRCode(text: link).frame(width: 232, height: 232).padding(16)
                .background(.white, in: .rect(cornerRadius: 20)).overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.edge, lineWidth: .hairline) }
            Text("On the new iPhone, open Inkan, tap Join a Vault and scan this. For a Mac or another computer, copy the link.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12)
            HStack(spacing: 10) {
                WideButton("Cancel", look: .quiet) { close() }
                WideButton("Copy Link", icon: "link") {
                    // Not only for this iPhone, because the link is for another device.
                    UIPasteboard.general.string = link
                    copies += 1
                }
                .disabled(link.isEmpty)
                .sensoryFeedback(.success, trigger: copies)
            }
        }
        .acting(action)
        .onAppear { action.run { link = try await vault.core.invite() } }
    }
}

/// Asks before a device joins.
struct GuestSheet: View {
    let guest: Guest
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var canApprove: Bool
    @State private var action = Action()

    init(guest: Guest) {
        self.guest = guest
        canApprove = guest.kind == .mac || guest.kind == .iphone
    }

    var body: some View {
        FittedSheet {
            VStack(spacing: 12) {
                Icon(name: guest.kind.icon, style: .color, side: 60)
                Text("Add \(guest.name)?").font(.title3.weight(.semibold))
            }
            Card {
                Line("Kind", guest.kind.name)
                Line(label: "Fingerprint") { Text(guest.fingerprint).font(.callout.monospaced()) }
                Toggle("Can approve", isOn: $canApprove).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            }
            HStack(spacing: 10) {
                WideButton("Don't Add", look: .quiet) {
                    action.run {
                        try await vault.refuse(guest)
                        close()
                    }
                }
                WideButton("Add", icon: "face") {
                    action.run {
                        let new = Device(id: guest.device, name: guest.name, kind: guest.kind, fingerprint: guest.fingerprint, isApprover: canApprove, isThis: false)
                        try await vault.act("Add \(guest.name)") { shown in
                            if !shown.devices.contains(where: { $0.id == new.id }) { shown.devices.append(new) }
                        } _: { try await $0.admit(guest.device, canApprove: canApprove, keys: $1) }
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
    @State private var isFreeing = true

    var body: some View {
        FittedSheet { if isRemoving { ways } else { about } }.acting(action)
    }

    @ViewBuilder private var about: some View {
        VStack(spacing: 12) {
            Icon(name: device.kind.icon, style: .color, side: 60)
            Text(device.name).font(.title3.weight(.semibold))
        }
        Card {
            Line("Kind", device.kind.name)
            Line(label: "Fingerprint") { Text(device.fingerprint).font(.callout.monospaced()) }
            Line("Can approve", device.isApprover ? "Yes" : "No")
        }
        if vault.keys.isHere, !device.isThis { WideButton("Remove", look: .quiet) { withAnimation(.snappy) { isRemoving = true } } }
    }

    /// The two ways to remove a device. Only one that is away can give up its place alone.
    @ViewBuilder private var ways: some View {
        VStack(spacing: 12) {
            Icon(name: device.kind.icon, style: .color, side: 60)
            Text("Remove \(device.name)?").font(.title3.weight(.semibold))
        }
        if vault.canFree(device) {
            Card {
                way("Free its place", "Stays in your vault and can connect again", frees: true)
                way("Remove from vault", "Lost or given away. Needs a new link", frees: false)
            }
        } else { Text("It needs a new link to return.").foregroundStyle(.secondary) }
        HStack(spacing: 10) {
            WideButton("Cancel", look: .quiet) { close() }
            if isFreeing, vault.canFree(device) {
                WideButton("Free Place") {
                    action.run {
                        try await vault.core.freePlace(device.id)
                        close()
                    }
                }
            } else {
                WideButton("Remove", icon: "face", look: .grave) {
                    action.run {
                        try await vault.act("Remove \(device.name)") { $0.remove(device: device.id) } _: { try await $0.removeDevice(device.id, keys: $1) }
                        close()
                    }
                }
            }
        }
    }

    private func way(_ name: String, _ what: String, frees: Bool) -> some View {
        Button { isFreeing = frees } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).fontWeight(.medium)
                    Text(what).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                CheckMark(isOn: isFreeing == frees)
            }
            .padding(.horizontal, 16).padding(.vertical, 13).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isFreeing == frees ? .isSelected : [])
    }
}
