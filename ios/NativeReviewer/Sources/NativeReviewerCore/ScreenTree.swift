import Foundation

/// Something a person sees on the screen, as the accessibility tree tells it.
public struct ScreenNode: Sendable {
    public var children: [ScreenNode]
    public var frame: MarkRect
    public var isDialog: Bool
    public var name, role, tag, testId, text: String

    public init(
        frame: MarkRect, tag: String = "View", role: String = "", name: String = "", text: String = "", testId: String = "", isDialog: Bool = false,
        children: [ScreenNode] = []
    ) {
        (self.frame, self.tag, self.role, self.name, self.text, self.testId) = (frame, tag, role, name, text, testId)
        (self.isDialog, self.children) = (isDialog, children)
    }
}

/// A view of the app's own code, with where it is. A dialog's are in a layer over the ones of what is behind it.
public struct ScreenComponent: Equatable, Sendable {
    public var frame: MarkRect
    public var layer: Int
    public var name: String
    /// The part of the screen it can be seen in, when it scrolls: the rest of it is under a header, or out.
    public var window: MarkRect?
    public init(name: String, frame: MarkRect, layer: Int = 0, window: MarkRect? = nil) {
        (self.name, self.frame, self.layer, self.window) = (name, frame, layer, window)
    }

    public func isSeen(in place: MarkRect) -> Bool { frame.intersects(place) && window.map { $0.intersects(place) && $0.intersects(frame) } ?? true }
}

/// The screen at one moment, flat: a node is its place in `nodes`, and a parent always comes before its children.
public struct ScreenTree: Sendable {
    public struct Entry: Sendable {
        public var children: [Int] = []
        public var node: ScreenNode
        public var parent: Int?
    }

    public private(set) var nodes: [Entry] = []
    public let components: [ScreenComponent]

    static let controls: Set = ["button", "checkbox", "combobox", "link", "radio", "searchbox", "slider", "switch", "tab", "textbox"]
    static let textLimit = 160
    static let nearLimit = 8

    public init(root: ScreenNode, components: [ScreenComponent]) {
        self.components = components
        append(root, parent: nil)
    }

    private mutating func append(_ node: ScreenNode, parent: Int?) {
        let index = nodes.count
        var bare = node
        bare.children = []
        nodes.append(Entry(node: bare, parent: parent))
        if let parent { nodes[parent].children.append(index) }
        for child in node.children { append(child, parent: index) }
    }

    // MARK: Reading

    private func ancestors(of index: Int) -> [Int] {
        var found: [Int] = []
        var current = nodes[index].parent
        while let parent = current {
            found.append(parent)
            current = nodes[parent].parent
        }
        return found
    }

    private func descendants(of index: Int) -> [Int] { nodes[index].children.flatMap { [$0] + descendants(of: $0) } }

    static func clean(_ text: String) -> String {
        let compact = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return compact.count > textLimit ? "\(compact.prefix(textLimit - 1))…" : compact
    }

    /// The texts inside a node, in the order they appear.
    private func texts(in index: Int, except skipped: Int? = nil) -> [String] {
        if index == skipped { return [] }
        let own = Self.clean(nodes[index].node.text)
        let inside = nodes[index].children.flatMap { texts(in: $0, except: skipped) }
        // A node that already says what is inside it says it once.
        return own.isEmpty ? inside : [own] + inside.filter { !own.contains($0) }
    }

    public func text(of index: Int) -> String { Self.clean(texts(in: index).joined(separator: " ")) }

    private func dialog(of index: Int) -> Int? { ([index] + ancestors(of: index)).first { nodes[$0].node.isDialog } }

    private func dialogName(of index: Int) -> String? {
        dialog(of: index).map { dialog in
            let own = nodes[dialog].node.name
            return own.isEmpty ? descendants(of: dialog).first { nodes[$0].node.role == "heading" }.map(text(of:)) ?? "" : own
        }
    }

    /// The name of the first heading on top of everything, which is what the person calls the screen.
    public var title: String {
        let top = nodes.lastIndex { $0.node.isDialog }
        let inside = top.map(descendants(of:)) ?? Array(nodes.indices)
        return inside.first { nodes[$0].node.role == "heading" }.map(text(of:)) ?? ""
    }

    // MARK: Pointing

    private func isMeaningful(_ index: Int) -> Bool {
        let node = nodes[index].node
        return !node.name.isEmpty || !node.text.isEmpty || !node.testId.isEmpty || !node.role.isEmpty
    }

    /// Only what is on top takes the finger: with a dialog open, what is behind it does not count.
    private var reachable: [Int] {
        nodes.lastIndex { $0.node.isDialog }.map { [$0] + descendants(of: $0) } ?? Array(nodes.indices)
    }

    private func smallest(_ candidates: [Int]) -> Int? {
        // On a tie the later one, which is drawn on top.
        candidates.enumerated().min { left, right in
            let (one, other) = (nodes[left.element].node.frame.area, nodes[right.element].node.frame.area)
            return one == other ? left.offset > right.offset : one < other
        }?.element
    }

    /// What the person meant to point at: an icon becomes the button around it.
    public func target(at point: MarkPoint) -> Int? {
        let hit = reachable.filter { nodes[$0].node.frame.contains(point) }
        guard let found = smallest(hit.filter(isMeaningful)) ?? smallest(hit) else { return nil }
        return ([found] + ancestors(of: found)).first { Self.controls.contains(nodes[$0].node.role) } ?? found
    }

    /// The next one around it that is not the same place again.
    public func larger(than index: Int) -> Int? {
        let frame = nodes[index].node.frame
        return ancestors(of: index).first { nodes[$0].node.frame.area > frame.area + 1 }
    }

    /// The one inside it under the point, on the way back down.
    public func smaller(than index: Int, at point: MarkPoint) -> Int? {
        let frame = nodes[index].node.frame
        let inside = descendants(of: index).filter { nodes[$0].node.frame.area < frame.area - 1 && nodes[$0].node.frame.area > 0 }
        let under = inside.filter { nodes[$0].node.frame.contains(point) }
        return (under.isEmpty ? inside : under).max { nodes[$0].node.frame.area < nodes[$1].node.frame.area }
    }

    func container(of area: MarkRect) -> Int { smallest(reachable.filter { nodes[$0].node.frame.contains(area) }) ?? 0 }

    // MARK: Describing

    private func isUnique(testId: String) -> Bool { nodes.count { $0.node.testId == testId } == 1 }

    func selector(of index: Int) -> String {
        var steps: [String] = []
        for current in [index] + ancestors(of: index) {
            let node = nodes[current].node
            if !node.testId.isEmpty, isUnique(testId: node.testId) {
                steps.insert("[testId=\"\(node.testId)\"]", at: 0)
                break
            }
            let alike = nodes[current].parent.map { nodes[$0].children.filter { nodes[$0].node.tag == node.tag } } ?? []
            let position = alike.firstIndex(of: current).map { $0 + 1 } ?? 1
            steps.insert(alike.count > 1 ? "\(node.tag):nth-of-type(\(position))" : node.tag, at: 0)
        }
        return String(steps.joined(separator: " > ").prefix(2000))
    }

    /// What is written around it. In a row, the row's own texts: they are what tells one "Pay" from another.
    private func neighborhood(of index: Int) -> (isRepeated: Bool, near: [String], onlyHere: [String]) {
        func around(_ parent: Int) -> [String] {
            var seen = Set<String>()
            return texts(in: parent, except: index).filter { seen.insert($0).inserted }
        }
        if let item = ancestors(of: index).first(where: { nodes[$0].node.role == "listitem" }) {
            let near = around(item)
            if !near.isEmpty {
                let siblings = nodes[item].parent.map { nodes[$0].children.filter { $0 != item } } ?? []
                let others = Set(siblings.flatMap { texts(in: $0) })
                return (true, Array(near.prefix(Self.nearLimit)), Array(near.filter { !others.contains($0) }.prefix(Self.nearLimit)))
            }
        }
        for parent in ancestors(of: index) {
            let near = around(parent)
            if !near.isEmpty { return (false, Array(near.prefix(Self.nearLimit)), []) }
        }
        return (false, [], [])
    }

    public func describe(_ index: Int) -> ElementAnchor {
        let node = nodes[index].node
        let around = neighborhood(of: index)
        return ElementAnchor(
            inRepeatedItem: around.isRepeated, insideDialog: dialogName(of: index), name: Self.clean(node.name), near: around.near,
            nearOnlyHere: around.onlyHere, role: node.role, selector: selector(of: index), tag: node.tag, text: text(of: index)
        )
    }

    /// The app's views around a place, the ones on top first and from the smallest to the largest.
    public func components(around frame: MarkRect) -> [String] {
        var seen = Set<String>()
        return components.enumerated()
            .filter { $0.element.frame.contains(frame) && $0.element.isSeen(in: frame) }
            // On a tie the later one, which is inside the other.
            .sorted { (-$0.element.layer, $0.element.frame.area, -$0.offset) < (-$1.element.layer, $1.element.frame.area, -$1.offset) }
            .map(\.element.name)
            .filter { seen.insert($0).inserted }
            .prefix(60).map { $0 }
    }

    public func matches(of component: String) -> Int { components.count { $0.name == component } }

    /// The names of what fits inside an area, for whoever reads the record without the screen.
    func covered(by area: MarkRect) -> [String] {
        var seen = Set<String>()
        return reachable
            .filter { nodes[$0].children.isEmpty && area.contains(nodes[$0].node.frame.center) }
            .map { nodes[$0].node.name.isEmpty ? text(of: $0) : Self.clean(nodes[$0].node.name) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .prefix(20).map { $0 }
    }

    // MARK: Finding again

    private func nearness(_ index: Int, _ anchor: ElementAnchor) -> Double {
        let near = Set(neighborhood(of: index).near)
        if anchor.near.isEmpty { return near.isEmpty ? 1 : 0.5 }
        func share(_ texts: [String]) -> Double { Double(texts.count { near.contains($0) }) / Double(texts.count) }
        return anchor.nearOnlyHere.isEmpty ? share(anchor.near) : share(anchor.nearOnlyHere) * 0.9 + share(anchor.near) * 0.1
    }

    /// Where a mark's element is now. In doubt it is nil: pointing at the wrong place is worse than not finding it.
    public func locate(_ anchor: ElementAnchor) -> Int? {
        let alike = nodes.indices.filter {
            nodes[$0].node.tag == anchor.tag && nodes[$0].node.role == anchor.role && dialogName(of: $0) == anchor.insideDialog
        }
        let hasWords = !anchor.name.isEmpty || !anchor.text.isEmpty
        let same = alike.filter { Self.clean(nodes[$0].node.name) == anchor.name && text(of: $0) == anchor.text }
        let candidates = hasWords ? same : alike.filter { selector(of: $0) == anchor.selector }
        let scored = candidates.map { (index: $0, score: nearness($0, anchor)) }
        guard let best = scored.map(\.score).max() else { return nil }
        if candidates.count > 1 || anchor.inRepeatedItem, best < 0.5 { return nil }
        let tied = scored.filter { $0.score == best }.map(\.index)
        return tied.count == 1 ? tied[0] : tied.first { selector(of: $0) == anchor.selector }
    }
}
