@testable import NativeReviewerCore
import SwiftUI
import Testing

private struct OrdersPage: View {
    var body: some View {
        VStack(spacing: 0) {
            OrderCard<Int>().frame(width: 200, height: 80).modifier(Marked())
            Shop.Total().frame(width: 200, height: 40)
        }
    }
}

private struct OrderCard<Value>: View { var body: some View { Text("Order").padding() } }
private struct Marked: ViewModifier { func body(content: Content) -> some View { content.background(.red) } }
private enum Shop { struct Total: View { var body: some View { Color.green } } }

private struct Layer<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { content.padding(1).background(.white).overlay { Color.clear } }
}

/// Each `Layer` in another, over and over: the whole name of its type is many times the size of the screen.
private struct DeepPage: View {
    var body: some View { ten { ten { ten { Text("Deep") } } } }
    private func ten(@ViewBuilder _ content: () -> some View) -> some View {
        Layer { Layer { Layer { Layer { Layer { Layer { Layer { Layer { Layer { Layer { content() } } } } } } } } } }
    }
}

private struct Row: View { var number: Int; var body: some View { Text("Row \(number)").frame(height: 20) } }
private struct LazyRow: View { var number: Int; var body: some View { Text("Row \(number)").frame(height: 25) } }
private struct Two: View { var body: some View { Text("1").frame(width: 20); Text("2").frame(width: 30) } }
private struct Title: View { var body: some View { Text("Title").frame(height: 30) } }

/// Every way a view loses its name in the tree.
private struct HeldPage: View {
    var isPaid = true
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title()
            if isPaid { OrderCard<Int>().frame(height: 50) } else { Shop.Total() }
            AnyView(Shop.Total().frame(height: 40))
            Text("No name of its own").frame(height: 10)
            ForEach(0 ..< 3) { Row(number: $0) }
            HStack(spacing: 0) {
                if isPaid { Title().frame(width: 50) }
                Two()
                OrderCard<Int>().frame(width: 100)
            }
            ScrollView { LazyVStack(spacing: 0) { ForEach(0 ..< 200) { LazyRow(number: $0) } } }
        }
        .frame(width: 400, height: 600, alignment: .topLeading)
    }
}

private struct Switcher: View { var isIn = true; var body: some View { if isIn { AnyView(HeldPage()) } else { Title() } } }

/// The names in the tree SwiftUI itself makes of a view, 400 by 600, at 10, 100 of the screen.
@MainActor
private func components(of view: some View) -> (found: [ScreenComponent], time: TimeInterval) {
    setenv("SWIFTUI_VIEW_DEBUG", "25", 1)
    let frame = CGRect(x: 0, y: 0, width: 400, height: 600)
    #if canImport(AppKit)
    let host = NSHostingView(rootView: view)
    host.frame = frame
    let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    #else
    let host = _UIHostingView(rootView: view)
    host.frame = frame
    let window = UIWindow(frame: frame)
    window.addSubview(host)
    window.isHidden = false
    host.layoutIfNeeded()
    #endif
    let start = Date()
    let found = ViewNames.components(in: host._viewDebugData(), host: MarkRect(x: 10, y: 100, width: 400, height: 600))
    return (found, Date().timeIntervalSince(start))
}

@MainActor @Suite(.serialized)
struct ViewNamesTests {
    @Test func namesTheViewsOfTheAppAndTheirPlaces() {
        let found = components(of: OrdersPage()).found
        #expect(found.first?.name == "OrdersPage")
        #expect(Set(found.map(\.name)).isSubset(of: ["OrdersPage", "OrderCard", "Total", "Marked"]))
        for component in found { #expect(component.frame.x >= 10 && component.frame.y >= 100) }
    }

    @Test func namesWhatAConditionTook() {
        #expect(components(of: Switcher()).found.map(\.name).prefix(2) == ["Switcher", "HeldPage"])
    }

    @available(iOS 26, macOS 26, *)
    @Test func namesWhatIsInsideStacksAndConditionsAndLoops() {
        let found = components(of: Switcher()).found
        // From the first title: an iPhone keeps the top of the screen for itself.
        let top = found.filter { $0.name == "Title" }.map(\.frame.y).min() ?? 0
        func places(_ name: String) -> [Double] { found.filter { $0.name == name }.map { $0.frame.y - top }.sorted() }
        #expect(places("Switcher").count == 1)
        #expect(places("HeldPage").count == 1)
        #expect(places("Title").count == 2)
        #expect(places("OrderCard").count == 2)
        #expect(places("Total") == [80])
        #expect(places("Row") == [130, 150, 170])
        #expect(found.filter { $0.name == "Two" }.count == 2)
        #expect((2 ..< 60).contains(places("LazyRow").count))
    }

    @Test func aDeepScreenDoesNotHoldTheApp() {
        let (found, time) = components(of: DeepPage())
        #expect(found.count { $0.name == "Layer" } == 30)
        #expect(time < 0.5)
    }

    @Test func aTypeByItsNameInTheCode() {
        #expect(TypeName(OrderCard<[String: Int]>.self) == TypeName(OrderCard<Int>.self))
        #expect(TypeName(OrderCard<Int>.self)?.name == "OrderCard")
        #expect(TypeName(Shop.Total.self)?.module == "NativeReviewerCoreTests")
        #expect(TypeName(Int.self)?.module == "Swift")
        #expect(TypeName(((Int) -> Void).self) == nil)
    }
}
