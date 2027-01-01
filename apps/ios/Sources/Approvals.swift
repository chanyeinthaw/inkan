import SwiftUI

extension Request {
    var title: String { want == .vault ? "Turn On PIN" : titles.count > 3 ? "\(titles.count) Entries" : titles.joined(separator: ", ") }
}

/// A request with the seal beside it, as it waits.
struct RequestRow: View {
    let request: Request
    let note: String
    var isStrong = false

    var body: some View {
        HStack(spacing: 12) {
            Seal(side: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(request.title).fontWeight(isStrong ? .semibold : .regular)
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Icon(name: "chev", side: 18)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(.rect)
    }
}

struct ApprovalsPlace: View {
    @Environment(Vault.self) private var vault
    @State private var isScanning = false

    private var today: [Request] { vault.requests.past.filter { Calendar.current.isDateInToday($0.answeredAt ?? $0.at) } }

    var body: some View {
        Pages(place: .approvals) {
            CardPage {
                let requests = vault.requests
                if !requests.waiting.isEmpty {
                    Card(title: "Waiting") {
                        ForEach(requests.waiting) { request in
                            Button { vault.asked = .request(request) } label: { RequestRow(request: request, note: [request.device, request.command, request.site].filter { !$0.isEmpty }.joined(separator: " · ")) }.buttonStyle(.plain)
                        }
                    }
                }
                if !requests.cached.isEmpty {
                    Card(title: "Cached") {
                        ForEach(requests.cached) { request in
                            Line(label: request.title) {
                                TimelineView(.everyMinute) { now in Text("\(request.device) · \(left(request.until ?? now.date, from: now.date))") }
                                RowButton("Revoke \(request.title)", "x") { vault.act { $0.revoke(request.id) } _: { try await $0.revoke(request.id) } }
                            }
                            .contentShape(.rect)
                            .onTapGesture { vault.asked = .request(request) }
                            .accessibilityAction(named: "Show") { vault.asked = .request(request) }
                        }
                    }
                }
                if !today.isEmpty {
                    Card(title: "Today") { ForEach(today) { request in Button { vault.asked = .request(request) } label: { past(request) }.buttonStyle(.plain) } }
                }
            }
            .overlay { if vault.requests.waiting.isEmpty, vault.requests.cached.isEmpty, today.isEmpty { Text("No Requests").foregroundStyle(.secondary) } }
            .refreshable { await vault.pull() }
            .onPage()
            .navigationTitle("Approvals")
            .toolbar { ToolbarItem(placement: .primaryAction) { IconButton("Scan", "scan") { isScanning = true } } }
            .sheet(isPresented: $isScanning) { ScanSheet { try await vault.open(link: $0) } }
        }
    }

    private func past(_ request: Request) -> some View {
        HStack(spacing: 12) {
            let isApproved = request.state == .approved
            Icon(name: isApproved ? "check" : "x", side: 19).foregroundStyle(isApproved ? .green : .secondary)
                .accessibilityElement().accessibilityLabel(request.state.rawValue.capitalized)
            Text(request.title).lineLimit(1)
            Spacer(minLength: 0)
            Text(request.answeredAt ?? request.at, format: .dateTime.hour().minute()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).frame(minHeight: 50)
        .contentShape(.rect)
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
    @State private var action = Action()
    /// The new values of a `write`, once shown.
    @State private var values: String?

    init(request: Request) {
        self.request = request
        hours = request.hours
    }

    var body: some View {
        FittedSheet {
            VStack(spacing: 10) {
                Seal(side: 58)
                Text(request.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            }
            Card {
                Line(request.deviceKind == .extension ? "Browser" : "Device", request.device, icon: request.deviceKind.icon, style: .color)
                if !request.command.isEmpty { detail("Command", request.command, "terminal", isMono: true) }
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
                    if let until = request.until, until > .now { Line("Cached until", until.formatted(date: .omitted, time: .shortened), icon: "schedules") }
                }
                if let values { Text(values).font(.callout.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
            }
            if request.state != .waiting {
                EmptyView()
            } else if vault.keys.isHere {
                if request.want == .read {
                    Picker("Cache", selection: $hours) {
                        ForEach(Set([0, 1, 8, 24, request.hours]).sorted(), id: \.self) { Text($0 == 0 ? "Once" : "\($0) h") }
                    }
                    .pickerStyle(.segmented).controlSize(.large)
                }
                HStack(spacing: 10) {
                    WideButton("Deny", look: .quiet) {
                        vault.act { $0.answer(request.id, .denied) } _: { try await $0.deny(request.id) }
                        close()
                    }
                    WideButton("Approve", icon: "face") {
                        action.run {
                            let hours = request.want == .read ? hours : 0
                            try await vault.act("Approve \(request.title)") { $0.answer(request.id, .approved, hours: hours) } _: { try await $0.approve(request.id, hours: hours, keys: $1) }
                            close()
                        }
                    }
                }
            } else {
                Text("This iPhone cannot approve").foregroundStyle(.secondary)
            }
        }
        .acting(action)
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
