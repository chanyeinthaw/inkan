import SwiftUI

/// An icon from `icons` in the repository or in this app. Its line and solid versions take the text's colour.
struct Icon: View {
    enum Style: String { case color, line, solid }

    let name: String
    var style = Style.line
    var side: CGFloat = 22

    var body: some View { Image(decorative: "\(style.rawValue)-\(name)").resizable().scaledToFit().frame(width: side, height: side) }
}

/// The app's own mark, the same as its icon.
struct Seal: View {
    let side: CGFloat

    var body: some View {
        Image(decorative: "app-icon").resizable().scaledToFit().frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: side * 0.23)).overlay { RoundedRectangle(cornerRadius: side * 0.23).strokeBorder(Color.edge, lineWidth: .hairline) }
    }
}

nonisolated extension CGFloat {
    /// Every outline and every line between rows.
    static let hairline: CGFloat = 0.5
}

/// The look of the app's pages: near white or near black, with outlined cards on them.
extension Color {
    /// SwiftUI may ask for the colour on any thread.
    private static func either(_ light: UIColor, _ dark: UIColor) -> Color { Color(UIColor { @Sendable in $0.userInterfaceStyle == .dark ? dark : light }) }

    static let page = either(UIColor(white: 0.988, alpha: 1), UIColor(red: 0.043, green: 0.043, blue: 0.047, alpha: 1))
    static let raised = either(.white, UIColor(red: 0.102, green: 0.102, blue: 0.11, alpha: 1))
    static let edge = either(UIColor(white: 0, alpha: 0.1), UIColor(white: 1, alpha: 0.13))
    static let fill = either(UIColor(red: 0.925, green: 0.925, blue: 0.933, alpha: 1), UIColor(red: 0.173, green: 0.173, blue: 0.184, alpha: 1))
    /// Behind a swiped row, under a white icon.
    static let swipe = either(UIColor(white: 0.08, alpha: 1), UIColor(white: 0.35, alpha: 1))
    /// Only for the seal and what waits for the owner.
    static let seal = either(UIColor(red: 0.835, green: 0.251, blue: 0.169, alpha: 1), UIColor(red: 0.886, green: 0.322, blue: 0.235, alpha: 1))
    static let link = either(UIColor(red: 0.184, green: 0.486, blue: 0.965, alpha: 1), UIColor(red: 0.357, green: 0.608, blue: 1, alpha: 1))
}

extension View {
    /// The outlined square that a list's icon is in.
    func iconTile(_ side: CGFloat = 42) -> some View { frame(width: side, height: side).outlined(side * 0.28) }

    func outlined(_ radius: CGFloat, _ color: Color = .edge) -> some View {
        background(Color.raised, in: .rect(cornerRadius: radius)).overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(color, lineWidth: .hairline) }
    }
}

/// Rows under each other in one outline, with a line between them.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 14).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Rectangle().fill(Color.edge).frame(height: .hairline).padding(.leading, 16) }
                        row
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 24))
            .outlined(24)
        }
    }
}

/// A part of a card's outline: its sides, and the end that the row is at.
private nonisolated struct RowEdge: Shape {
    let isFirst: Bool
    let isLast: Bool

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: .hairline / 2, dy: 0), radius: CGFloat = 24
        let top = isFirst ? box.minY + .hairline / 2 : box.minY, bottom = isLast ? box.maxY - .hairline / 2 : box.maxY
        var path = Path()
        if isFirst {
            path.move(to: CGPoint(x: box.minX, y: isLast ? box.midY : bottom))
            path.addArc(tangent1End: CGPoint(x: box.minX, y: top), tangent2End: CGPoint(x: box.midX, y: top), radius: radius)
            path.addArc(tangent1End: CGPoint(x: box.maxX, y: top), tangent2End: CGPoint(x: box.maxX, y: box.midY), radius: radius)
            path.addLine(to: CGPoint(x: box.maxX, y: isLast ? box.midY : bottom))
        }
        if isLast {
            path.move(to: CGPoint(x: box.minX, y: isFirst ? box.midY : top))
            path.addArc(tangent1End: CGPoint(x: box.minX, y: bottom), tangent2End: CGPoint(x: box.midX, y: bottom), radius: radius)
            path.addArc(tangent1End: CGPoint(x: box.maxX, y: bottom), tangent2End: CGPoint(x: box.maxX, y: box.midY), radius: radius)
            path.addLine(to: CGPoint(x: box.maxX, y: isFirst ? box.midY : top))
        }
        if !isFirst, !isLast {
            for x in [box.minX, box.maxX] {
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: bottom))
            }
        }
        return path
    }
}

extension View {
    /// A row of a `List` that looks as in a `Card`. Only a list makes its rows as they show and has swipes.
    func cardRow(isFirst: Bool = true, isLast: Bool = true) -> some View {
        listRowInsets(.init()).listRowSeparator(.hidden).listRowBackground(
            UnevenRoundedRectangle(topLeadingRadius: isFirst ? 24 : 0, bottomLeadingRadius: isLast ? 24 : 0, bottomTrailingRadius: isLast ? 24 : 0, topTrailingRadius: isFirst ? 24 : 0)
                .fill(Color.raised)
                .overlay { RowEdge(isFirst: isFirst, isLast: isLast).stroke(Color.edge, lineWidth: .hairline) }
                .overlay(alignment: .bottom) { if !isLast { Rectangle().fill(Color.edge).frame(height: .hairline).padding(.leading, 16) } }
        )
    }

    /// The same for one of `rows`.
    func cardRow<Row: Identifiable>(_ row: Row, of rows: [Row]) -> some View { cardRow(isFirst: row.id == rows.first?.id, isLast: row.id == rows.last?.id) }

    /// A row of a `List` outside of its cards.
    func bareRow() -> some View { listRowInsets(.init()).listRowSeparator(.hidden).listRowBackground(Color.clear) }

    /// A `List` whose rows are in cards.
    func cardList() -> some View {
        listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 1)
            .contentMargins(.top, 6, for: .scrollContent).contentMargins(.bottom, 20, for: .scrollContent).contentMargins(.horizontal, 16, for: .scrollContent)
    }
}

/// The name of a card in a `List`.
struct CardHeading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 14).padding(.top, 18).padding(.bottom, 8).bareRow()
    }
}

/// A row of a card: what it is, and at its end the value or controls.
struct Line<Value: View>: View {
    let label: String
    var icon: String?
    var style = Icon.Style.line
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: 12) {
            if let icon { Icon(name: icon, style: style, side: style == .color ? 25 : 21) }
            Text(label).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 4) { value }.foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 50)
        .contentShape(.rect)
    }
}

extension Line where Value == Text {
    init(_ label: String, _ value: String = "", icon: String? = nil, style: Icon.Style = .line) {
        self.init(label: label, icon: icon, style: style) { Text(value) }
    }
}

/// A button that is only an icon, named for VoiceOver.
struct IconButton: View {
    let name: String
    let icon: String
    var side: CGFloat = 22
    let action: () -> Void

    init(_ name: String, _ icon: String, side: CGFloat = 22, action: @escaping () -> Void) { (self.name, self.icon, self.side, self.action) = (name, icon, side, action) }

    var body: some View { Button(action: action) { IconLabel(name: name, icon: icon, side: side) }.tint(Color.primary) }
}

struct IconLabel: View {
    let name: String
    let icon: String
    var side: CGFloat = 22

    var body: some View { Label { Text(name) } icon: { Icon(name: icon, side: side) }.labelStyle(.iconOnly) }
}

/// A small icon button inside a row.
struct RowButton: View {
    let name: String
    let icon: String
    let action: () -> Void

    init(_ name: String, _ icon: String, action: @escaping () -> Void) { (self.name, self.icon, self.action) = (name, icon, action) }

    var body: some View {
        Button(action: action) { Icon(name: icon, side: 19).foregroundStyle(.secondary).frame(width: 32, height: 38).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }
}

/// The wide buttons at the end of a page or sheet. One that `fits` is as wide as its words.
struct WideButton: View {
    /// `grave` is for what the owner should not approve by habit.
    enum Look { case main, quiet, link, grave }

    let label: String
    var icon: String?
    var look = Look.main
    var fits = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ label: String, icon: String? = nil, look: Look = .main, fits: Bool = false, action: @escaping () -> Void) { (self.label, self.icon, self.look, self.fits, self.action) = (label, icon, look, fits, action) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Icon(name: icon, side: 21) }
                Text(label).fontWeight(.semibold)
            }
            .padding(.horizontal, fits ? 24 : 0).frame(maxWidth: fits ? nil : .infinity).frame(height: 50)
            .foregroundStyle(isEnabled ? ink : .secondary)
            .background(isEnabled ? back : .fill, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private var ink: Color { look == .main ? .page : look == .link ? .link : look == .grave ? .seal : .primary }
    private var back: Color { look == .main ? .primary : look == .link ? .clear : .fill }
}

/// Only moves when something came.
struct ProgressBar: View {
    let share: Double
    var height: CGFloat = 6

    var body: some View {
        Capsule().fill(Color.fill).frame(height: height)
            .overlay(alignment: .leading) { GeometryReader { Capsule().fill(.primary).frame(width: $0.size.width * share) } }
            .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(share.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// How a view gets the icon of a website: a file in the app's folder, or none. Unset where there is no vault, as in
/// AutoFill, and then a login shows its first letter.
private struct SiteIconKey: EnvironmentKey { static let defaultValue: (@Sendable (String) async -> URL?)? = nil }

extension EnvironmentValues {
    var siteIcon: (@Sendable (String) async -> URL?)? {
        get { self[SiteIconKey.self] }
        set { self[SiteIconKey.self] = newValue }
    }
}

extension Entry {
    /// The website that a login belongs to, when it is one on the internet.
    var siteHost: String? {
        guard kind == .login, let url = urls.first else { return nil }
        let text = url.contains("://") ? url : "https://\(url)"
        guard let host = URL(string: text)?.host(percentEncoded: false)?.lowercased(), host.contains("."), !host.allSatisfy({ $0.isNumber || $0 == "." }), host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { return nil }
        return host
    }
}

/// An entry's picture: the icon of its website, a login's first letter, or what kind of entry it is.
struct EntryTile: View {
    let entry: Entry
    var side: CGFloat = 38
    @Environment(\.siteIcon) private var siteIcon
    @State private var picture: UIImage?

    private static let colors: [Color] = [.primary, .orange, .purple, .teal, .indigo, .brown]

    var body: some View {
        Group {
            switch entry.kind {
            case .login where picture != nil: Image(uiImage: picture!).resizable().scaledToFit().clipShape(.rect(cornerRadius: side * 0.2)).padding(side * 0.18)
            case .login: Text(entry.title.prefix(1).uppercased()).font(.system(size: side * 0.44, weight: .semibold)).foregroundStyle(Self.colors[entry.title.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Self.colors.count])
            case .card: Icon(name: "card", side: side * 0.58).foregroundStyle(Color.link)
            case .note: Icon(name: "note", side: side * 0.58).foregroundStyle(.green)
            case .secret: Icon(name: "secrets", style: .color, side: side * 0.6)
            case .key: Icon(name: "keyfile", style: .color, side: side * 0.66)
            }
        }
        .frame(width: side, height: side)
        .background(entry.kind == .secret ? Color.orange.opacity(0.12) : Color.fill.opacity(0.55), in: .rect(cornerRadius: side * 0.3))
        .accessibilityHidden(true)
        .task(id: entry.siteHost) {
            guard let host = entry.siteHost, let siteIcon, let file = await siteIcon(host) else { return picture = nil }
            picture = UIImage(contentsOfFile: file.path)
        }
    }
}

struct EntryRow<Detail: View>: View {
    let entry: Entry
    let showsArrow: Bool
    let detail: Detail

    init(entry: Entry, showsArrow: Bool = false, @ViewBuilder detail: () -> Detail = { EmptyView() }) {
        self.entry = entry
        self.showsArrow = showsArrow
        self.detail = detail()
    }

    var body: some View {
        HStack(spacing: 12) {
            EntryTile(entry: entry)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.body.weight(.semibold)).lineLimit(1)
                if let about = entry.about { Text(about).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                detail
            }
            Spacer(minLength: 0)
            if entry.isUnsent { Image(systemName: "arrow.up").font(.footnote).foregroundStyle(.tertiary).accessibilityLabel("Not sent yet") }
            if !entry.conflicts.isEmpty { Circle().fill(Color.seal).frame(width: 9, height: 9).accessibilityLabel("Conflict") }
            if showsArrow { Icon(name: "chev", side: 16).foregroundStyle(.tertiary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 64)
        .contentShape(.rect)
    }
}

extension EntryKind {
    var name: String {
        switch self {
        case .login: "Login"
        case .card: "Card"
        case .note: "Note"
        case .secret: "Secret"
        case .key: "Key"
        }
    }

    var icon: String {
        switch self {
        case .login: "globe"
        case .card: "card"
        case .note: "note"
        case .secret: "secrets"
        case .key: "keyfile"
        }
    }
}

extension Entry {
    /// What its row says under its title.
    var about: String? {
        [username, keyNote?.text ?? "", key, hint, fields.first { $0.name == "number" }?.open ?? "", siteHost ?? ""]
            .first { !$0.isEmpty && $0.localizedCaseInsensitiveCompare(title) != .orderedSame }
    }

    func matches(_ search: String) -> Bool {
        search.isEmpty || ([title, username, key, hint] + urls + tags).contains { $0.localizedStandardContains(search) }
    }
}

extension [Entry] {
    /// Those that are not in the trash and fit the search: by title.
    func found(_ search: String) -> [Entry] {
        filter { !$0.isTrashed && $0.matches(search) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

/// Something a person started: whether it still runs, and why it failed.
@Observable
final class Action {
    private(set) var isBusy = false
    var problem = ""

    func run(_ work: @escaping () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do { try await work() } catch { if !isCancelled(error) { problem = error.localizedDescription } }
        }
    }
}

extension View {
    /// Blocks the page while the action runs, and says why it failed.
    func acting(_ action: Action) -> some View {
        disabled(action.isBusy).alert(action.problem, isPresented: .init { !action.problem.isEmpty } set: { if !$0 { action.problem = "" } }) { Button("OK") {} }
    }
}
