#if DEBUG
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
        var held = HeldViews.Part()
        var isScroll = false
        /// The row a cell of a list draws.
        var isRow = false
    }

    /// Where a node is on the screen.
    private struct Place {
        var frame: CGRect
        /// From where the places inside it count.
        var start: CGPoint
        /// The place of the app's view around it.
        var named: CGRect?
        /// The part of the screen what is inside it can be seen in.
        var window: MarkRect?
    }

    /// What scrolls inside a hosting view. SwiftUI counts the places in it from the start of what scrolls, wherever that is by now.
    public struct Scroll {
        var content: CGSize
        var frame: CGRect
        var start: CGPoint
        var window: CGRect

        /// - Parameters:
        ///   - content: The size of all that scrolls.
        ///   - frame: What is seen of it, on the screen.
        ///   - start: Where what scrolls begins, on the screen. It may be out of it.
        ///   - window: The part of the frame with no bar over it.
        public init(content: CGSize, frame: CGRect, start: CGPoint, window: CGRect) {
            (self.content, self.frame, self.start, self.window) = (content, frame, start, window)
        }

        /// How far this is from what the tree says of one.
        fileprivate func distance(to place: CGRect, of size: CGSize?) -> CGFloat {
            let apart = abs(frame.minX - place.minX) + abs(frame.minY - place.minY)
            return apart + (size.map { abs(content.width - $0.width) + abs(content.height - $0.height) } ?? 0)
        }
    }

    /// - Parameters:
    ///   - host: Where the hosting view of this tree is on the screen.
    ///   - window: The part of the screen it can be seen in, when it scrolls.
    ///   - scrolls: What scrolls in it, without what does in another hosting view inside it.
    public static func components(in tree: [_ViewDebug.Data], host: MarkRect, window: MarkRect? = nil, scrolls: [Scroll] = []) -> [ScreenComponent] {
        var nodes = flat(tree)
        // A view that is only its body has the place of what it draws: the first one inside it that has a place. What scrolls has places of its own.
        var inside = [CGRect?](repeating: nil, count: nodes.count)
        for index in nodes.indices.reversed() where !nodes[index].isScroll {
            nodes[index].frame = nodes[index].frame ?? inside[index]
            if let parent = nodes[index].parent, let frame = nodes[index].frame { inside[parent] = frame }
        }

        nameWhatIsHeld(in: &nodes)

        let whole = CGRect(x: host.x, y: host.y, width: host.width, height: host.height)
        // A cell is all of its row, with the space around what is in it.
        let isCell = nodes.contains { $0.type.map { type in
            TypeName(type)?.name == "ModifiedContent" && TypeName(TypeName.arguments(of: type, count: 2)[1])?.name == "CollectionViewCellModifier"
        } ?? false }
        var left = scrolls
        var places: [Place] = []
        var found: [ScreenComponent] = []
        for index in nodes.indices {
            let node = nodes[index]
            let around = node.parent.map { places[$0] } ?? Place(frame: whole, start: whole.origin, window: window)
            var place = around
            if let frame = node.frame, !node.isScroll { place.frame = frame.offsetBy(dx: around.start.x, dy: around.start.y) }
            if node.isScroll {
                let nearest = left.indices.min { left[$0].distance(to: place.frame, of: inside[index]?.size) < left[$1].distance(to: place.frame, of: inside[index]?.size) }
                let scroll = nearest.map { left.remove(at: $0) }
                place.start = scroll?.start ?? place.frame.origin
                place.frame = scroll?.frame ?? place.frame
                if let part = scroll.map({ MarkRect($0.window) }) { place.window = place.window.map(part.intersection) ?? part }
            }

            // What only reaches for UIKit has the place of the view it is for, and is not what anyone sees.
            var names = node.held.names
            if node.held.isPlatform, names.count > 1 || around.named == place.frame { names.removeLast() }
            if let type = node.type, let name = ownName(type) {
                let isModifier = node.parent.flatMap { nodes[$0].type }.map { Self.isModifier(type, of: $0) } ?? false
                let isHelper = Self.isPlatformView(type) && around.named == place.frame
                if !isModifier, !isHelper { names.append(name) }
            }
            if !names.isEmpty, place.frame.width > 0, place.frame.height > 0 {
                let frame = MarkRect(node.isRow && isCell ? whole : place.frame)
                // What scrolls is itself seen in what is around it.
                found += names.map { ScreenComponent(name: $0, frame: frame, window: around.window) }
                place.named = place.frame
            }
            places.append(place)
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
                    let name = node.type.flatMap(TypeName.init)?.name
                    (node.isScroll, node.isRow) = (name == "SystemScrollView", name == "_ViewList_View")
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
            if nodes[holder].isRow {
                nodes[holder].held = HeldViews.row(of: value)
                continue
            }
            guard let held = children[holder] else {
                // Before iOS 26 the tree ends there: the one that is held has the place of what holds it.
                let parts = HeldViews.parts(of: value)
                if parts.count == 1 { nodes[holder].held = parts[0] }
                continue
            }
            let isStack = TypeName(type)?.name == "Tree"
            guard isStack || held.allSatisfy({ nodes[$0].type.map(isPlaceholder) ?? false }) else { continue }
            let layout = isStack ? Mirror(reflecting: value).descendant("root").flatMap { TypeName(Swift.type(of: $0))?.name } : nil
            for (child, part) in match(HeldViews.parts(of: value), with: held, of: nodes, in: layout) {
                // One that could not be another has its name already.
                if let type = nodes[child].type, let own = ownName(type), own == part.names.first { continue }
                nodes[child].held = part
            }
        }
    }

    /// Which part each child is. SwiftUI has those that may change first and in an order of its own, so a stack goes by where they are.
    private static func match(_ parts: [HeldViews.Part], with children: [Int], of nodes: [Node], in layout: String?) -> [(Int, HeldViews.Part)] {
        guard let first = parts.first else { return [] }
        // Only one, or the rows of a lazy stack, of which only those on the screen are there.
        if parts.allSatisfy({ $0.names == first.names }) { return children.map { ($0, first) } }

        // Of one that may be many, or none, there are as many as the others leave.
        let unknown = parts.count { $0.count == nil }
        let left = children.count - parts.reduce(0) { $0 + ($1.count ?? 0) }
        guard unknown == 0 ? left == 0 : unknown == 1 && left >= 0 else { return [] }
        let each = parts.flatMap { Array(repeating: $0, count: $0.count ?? left) }

        let place: ((CGRect) -> CGFloat)? = switch layout {
        case "_VStackLayout": { $0.minY }
        case "_HStackLayout": { $0.minX }
        default: nil
        }
        if let place {
            let places = children.compactMap { child in nodes[child].frame.map { (child, place($0)) } }
            guard places.count == children.count else { return [] }
            return zip(places.sorted { $0.1 < $1.1 }, each).map { ($0.0, $1) }
        }
        // One over another: those that never change are in order, and of the rest only one alone can be told.
        let still = children.filter { !(nodes[$0].type.map(isPlaceholder) ?? false) }
        let stillParts = parts.filter { !$0.isDynamic }.flatMap { Array(repeating: $0, count: $0.count ?? 0) }
        guard still.count == stillParts.count else { return [] }
        let dynamic = parts.filter(\.isDynamic)
        let changing = dynamic.count == 1 ? children.filter { !still.contains($0) }.map { ($0, dynamic[0]) } : []
        return zip(still, stillParts).map { ($0, $1) } + changing
    }

    private static func isPlaceholder(_ type: Any.Type) -> Bool {
        guard TypeName(type)?.name == "ModifiedContent", let content = TypeName.arguments(of: type, count: 2).first else { return false }
        return TypeName(content)?.name == "PlaceholderContentView"
    }

    /// The name of a type of the app; what comes from the system has none here.
    static func ownName(_ type: Any.Type) -> String? { TypeName(type).flatMap { system.contains($0.module) ? nil : $0.name } }

    static func isPlatformView(_ type: Any.Type) -> Bool {
        #if canImport(UIKit)
        type is any UIViewRepresentable.Type || type is any UIViewControllerRepresentable.Type
        #else
        type is any NSViewRepresentable.Type || type is any NSViewControllerRepresentable.Type
        #endif
    }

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

extension MarkRect {
    public init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
}
#endif
