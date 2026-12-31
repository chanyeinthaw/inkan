import SwiftUI

struct VaultPlace: View {
    @Environment(Vault.self) private var vault
    @State private var kind: EntryKind?
    @State private var search = ""
    @State private var new: EntryKind?

    var body: some View {
        Pages(place: .vault) {
            ScrollView { EntryList(entries: vault.entries.found(search).filter { kind == nil || $0.kind == kind || kind == .secret && $0.kind == .pair }) }
                .scrollDismissesKeyboard(.immediately)
                .safeAreaInset(edge: .top, spacing: 0) { KindTabs(kind: $kind) }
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

    var body: some View {
        ScrollView { EntryList(entries: vault.entries.filter(\.isTrashed).sorted { $0.changedAt > $1.changedAt }) }
            .onPage()
            .navigationTitle("Trash")
    }
}
