import SwiftUI

extension Request {
    /// Whether the owner chooses which of its secrets to give.
    var isGrant: Bool { want == .session || want == .expand }
    /// Whether its answer is used up at once.
    var isOnce: Bool { want == .read || want == .code }
    /// What kind of answer it wants.
    var access: String {
        switch want {
        case .session: length(hours)
        case .expand: "Add to Session"
        case .write, .act: "Change"
        case .vault: "PIN"
        case .read, .code: "Once"
        }
    }
    var title: String { isGrant ? command : want == .vault ? "Turn On PIN" : want == .code ? "Code for \(titles.first ?? "")" : titles.count > 3 ? "\(titles.count) Entries" : titles.joined(separator: ", ") }
    /// Who asks and from where.
    var origin: String { [device, folder.isEmpty ? site : folder].filter { !$0.isEmpty }.joined(separator: " · ") }

    func isActive(_ now: Date) -> Bool { want == .session && state == .approved && (until ?? .distantPast) > now }

    /// How an answered request ended.
    var fate: String {
        switch state {
        case .waiting, .expired: "Not answered"
        case .denied: "Denied"
        case .revoked: "Ended"
        case .approved: want == .session ? "Ended" : isOnce ? "Once" : "Approved"
        }
    }

    /// The fields of one entry that it is about. A read of `otp` gives the secret that makes all codes.
    func fields(of entry: String) -> String {
        let names = want == .write ? fields : (reads ?? []).filter { $0.entry == entry }.map(\.field)
        return names.map { $0 == "otp" && want != .code && want != .write ? "Setup Secret" : fieldName($0) }.joined(separator: ", ")
    }
}

/// Hours in words, such as `1 hour` or `7 days`.
func length(_ hours: Int) -> String { hours % 24 == 0 ? hours == 24 ? "1 day" : "\(hours / 24) days" : hours == 1 ? "1 hour" : "\(hours) hours" }

func secrets(_ count: Int) -> String { count == 1 ? "1 secret" : "\(count) secrets" }

extension Vault {
    /// Gives a request what it asks for, or only `members` of it, after Face ID. What it gives comes before its name,
    /// which the agent chose.
    func approve(_ request: Request, hours: Int, members: [String]? = nil) async throws {
        let count = secrets((members ?? request.members ?? []).count)
        let reason = switch request.want {
        case .session: "Give \(request.device) \(count) for \(length(hours))"
        case .expand: "Add \(count) to \(request.title)"
        case .act: "\(request.title), as \(request.device) asks"
        default: "Approve \(request.title)"
        }
        let hours = request.want == .session ? hours : 0
        try await act(reason) { $0.answer(request.id, .approved, hours: hours, members: members) } _: { try await $0.approve(request.id, hours: hours, members: members, keys: $1) }
    }

    func deny(_ request: Request) { act { $0.answer(request.id, .denied) } _: { try await $0.deny(request.id) } }
    func end(_ session: Request) { act { $0.revoke(session.id) } _: { try await $0.revoke(session.id) } }

    /// The entries that a request is about and that are still there.
    func members(_ request: Request) -> [Entry] { (request.members ?? []).compactMap(entry) }
}

/// The squares of a few entries, one over the other.
struct TileStack: View {
    let entries: [Entry]
    var side: CGFloat = 28

    var body: some View {
        HStack(spacing: -side * 0.3) {
            ForEach(entries.prefix(3)) { entry in
                EntryTile(entry: entry, side: side)
                    .background(Color.raised, in: .rect(cornerRadius: side * 0.3))
                    .overlay { RoundedRectangle(cornerRadius: side * 0.3).stroke(Color.raised, lineWidth: 2) }
            }
        }
    }
}

/// What a request or session is, with a picture in front.
struct RequestRow<Picture: View>: View {
    let title: String
    let note: String
    @ViewBuilder let picture: Picture

    var body: some View {
        HStack(spacing: 12) {
            picture.frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(note).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Icon(name: "chev", side: 16).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 64)
        .contentShape(.rect)
    }
}

/// A request that waits, with its answers.
private struct RequestCard: View {
    let request: Request
    let open: () -> Void
    @Environment(Vault.self) private var vault
    @State private var action = Action()

    /// The fields that a read wants, by entry when it is about several.
    private var asked: String {
        let ids = request.members ?? []
        return ids.map { ids.count == 1 ? request.fields(of: $0) : "\(vault.entry($0)?.title ?? "Removed"): \(request.fields(of: $0))" }.joined(separator: "\n")
    }

    var body: some View {
        let members = vault.members(request)
        VStack(alignment: .leading, spacing: 14) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Seal(side: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(request.title).font(.body.weight(.semibold))
                            Text(request.origin).font(.footnote).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(request.access).font(.footnote.weight(.medium)).foregroundStyle(.secondary).fixedSize()
                    }
                    if request.isGrant {
                        HStack(spacing: 10) {
                            TileStack(entries: members)
                            Text(request.titles.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                    } else {
                        // All that it gives, because it can be allowed from here.
                        if request.want == .read { Text(asked).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                        if !request.command.isEmpty { Text(request.command).font(.footnote.monospaced()).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            if vault.keys.isHere {
                HStack(spacing: 10) {
                    WideButton("Deny", look: .quiet) { vault.deny(request) }
                    // What would change is on the sheet.
                    if request.want == .write || request.told != nil { WideButton("Review", action: open) } else {
                        WideButton(request.want == .expand ? "Add" : request.isOnce ? "Allow Once" : "Approve", icon: "face") { action.run { try await vault.approve(request, hours: request.hours) } }
                    }
                }
            }
        }
        .padding(14)
        .outlined(24)
        .acting(action)
    }
}

/// How much of a session is left.
struct TimeRing: View {
    let session: Request
    let now: Date
    var side: CGFloat = 34

    private var share: Double { min(1, max(0.02, (session.until ?? now).timeIntervalSince(now) / (Double(max(session.hours, 1)) * 3600))) }

    var body: some View {
        let width = side * 0.1
        Circle().stroke(Color.fill, lineWidth: width)
            .overlay { Circle().trim(from: 0, to: share).stroke(.primary, style: .init(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90)) }
            .padding(width / 2).frame(width: side, height: side).accessibilityHidden(true)
    }
}

/// The time to come, as a number and its unit.
func left(_ until: Date, from now: Date) -> (Int, String) {
    let minutes = max(1, Int(until.timeIntervalSince(now) / 60))
    if minutes < 90 { return (minutes, "min") }
    return minutes < 48 * 60 ? ((minutes + 30) / 60, "h") : ((minutes + 720) / 1440, "days")
}

struct ApprovalsPlace: View {
    private enum Part { case requests, sessions, history }

    @Environment(Vault.self) private var vault
    @Environment(Navigator.self) private var navigator
    @State private var part: Part?
    @State private var isCreating = false

    var body: some View {
        let part = part ?? best
        Pages(place: .approvals) {
            VStack(spacing: 0) {
                tabs(part)
                TimelineView(.everyMinute) { clock in
                    let waiting = vault.requests.waiting, active = active(clock.date)
                    switch part {
                    case .requests:
                        CardPage { ForEach(waiting) { request in RequestCard(request: request) { vault.asked = .request(request) } } }
                            .overlay { if waiting.isEmpty { EmptyPage("No Requests", "stamp") } }
                    case .sessions:
                        CardPage { if !active.isEmpty { Card { ForEach(active) { row($0, clock.date) } } } }
                            .overlay { if active.isEmpty { EmptyPage(title: "No Sessions", icon: "terminal", style: .color) { if vault.keys.isHere { WideButton("New Session", icon: "plus", fits: true) { isCreating = true } } } } }
                    case .history: HistoryList(requests: vault.requests.sessions.filter { !$0.isActive(clock.date) } + vault.requests.past)
                    }
                }
                .scrollEdgeEffectHidden(true, for: .top)
            }
            .refreshable { await vault.pull() }
            .onPage()
            .navigationTitle("Approvals")
            .toolbar {
                if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { IconButton("New Session", "plus") { isCreating = true } } }
            }
            .sheet(isPresented: $isCreating) { SecretPicker(.newSession(name: "", members: [])) }
        }
        // It opens where there is something to see, and then only a tap changes that.
        .onAppear { if self.part == nil { self.part = best } }
        .onChange(of: navigator.place) { _, place in if place == .approvals { self.part = best } }
    }

    private func tabs(_ part: Part) -> some View {
        let waiting = vault.requests.waiting.count, active = active(.now).count
        return PillTabs(selection: .init { part } set: { self.part = $0 }, options: [
            (.requests, waiting == 0 ? "Requests" : "Requests \(waiting)"),
            (.sessions, active == 0 ? "Sessions" : "Sessions \(active)"),
            (.history, "History"),
        ], dotted: waiting == 0 ? nil : .requests)
    }

    private var best: Part { !vault.requests.waiting.isEmpty ? .requests : !active(.now).isEmpty ? .sessions : .history }

    private func active(_ now: Date) -> [Request] { vault.requests.sessions.filter { $0.isActive(now) } }

    private func row(_ session: Request, _ now: Date) -> some View {
        let (number, unit) = left(session.until ?? now, from: now)
        return NavigationLink(value: Navigator.Page.session(session.id)) {
            HStack(spacing: 0) {
                RequestRow(title: session.title, note: "\(session.device) · \(number) \(unit) left") { TimeRing(session: session, now: now) }
                    .overlay(alignment: .trailing) { TileStack(entries: vault.members(session), side: 24).padding(.trailing, 42) }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { if vault.keys.isHere { Button("End Session", role: .destructive) { vault.end(session) } } }
    }
}

/// What was answered, by day.
private struct HistoryList: View {
    let requests: [Request]
    @Environment(Vault.self) private var vault

    private func at(_ request: Request) -> Date { request.answeredAt ?? request.at }

    var body: some View {
        let days = Dictionary(grouping: requests) { Calendar.current.startOfDay(for: at($0)) }
        List {
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                let all = (days[day] ?? []).sorted { at($0) > at($1) }
                CardHeading(dayName(day))
                ForEach(all) { request in
                    Button { vault.asked = .request(request) } label: {
                        RequestRow(title: request.title, note: "\(request.device) · \(request.fate) · \(at(request).formatted(date: .omitted, time: .shortened))") { picture(request) }
                    }
                    .buttonStyle(.plain)
                    .cardRow(request, of: all)
                }
            }
        }
        .cardList()
        .overlay { if requests.isEmpty { EmptyPage("No History", "schedules", .color) } }
    }

    @ViewBuilder private func picture(_ request: Request) -> some View {
        if !request.isGrant, let entry = vault.members(request).first { EntryTile(entry: entry) } else { DeviceTile(kind: request.deviceKind) }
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

/// Whether something is chosen.
struct CheckMark: View {
    let isOn: Bool

    var body: some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title2)
            .foregroundStyle(isOn ? Color.primary : Color.secondary.opacity(0.4)).accessibilityHidden(true)
    }
}

struct DurationPicker: View {
    static let choices = [1, 4, 24, 168, 720]
    @Binding var hours: Int

    var body: some View {
        Picker("Duration", selection: $hours) {
            // What an agent asked for may be another one.
            ForEach(Set(Self.choices + [hours]).sorted(), id: \.self) { Text($0 < 24 ? "\($0) h" : $0 % 24 == 0 ? $0 == 24 ? "1 day" : "\($0 / 24) days" : "\($0) h") }
        }
        .pickerStyle(.segmented)
    }
}

/// One secret of a request or session: what it is and which of its fields.
struct MemberRow<End: View>: View {
    let entry: Entry?
    let fields: String
    @ViewBuilder let end: End

    var body: some View {
        HStack(spacing: 12) {
            if let entry { EntryTile(entry: entry) }
            VStack(alignment: .leading, spacing: 3) {
                Text(entry?.title ?? "Removed").font(.body.weight(.semibold))
                if !fields.isEmpty { Text(fields).font(.footnote).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            end
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 60).contentShape(.rect)
    }
}

struct ApproveSheet: View {
    /// The request as it was when the sheet opened.
    private let opened: Request
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var hours: Int
    @State private var selected: Set<String>
    @State private var action = Action()
    /// The new values of a `write`, once shown.
    @State private var values: String?

    init(request: Request) {
        opened = request
        hours = request.hours
        selected = Set(request.members ?? [])
    }

    /// As it is now: another device may have answered it.
    private var request: Request { (vault.requests.waiting + vault.requests.sessions + vault.requests.past).first { $0.id == opened.id } ?? opened }
    private var isWaiting: Bool { request.state == .waiting }

    var body: some View {
        FittedSheet {
            VStack(spacing: 6) {
                Icon(name: request.deviceKind.icon, style: .color, side: 46).padding(.bottom, 4)
                Text(request.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                Text(request.origin).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let told = request.told {
                if !told.lines.isEmpty { Card { ForEach(Array(told.lines.enumerated()), id: \.offset) { Text($1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50) } } }
            } else if let members = request.members, !members.isEmpty {
                Card { ForEach(members, id: \.self, content: member) }
            }
            if !request.isGrant || !isWaiting || !request.site.isEmpty && !request.folder.isEmpty { Card {
                if !request.isGrant { Line("Access", request.access) }
                if !request.isGrant, !request.command.isEmpty { detail("Command", request.command, isMono: true) }
                if !request.site.isEmpty, !request.folder.isEmpty { detail("Site", request.site) }
                if request.want == .write, isWaiting, vault.keys.isHere {
                    Line(label: "New values") { RowButton(values == nil ? "Show Changes" : "Hide Changes", "eye", action: showValues) }
                }
                if let values { Text(values).font(.callout.monospaced()).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
                if !isWaiting { Line(request.fate, (request.answeredAt ?? request.at).formatted(date: .abbreviated, time: .shortened)) }
            } }
            if isWaiting { answers }
        }
        .acting(action)
        .hiding($values)
    }

    @ViewBuilder private func member(_ id: String) -> some View {
        let entry = vault.entry(id)
        if request.isGrant, isWaiting {
            Button { if selected.contains(id) { selected.remove(id) } else { selected.insert(id) } } label: {
                MemberRow(entry: entry, fields: request.fields(of: id)) { CheckMark(isOn: selected.contains(id)) }
            }
            .buttonStyle(.plain).accessibilityAddTraits(selected.contains(id) ? .isSelected : [])
        } else { MemberRow(entry: entry, fields: request.fields(of: id)) {} }
    }

    @ViewBuilder private var answers: some View {
        if vault.keys.isHere {
            if request.want == .session { DurationPicker(hours: $hours) }
            HStack(spacing: 10) {
                WideButton("Deny", look: .quiet) {
                    vault.deny(request)
                    close()
                }
                WideButton(verb, icon: "face", look: request.told?.isGrave == true ? .grave : .main) {
                    action.run {
                        try await vault.approve(request, hours: hours, members: request.isGrant ? selected.sorted() : nil)
                        close()
                    }
                }
                .disabled(request.isGrant && selected.isEmpty)
            }
        } else { Text("This iPhone cannot approve").foregroundStyle(.secondary) }
    }

    private var verb: String {
        if let told = request.told { return told.verb }
        let isPart = request.isGrant && selected.count < (request.members ?? []).count && !selected.isEmpty
        return (request.want == .expand ? "Add" : request.isOnce ? "Allow Once" : "Approve") + (isPart ? " \(selected.count)" : "")
    }

    private func showValues() {
        guard values == nil else { return values = nil }
        action.run {
            let keys = try await vault.keys.open("Show Changes")
            let hasSeveral = (request.members ?? []).count > 1
            values = try await vault.core.values(request.id, keys: keys).map {
                let line = "\(fieldName($0.name)): \($0.value)"
                return hasSeveral ? "\($0.entry.flatMap(vault.entry)?.title ?? "Removed")\n  \(line)" : line
            }.joined(separator: "\n")
        }
    }

    /// Shown in full, because it is what the owner decides on.
    private func detail(_ label: String, _ value: String, isMono: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
            Spacer(minLength: 0)
            Text(value).font(isMono ? .footnote.monospaced() : .body).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}
