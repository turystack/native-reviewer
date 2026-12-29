import Foundation

// The record of react-reviewer (`@turystack/react-reviewer/record`), as the server sends and takes it. What the contract has as null is
// written as null: a missing key is refused.

public struct MarkRect: Codable, Equatable, Sendable {
    public var height, width, x, y: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        (self.x, self.y, self.width, self.height) = (x, y, width, height)
    }

    public var area: Double { width * height }
    public var center: MarkPoint { MarkPoint(x: x + width / 2, y: y + height / 2) }
    public var rounded: MarkRect { MarkRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded()) }

    public func contains(_ point: MarkPoint) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }

    /// With a point of slack: a layout rounds to the pixel.
    public func contains(_ other: MarkRect) -> Bool {
        other.x >= x - 1 && other.y >= y - 1 && other.x + other.width <= x + width + 1 && other.y + other.height <= y + height + 1
    }

    public func intersects(_ other: MarkRect) -> Bool {
        x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height
    }

    public func intersection(_ other: MarkRect) -> MarkRect {
        let (left, top) = (max(x, other.x), max(y, other.y))
        let (right, bottom) = (min(x + width, other.x + other.width), min(y + height, other.y + other.height))
        return MarkRect(x: left, y: top, width: max(right - left, 0), height: max(bottom - top, 0))
    }
}

public struct MarkPoint: Codable, Equatable, Sendable {
    public var x, y: Double
    public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }
}

public enum MarkStatus: String, Codable, Sendable { case open, resolved, approved, reopened }
public enum MarkMode: String, Codable, Sendable { case element, area, page }

public enum MarkScope: Codable, Equatable, Hashable, Sendable {
    case here
    case component(name: String, matches: Int)
    case general

    private enum Key: String, CodingKey { case type, component, matches = "matches_on_page" }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        switch try values.decode(String.self, forKey: .type) {
        case "component": self = .component(name: try values.decode(String.self, forKey: .component), matches: try values.decode(Int.self, forKey: .matches))
        case "general": self = .general
        default: self = .here
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        switch self {
        case .here: try values.encode("here", forKey: .type)
        case .general: try values.encode("general", forKey: .type)
        case let .component(name, matches):
            try values.encode("component", forKey: .type)
            try values.encode(name, forKey: .component)
            try values.encode(matches, forKey: .matches)
        }
    }
}

public struct ElementAnchor: Codable, Equatable, Sendable {
    public var inRepeatedItem: Bool
    public var insideDialog: String?
    public var name: String
    public var near: [String]
    public var nearOnlyHere: [String]
    public var role, selector, tag, text: String

    enum CodingKeys: String, CodingKey {
        case inRepeatedItem = "in_repeated_item", insideDialog = "inside_dialog", name, near, nearOnlyHere = "near_only_here", role, selector, tag, text
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(inRepeatedItem, forKey: .inRepeatedItem)
        try values.encode(insideDialog, forKey: .insideDialog)
        try values.encode(name, forKey: .name)
        try values.encode(near, forKey: .near)
        try values.encode(nearOnlyHere, forKey: .nearOnlyHere)
        try values.encode(role, forKey: .role)
        try values.encode(selector, forKey: .selector)
        try values.encode(tag, forKey: .tag)
        try values.encode(text, forKey: .text)
    }
}

public struct MarkPlace: Codable, Equatable, Sendable {
    public var areaInElement: MarkRect?
    public var clickInElement: MarkPoint?
    public var covers: [String]
    public var inDocument, inViewport: MarkRect
    public var mode: MarkMode

    enum CodingKeys: String, CodingKey {
        case areaInElement = "area_in_element", clickInElement = "click_in_element", covers, inDocument = "in_document", inViewport = "in_viewport", mode
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(areaInElement, forKey: .areaInElement)
        try values.encode(clickInElement, forKey: .clickInElement)
        try values.encode(covers, forKey: .covers)
        try values.encode(inDocument, forKey: .inDocument)
        try values.encode(inViewport, forKey: .inViewport)
        try values.encode(mode, forKey: .mode)
    }
}

public struct MarkScreen: Codable, Equatable, Sendable {
    public var height: Double
    public var locale: String
    public var pixelRatio: Double
    public var theme: String
    public var width: Double

    enum CodingKeys: String, CodingKey { case height, locale, pixelRatio = "pixel_ratio", theme, width }

    public init(width: Double, height: Double, pixelRatio: Double, locale: String, isDark: Bool) {
        (self.width, self.height, self.pixelRatio, self.locale, theme) = (width, height, pixelRatio, locale, isDark ? "dark" : "light")
    }
}

/// A frozen screen has no scroll to go back to: the contract has it, and it is always empty here.
public struct MarkScroll: Codable, Equatable, Sendable {
    public var containers: [String] = []
    public var window = MarkPoint(x: 0, y: 0)
}

public struct NewMark: Encodable, Equatable, Sendable {
    public var app, comment: String
    public var componentFiles: [String: String]
    public var components: [String]
    public var element: ElementAnchor?
    public var mark: MarkPlace?
    public var pageTitle: String
    public var scope: MarkScope
    public var screen: MarkScreen
    public var scroll = MarkScroll()
    public var url: String

    enum CodingKeys: String, CodingKey {
        case app, comment, componentFiles = "component_files", components, element, mark, pageTitle = "page_title", scope, screen, scroll, url
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(app, forKey: .app)
        try values.encode(comment, forKey: .comment)
        try values.encode(componentFiles, forKey: .componentFiles)
        try values.encode(components, forKey: .components)
        try values.encode(element, forKey: .element)
        try values.encode(mark, forKey: .mark)
        try values.encode(pageTitle, forKey: .pageTitle)
        try values.encode(scope, forKey: .scope)
        try values.encode(screen, forKey: .screen)
        try values.encode(scroll, forKey: .scroll)
        try values.encode(url, forKey: .url)
    }
}

public struct Screenshots: Codable, Equatable, Sendable {
    public var crop, screen: String?

    public init(crop: String?, screen: String?) { (self.crop, self.screen) = (crop, screen) }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(crop, forKey: .crop)
        try values.encode(screen, forKey: .screen)
    }
}

public struct MarkMessage: Decodable, Equatable, Sendable {
    public var author: String
    public var createdAt, createdBy: String?
    public var text: String
    enum CodingKeys: String, CodingKey { case author, createdAt = "created_at", createdBy = "created_by", text }
}

public struct Resolution: Decodable, Equatable, Sendable {
    public struct Screen: Decodable, Equatable, Sendable {
        public var screenshot: String
        public var title: String?
    }
    public var resolvedAt: String?
    public var screens: [Screen]
    public var summary: String
    enum CodingKeys: String, CodingKey { case resolvedAt = "resolved_at", screens, summary }
}

public struct Mark: Decodable, Identifiable, Sendable {
    public var id: String
    public var number: Int
    public var status: MarkStatus
    public var app, comment, createdAt: String
    public var createdBy: String?
    public var element: ElementAnchor?
    public var mark: MarkPlace?
    public var messages: [MarkMessage]
    public var pageTitle: String
    public var previousResolutions: [Resolution]
    public var resolution: Resolution?
    public var scope: MarkScope
    public var screenshots: Screenshots
    public var url: String

    enum CodingKeys: String, CodingKey {
        case id, number, status, app, comment, createdAt = "created_at", createdBy = "created_by", element, mark, messages, pageTitle = "page_title"
        case previousResolutions = "previous_resolutions", resolution, scope, screenshots, url
    }
}

public struct ReviewState: Decodable, Sendable {
    public struct Round: Decodable, Identifiable, Sendable {
        public var conflicts, problems: [String]
        public var marks: [Mark]
        public var round: String
        public var id: String { round }
    }
    public var rounds: [Round]
}

public struct PageState: Decodable, Sendable {
    public struct Entry: Decodable, Sendable {
        public struct Pinned: Decodable, Sendable {
            public var element: ElementAnchor?
            public var id: String
            public var mark: MarkPlace?
            public var number: Int
            public var status: MarkStatus
        }
        public var mark: Pinned
        public var round: String
    }
    public var canFinish: Bool
    public var check: Int
    public var conflicts: [String]
    public var entries: [Entry]
    public var open: Int
    /// Cases of this screen still waiting; nil in a project without cases.
    public var waitingCases: Int?

    enum CodingKeys: String, CodingKey { case canFinish = "can_finish", check, conflicts, entries, open, waitingCases = "waiting_cases" }
}

public struct ReviewCase: Decodable, Identifiable, Sendable {
    public struct Answered: Decodable, Sendable {
        public var answeredAt: String
        public var answeredBy: String?
        enum CodingKeys: String, CodingKey { case answeredAt = "answered_at", answeredBy = "answered_by" }
    }
    public var id, given, group, kind, path, status, then: String
    public var lastAnswer: Answered?
    public var messages: [MarkMessage]
    public var onScreen: Bool
    enum CodingKeys: String, CodingKey { case id, given, group, kind, path, status, then, lastAnswer = "last_answer", messages, onScreen = "on_screen" }

    public var isWaiting: Bool { kind == "decision" && status == "pending" }
}

public struct CasesState: Decodable, Sendable {
    public struct File: Decodable, Identifiable, Sendable {
        public var app: String?
        public var cases: [ReviewCase]
        public var conflict: Bool
        public var feature, file: String
        public var problems: [String]
        public var id: String { file }
    }
    public var files: [File]
}

/// What a person does to a mark that is already there.
public enum MarkChange: Encodable, Sendable {
    case approve
    case edit(comment: String, scope: MarkScope)
    case reopen(comment: String)
    case reply(comment: String)

    private enum Key: String, CodingKey { case action, comment, scope }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        switch self {
        case .approve: try values.encode("approve", forKey: .action)
        case let .edit(comment, scope):
            try values.encode("edit", forKey: .action)
            try values.encode(comment, forKey: .comment)
            try values.encode(scope, forKey: .scope)
        case let .reopen(comment):
            try values.encode("reopen", forKey: .action)
            try values.encode(comment, forKey: .comment)
        case let .reply(comment):
            try values.encode("reply", forKey: .action)
            try values.encode(comment, forKey: .comment)
        }
    }
}

/// The answer to a case, with the text the person had on the screen: another one is not what they answered.
public struct CaseAnswer: Encodable, Sendable {
    public var answer: String
    public var comment: String?
    public var given, then: String

    public static func right(_ entry: ReviewCase) -> CaseAnswer { CaseAnswer(answer: "right", given: entry.given, then: entry.then) }
    public static func wrong(_ entry: ReviewCase, comment: String) -> CaseAnswer {
        CaseAnswer(answer: "wrong", comment: comment, given: entry.given, then: entry.then)
    }
}
