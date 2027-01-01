import SwiftUI

extension Reading {
    /// Why it was allowed.
    var access: String {
        switch how {
        case .owner: "You"
        case .once: "Once"
        case .session: "Session"
        case .unattended: "Unattended"
        }
    }
}

/// Who opened what, by day: of one entry, or of all.
struct ActivityPage: View {
    var entry: String?
    @Environment(Vault.self) private var vault
    @State private var items: [Reading] = []
    @State private var hasMore = true
    @State private var problem = ""

    var body: some View {
        let days = Dictionary(grouping: items) { Calendar.current.startOfDay(for: $0.at) }
        List {
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                let all = days[day] ?? []
                CardHeading(dayName(day))
                ForEach(all) { item in row(item).cardRow(item, of: all) }
            }
            if hasMore, !items.isEmpty { Color.clear.frame(height: 1).bareRow().task(id: items.count) { await more() } }
        }
        .cardList()
        .overlay {
            if items.isEmpty {
                if !problem.isEmpty { Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(32) } else if !hasMore { EmptyPage("No Activity", "schedules", .color) }
            }
        }
        .onPage()
        .navigationTitle("Activity")
        .refreshable { await reload() }
        .task { await reload() }
    }

    private func row(_ item: Reading) -> some View {
        let time = item.at.formatted(date: .omitted, time: .shortened)
        let what = item.fields.map(fieldName).joined(separator: ", ")
        return HStack(spacing: 12) {
            if entry == nil, let entry = vault.entry(item.entry) { EntryTile(entry: entry) } else { DeviceTile(kind: item.deviceKind) }
            VStack(alignment: .leading, spacing: 3) {
                Text(entry == nil ? item.title.isEmpty ? "Erased" : item.title : item.device).font(.body.weight(.semibold))
                Text([entry == nil ? item.device : what, item.access, time].joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                if !item.command.isEmpty { Text(item.command).font(.caption.monospaced()).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 64)
        .accessibilityElement(children: .combine)
    }

    private func reload() async {
        do {
            // What this iPhone opened itself is sent by a sync.
            await vault.send()
            let found = try await vault.core.activity(of: entry, before: nil)
            (items, hasMore, problem) = (found.items, found.hasMore, "")
        } catch { if items.isEmpty { problem = error.localizedDescription } }
    }

    private func more() async {
        guard let last = items.last, let found = try? await vault.core.activity(of: entry, before: last.at) else { return }
        items += found.items
        hasMore = found.hasMore
    }
}

/// A day as a heading.
func dayName(_ day: Date) -> String {
    Calendar.current.isDateInToday(day) ? "Today" : Calendar.current.isDateInYesterday(day) ? "Yesterday" : day.formatted(.dateTime.weekday(.wide).month().day())
}

/// The square of a device in a list.
struct DeviceTile: View {
    let kind: DeviceKind?

    var body: some View {
        Icon(name: kind?.icon ?? "devices", style: .color, side: 24).frame(width: 38, height: 38).background(Color.fill.opacity(0.55), in: .rect(cornerRadius: 11.4))
    }
}

extension Finding.Kind {
    var title: String {
        switch self {
        case .reused: "Used more than once"
        case .weak: "Easy to guess"
        case .expired: "Expired"
        case .expiring: "Expires soon"
        case .old: "Older than a year"
        case .noCode: "No one-time code or passkey"
        }
    }
}

/// Logins and cards that need something done. Looking at the passwords takes Face ID.
struct HealthPage: View {
    @Environment(Vault.self) private var vault
    @State private var findings: [Finding]?
    @State private var action = Action()

    var body: some View {
        let kinds = Finding.Kind.allCases.map { kind in (kind, (findings ?? []).filter { $0.kind == kind }.compactMap { vault.entry($0.entry) }.found("")) }.filter { !$0.1.isEmpty }
        List {
            ForEach(kinds, id: \.0) { kind, entries in
                CardHeading("\(kind.title) · \(entries.count)")
                ForEach(entries) { entry in
                    NavigationLink(value: Navigator.Page.entry(entry.id)) { EntryRow(entry: entry, showsArrow: true) }
                        .buttonStyle(.plain).navigationLinkIndicatorVisibility(.hidden).cardRow(entry, of: entries)
                }
            }
        }
        .cardList()
        .overlay {
            if findings != nil, kinds.isEmpty { EmptyPage("All Good", "check", tint: .green) }
            if findings == nil { EmptyPage(title: "Health", icon: "tasks", style: .color) { WideButton("Check Passwords", icon: "face", fits: true, action: check).disabled(!vault.keys.isHere) } }
        }
        .onPage()
        .acting(action)
        .navigationTitle("Health")
        .task { if findings == nil, vault.keys.isHere { check() } }
        // What was changed from here is looked at again.
        .refreshable { check() }
    }

    private func check() { action.run { findings = try await vault.core.health(keys: vault.keys.open("Check your passwords")) } }
}
