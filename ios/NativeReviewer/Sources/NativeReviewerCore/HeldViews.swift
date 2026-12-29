#if DEBUG
import SwiftUI

/// The views a view holds, by its value: the ones of a stack, the one of an `AnyView`, the side an `if` took. No `body` is ever run, only its type is
/// read.
enum HeldViews {
    struct Part: Equatable {
        /// From the outside in: `OrdersPage`, and the `TuryPage` it is.
        var names: [String] = []
        /// How many are drawn of it. None when only drawing it tells.
        var count: Int? = 1
        /// Where there could be another in its place.
        var isDynamic = false
        /// The last name is of what only reaches for UIKit.
        var isPlatform = false

        static let unknown = Part(count: nil, isDynamic: true)
    }

    /// In the order they are written.
    static func parts(of value: Any, depth: Int = 0) -> [Part] {
        guard depth < 60 else { return [.unknown] }
        let mirror = Mirror(reflecting: value)
        let type = type(of: value)
        if TypeName.isTuple(type) { return mirror.children.flatMap { parts(of: $0.value, depth: depth + 1) } }
        guard let name = TypeName(type) else { return [Part()] }
        if ViewNames.ownName(type) != nil { return [part(of: type)] }

        func inside(_ value: Any?) -> [Part] { value.map { parts(of: $0, depth: depth + 1) } ?? [.unknown] }
        func dynamic(_ parts: [Part]) -> [Part] {
            parts.map { part in
                var part = part
                part.isDynamic = true
                return part
            }
        }

        switch name.name {
        case "Optional": return dynamic(mirror.children.first.map { inside($0.value) } ?? [])
        case "EmptyView": return []
        case "TupleView": return inside(mirror.descendant("value"))
        case "Group", "ModifiedContent", "_UnaryViewAdaptor", "Tree": return inside(mirror.descendant("content"))
        case "AnyView": return dynamic(inside(mirror.descendant("storage", "view")))
        case "NavigationStack": return inside(mirror.descendant("root"))
        case "_ConditionalContent": return dynamic(inside(mirror.descendant("storage", "trueContent") ?? mirror.descendant("storage", "falseContent")))
        case "ForEach":
            var row = part(of: TypeName.arguments(of: type, count: 3)[2])
            let rows = (mirror.descendant("data") as? any Collection)?.count
            row.count = row.count.flatMap { count in rows.map { $0 * count } }
            return dynamic([row])
        // One stack inside another is a view with no name, and holds its own.
        default: return [Part()]
        }
    }

    /// By the type alone, for what is only made when it is drawn.
    static func part(of type: Any.Type, depth: Int = 0) -> Part {
        guard depth < 60 else { return .unknown }
        func inside(_ index: Int, of count: Int) -> Part { part(of: TypeName.arguments(of: type, count: count)[index], depth: depth + 1) }

        if let name = ViewNames.ownName(type) {
            if ViewNames.isPlatformView(type) { return Part(names: [name], isPlatform: true) }
            guard let view = type as? any View.Type else { return Part(names: [name]) }
            var part = part(of: body(of: view), depth: depth + 1)
            part.names.insert(name, at: 0)
            return part
        }
        switch TypeName(type)?.name {
        case "ModifiedContent": return inside(0, of: 2)
        case "Group": return inside(0, of: 1)
        case "EmptyView": return Part(count: 0)
        case "AnyView", "Optional", "ForEach": return .unknown
        case "_ConditionalContent":
            let (one, other) = (inside(0, of: 2), inside(1, of: 2))
            let isSame = one.names == other.names
            return Part(names: isSame ? one.names : [], count: one.count == other.count ? one.count : nil, isDynamic: true, isPlatform: isSame && one.isPlatform)
        case "TupleView":
            let tuple = TypeName.arguments(of: type, count: 1)[0]
            guard TypeName.isTuple(tuple) else { return inside(0, of: 1) }
            let parts = TypeName.elements(of: tuple).map { part(of: $0, depth: depth + 1) }
            let count = parts.reduce(Int?(0)) { sum, part in sum.flatMap { sum in part.count.map { sum + $0 } } }
            return Part(count: count, isDynamic: parts.contains(where: \.isDynamic))
        default: return Part()
        }
    }

    /// The row of a list that a `_ViewList_View` draws, when it comes from a `ForEach`: SwiftUI has the type of any other nowhere.
    static func row(of value: Any) -> Part {
        guard let sources = Mirror(reflecting: value).descendant("elements", "subgraphs", "subgraphs") else { return Part() }
        // One for each `ForEach` it is in. The outer one only knows that there is another inside it.
        return Mirror(reflecting: sources).children.lazy
            .compactMap { Mirror(reflecting: $0.value).descendant("state", "some", "view", "some") }
            .filter { TypeName(type(of: $0))?.name == "ForEach" }
            .map { part(of: TypeName.arguments(of: type(of: $0), count: 3)[2]) }
            .first { !$0.names.isEmpty } ?? Part()
    }

    private static func body<Content: View>(of type: Content.Type) -> Any.Type { Content.Body.self }
}
#endif
