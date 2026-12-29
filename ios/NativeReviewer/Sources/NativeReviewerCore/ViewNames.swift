import SwiftUI

/// The app's own views, by the names in the code, out of SwiftUI's debug tree.
///
/// The tree is read as it is in memory. As JSON, which is how SwiftUI gives it out, a real screen takes many seconds: each type is written with
/// all the types inside it. A screen has thousands of nodes, hundreds deep, so nothing here calls itself.
public enum ViewNames {
    private static let system: Set = ["SwiftUI", "SwiftUICore", "Swift", "UIKit", "UIKitCore", "Foundation", "CoreGraphics", "Combine", "MapKit", "NativeReviewer"]

    private struct Node {
        var type: Any.Type?
        var value: Any?
        var parent: Int?
        var frame: CGRect?
        /// What the view that holds this one says it is, where SwiftUI does not.
        var names: [String] = []
    }

    /// - Parameter host: Where the hosting view of this tree is on the screen.
    public static func components(in tree: [_ViewDebug.Data], host: MarkRect) -> [ScreenComponent] {
        var nodes = flat(tree)
        // A view that is only its body has the place of what it draws: the first one inside it that has a place.
        var inside = [CGRect?](repeating: nil, count: nodes.count)
        for index in nodes.indices.reversed() {
            nodes[index].frame = nodes[index].frame ?? inside[index]
            if let parent = nodes[index].parent, let frame = nodes[index].frame { inside[parent] = frame }
        }

        nameWhatIsHeld(in: &nodes)

        var found: [ScreenComponent] = []
        for index in nodes.indices {
            let parent = nodes[index].parent.map { nodes[$0] }
            let frame = nodes[index].frame ?? parent?.frame ?? CGRect(x: 0, y: 0, width: host.width, height: host.height)
            nodes[index].frame = frame
            var names = nodes[index].names
            if let type = nodes[index].type, let name = ownName(type), !(parent?.type.map { isModifier(type, of: $0) } ?? false) { names.append(name) }
            let place = MarkRect(x: frame.minX + host.x, y: frame.minY + host.y, width: frame.width, height: frame.height)
            found += names.map { ScreenComponent(name: $0, frame: place) }
        }
        return found
    }

    /// Every node, a parent before its children and these in their order.
    private static func flat(_ tree: [_ViewDebug.Data]) -> [Node] {
        var nodes: [Node] = []
        var waiting: [(data: _ViewDebug.Data, parent: Int?)] = tree.reversed().map { ($0, nil) }
        while let (data, parent) = waiting.popLast() {
            var node = Node(parent: parent)
            var children: [_ViewDebug.Data] = []
            for part in Mirror(reflecting: data).children {
                if let properties = part.value as? [_ViewDebug.Property: Any] {
                    node.type = properties[.type] as? Any.Type
                    node.value = properties[.value]
                    if let position = properties[.position] as? CGPoint, let size = properties[.size] as? CGSize {
                        node.frame = CGRect(origin: position, size: size)
                    }
                } else if let inside = part.value as? [_ViewDebug.Data] {
                    children = inside
                }
            }
            nodes.append(node)
            waiting += children.reversed().map { ($0, nodes.count - 1) }
        }
        return nodes
    }

    /// SwiftUI leaves a view without its name wherever there could be another one: in an `if`, an `AnyView`, a stack, a `ForEach`. The value of the
    /// view that holds it is there, and says it.
    private static func nameWhatIsHeld(in nodes: inout [Node]) {
        var children: [Int: [Int]] = [:]
        for index in nodes.indices { if let parent = nodes[index].parent { children[parent, default: []].append(index) } }

        for holder in nodes.indices {
            guard let type = nodes[holder].type, ownName(type) == nil, let value = nodes[holder].value else { continue }
            guard let held = children[holder] else {
                // Before iOS 26 the tree ends there: the one that is held has the place of what holds it.
                let parts = HeldViews.parts(of: value)
                if parts.count == 1 { nodes[holder].names = parts[0].names }
                continue
            }
            let isStack = TypeName(type)?.name == "Tree"
            guard isStack || held.allSatisfy({ nodes[$0].type.map(isPlaceholder) ?? false }) else { continue }
            let layout = isStack ? Mirror(reflecting: value).descendant("root").flatMap { TypeName(Swift.type(of: $0))?.name } : nil
            for (child, names) in match(HeldViews.parts(of: value), with: held, of: nodes, in: layout) {
                // One that could not be another has its name already.
                if let type = nodes[child].type, let own = ownName(type), own == names.first { continue }
                nodes[child].names = names
            }
        }
    }

    /// Which part each child is. SwiftUI has those that may change first and in an order of its own, so a stack goes by where they are.
    private static func match(_ parts: [HeldViews.Part], with children: [Int], of nodes: [Node], in layout: String?) -> [(Int, [String])] {
        guard let first = parts.first else { return [] }
        // Only one, or the rows of a lazy stack, of which only those on the screen are there.
        if parts.allSatisfy({ $0.names == first.names }) { return children.map { ($0, first.names) } }

        // Of one that may be many, or none, there are as many as the others leave.
        let unknown = parts.count { $0.count == nil }
        let left = children.count - parts.reduce(0) { $0 + ($1.count ?? 0) }
        guard unknown == 0 ? left == 0 : unknown == 1 && left >= 0 else { return [] }
        let names = parts.flatMap { Array(repeating: $0.names, count: $0.count ?? left) }

        let place: ((CGRect) -> CGFloat)? = switch layout {
        case "_VStackLayout": { $0.minY }
        case "_HStackLayout": { $0.minX }
        default: nil
        }
        if let place {
            let places = children.compactMap { child in nodes[child].frame.map { (child, place($0)) } }
            guard places.count == children.count else { return [] }
            return zip(places.sorted { $0.1 < $1.1 }, names).map { ($0.0, $1) }
        }
        // One over another: those that never change are in order, and of the rest only one alone can be told.
        let still = children.filter { !(nodes[$0].type.map(isPlaceholder) ?? false) }
        let stillNames = parts.filter { !$0.isDynamic }.flatMap { Array(repeating: $0.names, count: $0.count ?? 0) }
        guard still.count == stillNames.count else { return [] }
        let dynamic = parts.filter(\.isDynamic)
        let changing = dynamic.count == 1 ? children.filter { !still.contains($0) }.map { ($0, dynamic[0].names) } : []
        return zip(still, stillNames).map { ($0, $1) } + changing
    }

    private static func isPlaceholder(_ type: Any.Type) -> Bool {
        guard TypeName(type)?.name == "ModifiedContent", let content = TypeName.arguments(of: type, count: 2).first else { return false }
        return TypeName(content)?.name == "PlaceholderContentView"
    }

    /// The name of a type of the app; what comes from the system has none here.
    static func ownName(_ type: Any.Type) -> String? { TypeName(type).flatMap { system.contains($0.module) ? nil : $0.name } }

    private static func isModifier(_ type: Any.Type, of around: Any.Type) -> Bool {
        guard let name = TypeName(around), name.name == "ModifiedContent", system.contains(name.module) else { return false }
        return TypeName.arguments(of: around, count: 2)[1] == type
    }
}

/// `Shop` and `OrderCard` of `Shop.OrderCard<…>`, from the type's description in the program. Swift only gives the whole name out, with all that
/// is inside the `<…>`, and that of a screen is as long as a book. The layout is the one of Swift's stable ABI.
struct TypeName: Equatable {
    var module: String
    var name: String

    init?(_ type: Any.Type) {
        let words = unsafeBitCast(type, to: UnsafePointer<UInt>.self)
        // A struct, an enum or an optional: what a view is.
        guard (0x200 ... 0x202).contains(words[0]), var context = UnsafeRawPointer(bitPattern: words[1]) else { return nil }
        name = Self.name(at: context)
        // Out of the types and the functions it is in, up to the module.
        while context.load(as: UInt32.self) & 0x1F != 0 {
            guard let parent = Self.parent(of: context) else { return nil }
            context = parent
        }
        module = Self.name(at: context)
    }

    /// What is inside the `<…>` of a struct or an enum, when it is all types: it comes after its kind and its description.
    static func arguments(of type: Any.Type, count: Int) -> [Any.Type] {
        let words = unsafeBitCast(type, to: UnsafePointer<UnsafeRawPointer>.self)
        return (0 ..< count).map { unsafeBitCast(words[2 + $0], to: Any.Type.self) }
    }

    static func isTuple(_ type: Any.Type) -> Bool { unsafeBitCast(type, to: UnsafePointer<UInt>.self)[0] == 0x301 }

    /// The types in a `(A, B)`: how many, their labels, and then each with its place in it.
    static func elements(of tuple: Any.Type) -> [Any.Type] {
        let words = unsafeBitCast(tuple, to: UnsafePointer<UInt>.self)
        let types = unsafeBitCast(tuple, to: UnsafePointer<UnsafeRawPointer>.self)
        return (0 ..< Int(words[1])).map { unsafeBitCast(types[3 + $0 * 2], to: Any.Type.self) }
    }

    private static func name(at context: UnsafeRawPointer) -> String {
        let place = context + 8
        return String(cString: (place + Int(place.load(as: Int32.self))).assumingMemoryBound(to: CChar.self))
    }

    private static func parent(of context: UnsafeRawPointer) -> UnsafeRawPointer? {
        let place = context + 4
        let offset = Int(place.load(as: Int32.self))
        guard offset != 0 else { return nil }
        // An odd one is the place of the address, not the address.
        return offset & 1 == 0 ? place + offset : (place + (offset & ~1)).load(as: UnsafeRawPointer?.self)
    }
}
