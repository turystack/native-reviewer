import Foundation
import Testing
@testable import NativeReviewerCore

/// The same screen and the same records the server and the Android side are tested with.
private enum Contract {
    static let folder = URL(filePath: #filePath).appending(path: "../../../../../contract").standardizedFileURL

    static func data(_ name: String) throws -> Data { try Data(contentsOf: folder.appending(path: name)) }

    struct Node: Decodable {
        var children: [Node]?
        var frame: [Double]
        var name, role, tag, test_id, text: String?

        var node: ScreenNode {
            ScreenNode(
                frame: MarkRect(frame), tag: tag ?? "View", role: role ?? "", name: name ?? "", text: text ?? "", testId: test_id ?? "",
                children: (children ?? []).map(\.node)
            )
        }
    }

    struct Component: Decodable { var frame: [Double]; var name: String }
    struct Screen: Decodable { var components: [Component]; var root: Node }

    static func orders() throws -> ReviewScreen {
        let screen = try JSONDecoder().decode(Screen.self, from: data("orders-screen.json"))
        let components = screen.components.map { ScreenComponent(name: $0.name, frame: MarkRect($0.frame)) }
        return ReviewScreen(
            app: "member", path: ScreenPath.of(components),
            screen: MarkScreen(width: 400, height: 800, pixelRatio: 3, locale: "pt-BR", isDark: false),
            tree: ScreenTree(root: screen.root.node, components: components)
        )
    }
}

private extension MarkRect {
    init(_ values: [Double]) { self.init(x: values[0], y: values[1], width: values[2], height: values[3]) }
}

private func same(_ mark: NewMark, _ name: String) throws -> Bool {
    let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(mark)) as? NSDictionary
    return try sent == JSONSerialization.jsonObject(with: Contract.data(name)) as? NSDictionary
}

private let secondPay = MarkPoint(x: 310, y: 272)

@Test func writesTheMarkOfAnElementAsTheContractHasIt() throws {
    let screen = try Contract.orders()
    let target = try #require(screen.tree.target(at: secondPay))
    var mark = screen.mark(element: target, at: secondPay)
    mark.comment = "Use the same green as the other badges"
    mark.scope = try #require(screen.scopes(of: mark).last)
    #expect(try same(mark, "element-mark.json"))
}

@Test func writesANoteAsTheContractHasIt() throws {
    var note = try Contract.orders().note()
    note.comment = "Dates always with the weekday"
    #expect(try same(note, "note.json"))
}

@Test func readsWhatTheServerAnswers() throws {
    let decoder = JSONDecoder()
    let rounds = try decoder.decode(ReviewState.self, from: Contract.data("answers/rounds.json"))
    let page = try decoder.decode(PageState.self, from: Contract.data("answers/page.json"))
    let cases = try decoder.decode(CasesState.self, from: Contract.data("answers/cases.json"))
    #expect(rounds.rounds[0].marks.map(\.number) == [1, 2])
    #expect(rounds.rounds[0].marks[0].resolution?.screens[0].screenshot == "20261227-140211-a07c-after.png")
    #expect(page.waitingCases == 1 && page.open == 1 && page.check == 1)
    #expect(cases.files[0].cases.filter(\.onScreen).map(\.id) == ["pay-twice", "empty"])
}

@Test func findsTheSameRowAgainAndNotAnother() throws {
    let tree = try Contract.orders().tree
    let page = try JSONDecoder().decode(PageState.self, from: Contract.data("answers/page.json"))
    var anchor = try #require(page.entries[0].mark.element)
    let found = try #require(tree.locate(anchor))
    #expect(tree.nodes[found].node.frame.y == 260)
    anchor.nearOnlyHere = ["Order 9"]
    anchor.near = ["Order 9", "Open"]
    #expect(tree.locate(anchor) == nil)
}

@Test func goesToTheOneAroundAndBack() throws {
    let tree = try Contract.orders().tree
    let button = try #require(tree.target(at: secondPay))
    let row = try #require(tree.larger(than: button))
    #expect(tree.nodes[row].node.role == "listitem")
    #expect(tree.smaller(than: row, at: secondPay) == button)
}

@Test func marksAnAreaByWhatItCovers() throws {
    let mark = try Contract.orders().mark(area: MarkRect(x: 10, y: 250, width: 200, height: 70))
    #expect(mark.mark?.covers == ["Order 2", "Open"])
    #expect(mark.element?.role == "listitem")
    #expect(mark.components == ["OrderCard", "OrdersPage"])
}

@Test func onlyWhatIsOnTopTakesTheFinger() {
    let screen = MarkRect(x: 0, y: 0, width: 400, height: 800)
    let behind = ScreenNode(frame: MarkRect(x: 0, y: 500, width: 50, height: 50), role: "button", name: "Behind")
    let title = ScreenNode(frame: MarkRect(x: 0, y: 420, width: 400, height: 40), tag: "Text", role: "heading", name: "Refund", text: "Refund")
    let dialog = ScreenNode(frame: MarkRect(x: 0, y: 400, width: 400, height: 400), isDialog: true, children: [title])
    let tree = ScreenTree(root: ScreenNode(frame: screen, children: [behind, dialog]), components: [])
    let target = tree.target(at: MarkPoint(x: 10, y: 510))
    #expect(target.map { tree.nodes[$0].node.isDialog } == true)
    #expect(target.map { tree.describe($0).insideDialog } == "Refund")
    #expect(tree.title == "Refund")
}

@Test(arguments: [("SeaSessionRequestPage", "/sea-session-request"), ("HomePage", "/home"), ("Page", nil), ("OrderCard", nil)])
func readsTheAddressFromTheNameOfTheScreen(name: String, path: String?) { #expect(ScreenPath.of(component: name) == path) }

@Test(arguments: [(["HomePage", "TuryPage"], "/home"), (["HomePage", "TuryPage", "OrdersPage", "TuryPage", "OrderCard"], "/orders"), (["DetailPage", "TuryPage", "PageScreen"], "/detail"), (["TuryPage"], "/")])
func theAddressIsTheOneOfTheScreenOnTop(names: [String], path: String) {
    #expect(ScreenPath.of(names.map { ScreenComponent(name: $0, frame: MarkRect(x: 0, y: 0, width: 400, height: 800)) }) == path)
}

@Test func whatIsOnTopGoesFirst() {
    let whole = MarkRect(x: 0, y: 0, width: 400, height: 800)
    let tree = ScreenTree(root: ScreenNode(frame: whole), components: [
        ScreenComponent(name: "HomePage", frame: whole), ScreenComponent(name: "OrderCard", frame: MarkRect(x: 0, y: 500, width: 400, height: 100)),
        ScreenComponent(name: "FilterSheet", frame: MarkRect(x: 0, y: 400, width: 400, height: 400), layer: 1),
        ScreenComponent(name: "FilterChip", frame: MarkRect(x: 10, y: 510, width: 80, height: 30), layer: 1),
    ])
    #expect(tree.components(around: MarkRect(x: 20, y: 515, width: 20, height: 10)) == ["FilterChip", "FilterSheet", "OrderCard", "HomePage"])
}

@Test func saysTheDayTheShortWay() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-12-29T15:00:00Z", strategy: .iso8601)
    let days = ["2026-12-29T14:02:11.000Z", "2026-12-28T23:59:00Z", "2026-12-23T10:00:00Z", "2025-12-29T10:00:00Z", "soon", nil].map { ReviewWords.day($0, now: now, calendar: calendar) }
    #expect(days == ["Today", "Yesterday", "Dec 23", "Dec 29, 2025", "", ""])
}

@Test func tellsAConversationInOrder() throws {
    var mark = try JSONDecoder().decode(ReviewState.self, from: Contract.data("answers/rounds.json")).rounds[0].marks[0]
    #expect(mark.talk.map(\.name) == ["Agent", "Someone", "What was done"])
    mark.resolution?.resolvedAt = nil
    #expect(mark.talk.last?.name == "What was done")
}
