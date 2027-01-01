import SwiftUI

/// What a page shows while it has nothing: blank cards behind its icon, and what to do about it, if anything.
struct EmptyPage<Actions: View>: View {
    let title: String
    let icon: String
    var style = Icon.Style.line
    var tint = Color.primary
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                ZStack {
                    blank.rotationEffect(.degrees(-11)).offset(x: -24)
                    blank.rotationEffect(.degrees(11)).offset(x: 24)
                    Icon(name: icon, style: style, side: 38).foregroundStyle(tint).frame(width: 76, height: 76).outlined(22).shadow(color: .black.opacity(0.07), radius: 9, y: 6)
                }
                .frame(width: 132, height: 96).accessibilityHidden(true)
                Text(title).font(.title3.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
            }
            // The page under it can still be pulled.
            .allowsHitTesting(false)
            actions
        }
        .padding(.horizontal, 16).frame(maxWidth: .infinity)
    }

    private var blank: some View { Color.clear.frame(width: 65, height: 65).outlined(19) }
}

extension EmptyPage where Actions == EmptyView {
    init(_ title: String, _ icon: String, _ style: Icon.Style = .line, tint: Color = .primary) { self.init(title: title, icon: icon, style: style, tint: tint) {} }
}

/// A search that found nothing, which can become a login.
struct NothingFound: View {
    let search: String
    @State private var isAdding = false

    var body: some View {
        EmptyPage(title: "No “\(search)”", icon: "search") { WideButton("New Login", icon: "plus", fits: true) { isAdding = true } }
            .sheet(isPresented: $isAdding) { EntryForm(kind: .login, fields: ["title": search]) }
    }
}

extension EntryKind {
    /// What the vault calls all of them.
    var plural: String {
        switch self {
        case .login: "Logins"
        case .secret: "Secrets"
        case .key: "Keys"
        case .card: "Cards"
        case .note: "Notes"
        }
    }
}
