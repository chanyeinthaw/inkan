import SwiftUI

extension Request {
    var isSession: Bool { want == .session || want == .renewable }
    var isGrant: Bool { isSession || want == .expand }
    var operation: String {
        switch want {
        case .session: "Session"
        case .renewable: "Renewable session"
        case .expand: "Add to session"
        case .write: "Change"
        case .vault: "Turn On PIN"
        case .read: "Read once"
        }
    }
    var title: String { isGrant ? command : want == .vault ? "Turn On PIN" : titles.count > 3 ? "\(titles.count) Entries" : titles.joined(separator: ", ") }
}

/// A request with the seal beside it, as it waits.
struct RequestRow: View {
    let request: Request
    let note: String
    var isStrong = false

    var body: some View {
        HStack(spacing: 12) {
            Icon(name: request.deviceKind.icon, style: .color, side: 24).iconTile(38)
            VStack(alignment: .leading, spacing: 1) {
                Text(request.title).fontWeight(isStrong ? .semibold : .regular)
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if request.state == .waiting { Seal(side: 19) }
            Icon(name: "chev", side: 16).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(.rect)
    }
}

struct ApprovalsPlace: View {
    @Environment(Vault.self) private var vault
    @State private var isScanning = false

    @State private var tab = "Waiting"
    @State private var creating = false
    @State private var collections = false

    var body: some View {
        Pages(place: .approvals) {
            TimelineView(.everyMinute) { clock in
                let requests = vault.requests
                let active = requests.sessions.filter { ($0.until ?? .distantPast) > clock.date }
                CardPage {
                    if tab == "Waiting" {
                        rows(requests.waiting, now: clock.date)
                        if !active.isEmpty { rows(active, now: clock.date, title: "Active sessions") }
                        if requests.waiting.isEmpty && active.isEmpty { Text("No requests").foregroundStyle(.secondary) }
                    } else if tab == "Sessions" {
                        if active.isEmpty { Text("No active sessions").foregroundStyle(.secondary) }
                        rows(active, now: clock.date)
                    } else {
                        let past = requests.sessions.filter { ($0.until ?? .distantPast) <= clock.date } + requests.past
                        if past.isEmpty { Text("No history").foregroundStyle(.secondary) }
                        rows(past, now: clock.date)
                    }
                    if tab != "History" && vault.keys.isHere {
                        Button("Collections") { collections = true }.fontWeight(.medium).tint(.primary)
                    }
                }
            }
            .safeAreaInset(edge: .top) { Picker("Approvals", selection: $tab) {
                Text("Waiting \(vault.requests.waiting.count)").tag("Waiting")
                Text("Sessions").tag("Sessions")
                Text("History").tag("History")
            }.pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 6).background(Color.page) }
            .refreshable { await vault.pull() }
            .onPage()
            .navigationTitle("Approvals")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { IconButton("Scan", "scan") { isScanning = true } }
                if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { IconButton("New Session", "plus") { creating = true } } }
            }
            .sheet(isPresented: $isScanning) { ScanSheet { try await vault.open(link: $0) } }
            .sheet(isPresented: $creating) { AccessEditor(.new) }
            .sheet(isPresented: $collections) { CollectionsPage() }
        }
    }

    @ViewBuilder private func rows(_ requests: [Request], now: Date, title: String? = nil) -> some View {
        if !requests.isEmpty {
            Card(title: title) {
                ForEach(requests) { request in
                    Button { vault.asked = .request(request) } label: {
                        RequestRow(request: request, note: subtitle(request, now), isStrong: true)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func subtitle(_ request: Request, _ now: Date) -> String {
        let detail: String
        if request.state == .waiting { detail = request.operation }
        else if let until = request.until { detail = until > now ? left(until, from: now) : "Ended" }
        else { detail = request.state.rawValue.capitalized + " · " + (request.answeredAt ?? request.at).formatted(.dateTime.month().day().hour().minute()) }
        return "\(request.device) · \(detail)"
    }

    private func left(_ until: Date, from now: Date) -> String {
        let minutes = max(1, Int(until.timeIntervalSince(now) / 60))
        return minutes < 60 ? "\(minutes) min left" : "\((minutes + 30) / 60) h left"
    }
}

/// A sheet as high as what is in it.
struct FittedSheet<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 420

    var body: some View {
        ScrollView {
            VStack(spacing: 18) { content }
                .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationBackground(Color.page)
    }
}

struct ApproveSheet: View {
    let request: Request
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var hours: Int
    @State private var selected: Set<String>
    @State private var editing = false
    @State private var action = Action()
    /// The new values of a `write`, once shown.
    @State private var values: String?

    init(request: Request) {
        self.request = request
        hours = request.hours
        selected = Set(request.members ?? [])
    }

    var body: some View {
        FittedSheet {
            VStack(spacing: 10) {
                Text(request.operation).font(.subheadline).foregroundStyle(.secondary)
                Text(request.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            }
            Card {
                Line(request.deviceKind == .extension ? "Browser" : "Device", request.device, icon: request.deviceKind.icon, style: .color)
                if !request.isGrant && !request.command.isEmpty { detail("Command", request.command, "terminal", isMono: true) }
                if !request.folder.isEmpty { detail("Folder", request.folder, "files") }
                if !request.site.isEmpty { detail("Site", request.site, "browser") }
                if request.want == .read, !request.fields.isEmpty {
                    // What it would open of the entry, in full, because it is what the owner decides on.
                    detail("Reads", request.fields.map(fieldName).joined(separator: ", "), "secrets")
                }
                if request.want == .write {
                    HStack(spacing: 12) {
                        Text("Changes")
                        Spacer(minLength: 0)
                        Text(request.fields.map(fieldName).joined(separator: ", ")).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        if vault.keys.isHere, request.state == .waiting {
                            RowButton(values == nil ? "Show Changes" : "Hide Changes", "eye") {
                                guard values == nil else { return values = nil }
                                action.run {
                                    let keys = try await vault.keys.open("Show Changes")
                                    values = try await vault.core.values(request.id, keys: keys).map { "\(fieldName($0.name)): \($0.value)" }.joined(separator: "\n")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 50)
                }
                if request.state != .waiting {
                    Line(request.state.rawValue.capitalized, (request.answeredAt ?? request.at).formatted(date: .abbreviated, time: .shortened), icon: request.state == .approved ? "check" : "x")
                    if let until = request.until, until > .now { Line("Ends", until.formatted(date: .abbreviated, time: .shortened), icon: "schedules") }
                }
                if let values { Text(values).font(.callout.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
            }
            if request.isGrant {
                Card(title: request.isSession && request.state == .approved ? "Last used" : "Read access") {
                    ForEach(request.members ?? [], id: \.self) { id in
                        Button {
                            if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(vault.entry(id)?.title ?? "Removed").fontWeight(.medium)
                                    Text((request.reads ?? []).filter { $0.entry == id }.map { fieldName($0.field) }.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if request.state == .waiting {
                                    Image(systemName: selected.contains(id) ? "checkmark.circle.fill" : "circle")
                                } else if request.isSession && request.state == .approved {
                                    if let used = request.usage?.first(where: { $0.entry == id }) {
                                        Text(used.at, style: .relative).font(.caption).foregroundStyle(.secondary)
                                    } else { Text("Unused").font(.caption).foregroundStyle(.secondary) }
                                }
                            }.padding(14).contentShape(.rect)
                        }.buttonStyle(.plain).disabled(request.state != .waiting)
                    }
                }
            }
            if request.state != .waiting {
                if request.isSession, let until = request.until, until > .now, vault.keys.isHere {
                    WideButton("Edit Session") { editing = true }
                    WideButton("End Session", look: .quiet) {
                        vault.act { $0.revoke(request.id) } _: { try await $0.revoke(request.id) }
                        close()
                    }
                }
            } else if vault.keys.isHere {
                if request.isSession { DurationPicker(renewable: request.want == .renewable, hours: $hours) }
                HStack(spacing: 10) {
                    WideButton("Deny", look: .quiet) {
                        vault.act { $0.answer(request.id, .denied) } _: { try await $0.deny(request.id) }
                        close()
                    }
                    WideButton(request.want == .expand ? "Add" : request.want == .read ? "Allow Once" : "Approve", icon: "face") {
                        action.run {
                            let hours = request.isSession ? hours : 0
                            let members = request.isGrant ? Array(selected) : nil
                            try await vault.act("Approve \(request.title)") { $0.answer(request.id, .approved, hours: hours) } _: { try await $0.approve(request.id, hours: hours, members: members, keys: $1) }
                            close()
                        }
                    }.disabled(request.isGrant && selected.isEmpty)
                }
            } else {
                Text("This iPhone cannot approve").foregroundStyle(.secondary)
            }
        }
        .acting(action)
        .sheet(isPresented: $editing) { AccessEditor(.edit(request), saved: { close() }) }
        .hiding($values)
    }

    /// Shown in full, because it is what the owner decides on.
    private func detail(_ label: String, _ value: String, _ icon: String, isMono: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Icon(name: icon, style: .color, side: 25).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
            Text(label)
            Spacer(minLength: 0)
            Text(value).font(isMono ? .footnote.monospaced() : .body).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}
