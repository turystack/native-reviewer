import Foundation

/// The screen a mark is made on: who asked, where they were and what was there.
public struct ReviewScreen: Sendable {
    public var app: String
    public var path: String
    public var screen: MarkScreen
    public var tree: ScreenTree
    /// The platform is the host of the address: the same screen has the same path on both, and so the same test cases.
    public static let platform = "ios"

    public init(app: String, path: String, screen: MarkScreen, tree: ScreenTree) {
        (self.app, self.path, self.screen, self.tree) = (app, path, screen, tree)
    }

    private var viewport: MarkRect { MarkRect(x: 0, y: 0, width: screen.width, height: screen.height) }

    /// Without the comment, which the person has not written yet.
    private func draft(element: ElementAnchor?, place: MarkPlace?, around: MarkRect?) -> NewMark {
        let components = around.map(tree.components(around:)) ?? []
        let title = tree.title
        return NewMark(
            app: app, comment: "",
            componentFiles: Dictionary(uniqueKeysWithValues: components.map { ($0, "\(Self.platform):\(app):\($0)") }),
            components: components, element: element, mark: place, pageTitle: title.isEmpty ? path : title,
            scope: place == nil ? .general : .here, screen: screen, url: "\(app)://\(Self.platform)\(path)"
        )
    }

    public func mark(element index: Int, at point: MarkPoint?) -> NewMark {
        let frame = tree.nodes[index].node.frame
        return draft(
            element: tree.describe(index),
            place: MarkPlace(
                areaInElement: nil, clickInElement: point.map { MarkPoint(x: ($0.x - frame.x).rounded(), y: ($0.y - frame.y).rounded()) }, covers: [],
                inDocument: frame.rounded, inViewport: frame.rounded, mode: .element
            ),
            around: frame
        )
    }

    public func mark(area: MarkRect) -> NewMark {
        let container = tree.container(of: area)
        let frame = tree.nodes[container].node.frame
        return draft(
            element: tree.describe(container),
            place: MarkPlace(
                areaInElement: MarkRect(x: area.x - frame.x, y: area.y - frame.y, width: area.width, height: area.height).rounded, clickInElement: nil,
                covers: tree.covered(by: area), inDocument: area.rounded, inViewport: area.rounded, mode: .area
            ),
            around: area
        )
    }

    public func markPage() -> NewMark {
        draft(
            element: nil,
            place: MarkPlace(areaInElement: nil, clickInElement: nil, covers: [], inDocument: viewport.rounded, inViewport: viewport.rounded, mode: .page),
            around: viewport
        )
    }

    public func note() -> NewMark { draft(element: nil, place: nil, around: nil) }

    /// The component a mark may go for everywhere it is used: the smallest around it, never the screen itself.
    public func scopes(of mark: NewMark) -> [MarkScope] {
        guard mark.mark != nil else { return [.general] }
        guard mark.mark?.mode != .page, let name = mark.components.first, ScreenPath.of(component: name) == nil else { return [.here] }
        return [.here, .component(name: name, matches: tree.matches(of: name))]
    }
}

/// The address of a screen, from the name of the view that draws it: `SeaSessionRequestPage` is `/sea-session-request`.
public enum ScreenPath {
    /// Those of native-ui, which any screen may be made of: they are screens, and never say which.
    private static func isOfTheKit(_ name: String) -> Bool { name.hasPrefix("Tury") || name == "PageScreen" || name == "WizardStepScreen" }

    static func of(component: String) -> String? {
        guard let suffix = ["Page", "Screen"].first(where: component.hasSuffix), component.count > suffix.count else { return nil }
        var path = ""
        for character in component.dropLast(suffix.count) {
            if character.isUppercase, !path.isEmpty { path.append("-") }
            path.append(character.lowercased())
        }
        return "/\(path)"
    }

    /// The last one drawn is the one on top.
    public static func of(_ components: [ScreenComponent]) -> String { components.reversed().lazy.filter { !isOfTheKit($0.name) }.compactMap { of(component: $0.name) }.first ?? "/" }
}

/// The words of the bar, the ones of react-reviewer.
public enum ReviewWords {
    public static func status(_ status: MarkStatus) -> String {
        switch status {
        case .approved: "Approved"
        case .open: "Open"
        case .reopened: "Reopened"
        case .resolved: "To check"
        }
    }

    private static let roles = [
        "button": "Button", "checkbox": "Checkbox", "combobox": "Field", "heading": "Heading", "img": "Image", "link": "Link", "listitem": "Item",
        "searchbox": "Field", "switch": "Switch", "tab": "Tab", "textbox": "Field",
    ]

    private static func shorten(_ text: String) -> String { text.count > 44 ? "\(text.prefix(43))…" : text }

    /// What was marked, said the way someone sees it on the screen.
    public static func target(_ element: ElementAnchor?, _ place: MarkPlace?) -> String {
        guard let place else { return "General note" }
        switch place.mode {
        case .page: return "Whole page"
        case .area: return place.covers.first.map { "Area with “\(shorten($0))”" } ?? "Area of the screen"
        case .element:
            let label = roles[element?.role ?? ""]
            let text = [element?.name, element?.text].compactMap { $0 }.first { !$0.isEmpty }
            return text.map { "\(label.map { "\($0) " } ?? "")“\(shorten($0))”" } ?? label ?? "Element"
        }
    }

    public static func marks(_ count: Int) -> String { count == 0 ? "No marks" : "\(count) \(count == 1 ? "mark" : "marks")" }

    /// The day something happened, the short way.
    public static func day(_ text: String?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let text, let date = [true, false].lazy.compactMap({ hasFraction in
            try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: hasFraction))
        }).first else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days == 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? style : style.year())
    }

    public static func scope(_ scope: MarkScope) -> String {
        switch scope {
        case .here: "Only here"
        case .general: "The whole product"
        case let .component(name, matches): "Everywhere \(name) is used\(matches > 1 ? " (\(matches) here)" : "")"
        }
    }
}

/// One thing said about a mark or a case.
public struct Said: Equatable, Sendable {
    public var isAgent: Bool
    public var name, text: String
    public var when: String?

    public init(_ message: MarkMessage) {
        (isAgent, text, when) = (message.author == "agent", message.text, message.createdAt)
        name = isAgent ? "Agent" : message.createdBy ?? "You"
    }

    init(_ resolution: Resolution) { (isAgent, name, text, when) = (true, "What was done", resolution.summary, resolution.resolvedAt) }
}

extension Mark {
    /// Everything said after its comment, in order: also the earlier attempts.
    public var talk: [Said] {
        let all = messages.map(Said.init) + previousResolutions.map(Said.init) + (resolution.map { [Said($0)] } ?? [])
        // Without a date, the current resolution is still the last word.
        func time(_ index: Int) -> String { all[index].when.map { String($0.prefix(19)) } ?? (resolution != nil && index == all.count - 1 ? "9" : "") }
        return all.indices.sorted { (time($0), $0) < (time($1), $1) }.map { all[$0] }
    }
}
