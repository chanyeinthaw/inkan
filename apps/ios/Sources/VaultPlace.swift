import SwiftUI

struct VaultPlace: View {
    @Environment(Vault.self) private var vault
    @State private var kind: EntryKind?
    @State private var search = ""
    @State private var new: EntryKind?
    /// Whether entries are under the kinds, which then have a line below them.
    @State private var isScrolled = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        Pages(place: .vault) {
            ScrollView { EntryList(entries: vault.entries.found(search).filter { kind == nil || $0.kind == kind || kind == .secret && $0.kind == .pair }) }
                .refreshable { await vault.pull() }
                // What is on top is solid, with a line under it.
                .scrollEdgeEffectHidden(true, for: .top)
                .scrollDismissesKeyboard(.immediately)
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, isUnder in isScrolled = isUnder }
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        if let progress = vault.progress {
                            VStack(spacing: 8) {
                                HStack { Text("Updating"); Spacer(); Text(progress.text).monospacedDigit() }.font(.footnote).foregroundStyle(.secondary)
                                ProgressBar(share: progress.share, height: 3)
                            }
                            .padding(.horizontal, 18).padding(.vertical, 8)
                        }
                        if vault.isOffline, vault.progress == nil {
                            Button { Task { await vault.pull() } } label: {
                                HStack(spacing: 8) {
                                    Circle().fill(.orange).frame(width: 7, height: 7)
                                    Text("Offline")
                                    Spacer()
                                    if vault.unsent > 0 { Text("\(vault.unsent) to send").monospacedDigit() }
                                }
                                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 8).contentShape(.rect)
                            }
                            .buttonStyle(.plain).accessibilityHint("Tries again")
                        }
                        KindTabs(kind: $kind)
                    }
                        .background { Color.page.ignoresSafeArea(edges: .top) }
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.edge).frame(height: 1 / scale).opacity(isScrolled ? 1 : 0) }
                }
                .background(Color.page.ignoresSafeArea())
                .dock {
                    if search.isEmpty { WaitingCard() }
                    SearchField(text: $search)
                }
                .navigationTitle("Vault")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            ForEach(EntryKind.allCases, id: \.self) { kind in Button(kind.name, image: ImageResource(name: "line-\(kind.icon)", bundle: .main)) { new = kind } }
                        } label: { IconLabel(name: "New", icon: "plus") }
                    }
                }
                .sheet(item: $new) { EntryForm(kind: $0) }
        }
    }
}

extension EntryKind: Identifiable { var id: Self { self } }

struct EntryList: View {
    let entries: [Entry]

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(entries) { entry in NavigationLink(value: Navigator.Page.entry(entry.id)) { EntryRow(entry: entry) } }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { if entries.isEmpty { Text("No Entries").foregroundStyle(.secondary).padding(.top, 60) } }
    }
}

private struct KindTabs: View {
    @Binding var kind: EntryKind?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                tab(nil, "All")
                ForEach([EntryKind.login, .card, .secret, .note]) { tab($0, "\($0.name)s") }
            }
            .padding(.horizontal, 10)
        }
        .scrollIndicators(.hidden)
        // It lies under the bar without scrolling there, and would stay blurred.
        .scrollEdgeEffectHidden(true, for: .all)
        .padding(.bottom, 6)
        .sensoryFeedback(.selection, trigger: kind)
    }

    private func tab(_ value: EntryKind?, _ label: String) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { kind = value } } label: {
            Text(label).font(.callout.weight(.medium))
                .foregroundStyle(kind == value ? .primary : .secondary)
                .padding(.horizontal, 14).frame(height: 42)
                .background(kind == value ? Color.fill : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kind == value ? .isSelected : [])
    }
}

/// The first request that waits for the owner.
private struct WaitingCard: View {
    @Environment(Vault.self) private var vault

    var body: some View {
        if let request = vault.requests.waiting.first {
            Button { vault.asked = .request(request) } label: {
                RequestRow(request: request, note: "\(request.device) · \(request.at.formatted(.relative(presentation: .named)))", isStrong: true).outlined(22)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.bottom, 10)
            .transition(.opacity)
        }
    }
}

struct TrashPage: View {
    @Environment(Vault.self) private var vault
    @State private var editMode = EditMode.inactive
    @State private var selection = Set<String>()
    /// What is about to be erased for good, until the owner says yes.
    @State private var erasing: [Entry] = []
    @State private var action = Action()

    private var entries: [Entry] { vault.entries.filter(\.isTrashed).sorted { $0.changedAt > $1.changedAt } }
    private var isSelecting: Bool { editMode.isEditing }

    var body: some View {
        List(selection: $selection) {
            ForEach(entries) { entry in
                NavigationLink(value: Navigator.Page.entry(entry.id)) { EntryRow(entry: entry) }
                    .buttonStyle(.plain)
                    // Without the list's own arrow, a row is the same as in the vault.
                    .navigationLinkIndicatorVisibility(.hidden)
                    .listRowInsets(.init()).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    .swipeActions(edge: .leading) { Button("Restore", systemImage: "arrow.uturn.backward") { restore([entry]) }.tint(.green) }
                    .swipeActions(edge: .trailing) { Button("Erase", systemImage: "trash", role: .destructive) { erasing = [entry] } }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
        .overlay { if entries.isEmpty { Text("Trash Is Empty").foregroundStyle(.secondary) } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                HStack(spacing: 10) {
                    WideButton("Erase", look: .quiet) { erasing = chosen }
                    WideButton("Restore") { restore(chosen) }
                }
                .disabled(chosen.isEmpty)
                .padding(.horizontal, 16).padding(.vertical, 8).background(Color.page)
            }
        }
        .onPage()
        .acting(action)
        .navigationTitle("Trash")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if isSelecting { IconButton("Done", "check") { finish() } } else { Menu {
                    Button("Select", systemImage: "checkmark.circle") { withAnimation { editMode = .active } }
                    Button("Restore All", systemImage: "arrow.uturn.backward") { restore(entries) }
                    Button("Erase All", systemImage: "trash", role: .destructive) { erasing = entries }
                } label: { IconLabel(name: "Actions", icon: "dots") }
                .disabled(entries.isEmpty) }
            }
        }
        // An alert, because a dialog would point at a menu that has closed.
        .alert(erasing.count == 1 ? "Erase \(erasing[0].title) and its history?" : "Erase \(erasing.count) entries and their history?", isPresented: .init { !erasing.isEmpty } set: { if !$0 { erasing = [] } }) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) { erase(erasing) }
        }
    }

    private var chosen: [Entry] { entries.filter { selection.contains($0.id) } }

    private func finish() {
        selection = []
        withAnimation { editMode = .inactive }
    }

    private func restore(_ entries: [Entry]) {
        let ids = entries.map(\.id)
        vault.act { shown in for id in ids { shown.entry(id) { $0.isTrashed = false } } } _: { core in for id in ids { try await core.untrash(id) } }
        finish()
    }

    private func erase(_ entries: [Entry]) {
        let ids = Set(entries.map(\.id))
        vault.act { $0.entries.removeAll { ids.contains($0.id) } } _: { core in for id in ids { try await core.erase(id) } }
        finish()
    }
}
