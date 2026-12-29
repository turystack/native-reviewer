#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI
import UIKit

/// Reads what is on the screen: what is there from the accessibility tree, the app's own views from SwiftUI's debug tree, and a picture of it.
@MainActor
enum ScreenReader {
    struct Reading {
        var image: UIImage
        var screen: ReviewScreen
    }

    /// SwiftUI keeps the names and the places of its views only when asked before the first one is made: type, position and size.
    static func prepare() { setenv("SWIFTUI_VIEW_DEBUG", "25", 1) }

    static func read(app: String, scene: UIWindowScene, except own: UIWindow) async -> Reading {
        let windows = scene.windows
            .filter { $0 !== own && !$0.isHidden && $0.alpha > 0 && !isKeyboard($0) }
            .sorted { $0.windowLevel < $1.windowLevel }
        let bounds = scene.screen.bounds
        let dialogs = Dialogs(in: windows)
        // The picture first: what comes next may take a moment, and the screen may change.
        let image = picture(of: windows, bounds: bounds)
        let wasOn = Automation.isOn
        if !wasOn {
            Automation.set(true)
            try? await Task.sleep(for: .milliseconds(200))
        }
        let root = ScreenNode(frame: MarkRect(bounds), children: windows.flatMap { nodes(of: $0, in: bounds, dialogs: dialogs) })
        if !wasOn { Automation.set(false) }
        // A window over another goes before any dialog of the one under it.
        let components = windows.enumerated().flatMap { Self.components(in: $1, layer: $0 * 100, window: nil, dialogs: dialogs) }.filter { $0.isSeen(in: MarkRect(bounds)) }
        let traits = windows.first?.traitCollection ?? scene.traitCollection
        return Reading(
            image: image,
            screen: ReviewScreen(
                app: app, path: ScreenPath.of(components),
                screen: MarkScreen(
                    width: bounds.width, height: bounds.height, pixelRatio: scene.screen.scale,
                    locale: Bundle.main.preferredLocalizations.first ?? Locale.current.identifier, isDark: traits.userInterfaceStyle == .dark
                ),
                tree: ScreenTree(root: root, components: components)
            )
        )
    }

    private static func isKeyboard(_ window: UIWindow) -> Bool {
        let name = NSStringFromClass(type(of: window))
        return name.contains("Keyboard") || name.contains("TextEffects")
    }

    private static func picture(of windows: [UIWindow], bounds: CGRect) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            for window in windows { window.drawHierarchy(in: window.frame, afterScreenUpdates: false) }
        }
    }

    // MARK: Components

    /// A row of a `List` is a hosting view of its own, as is what a navigation shows.
    private static func components(in view: UIView, layer: Int, window: MarkRect?, dialogs: Dialogs) -> [ScreenComponent] {
        if view.isHidden || view.alpha < 0.01 { return [] }
        let layer = layer + dialogs.depth(of: view)
        let own = (view as? any DebugTree).map {
            ViewNames.components(in: $0.debugTree(), host: MarkRect(view.convert(view.bounds, to: nil)), window: window, scrolls: view.subviews.flatMap(scrolls(in:)))
                .map { ScreenComponent(name: $0.name, frame: $0.frame, layer: layer, window: $0.window) }
        }
        let part = (view as? UIScrollView).map(uncovered)
        let inside = part.map { part in window.map(part.intersection) ?? part } ?? window
        return (own ?? []) + view.subviews.flatMap { components(in: $0, layer: layer, window: inside, dialogs: dialogs) }
    }

    /// The rows of a list and of a table are hosting views, and have their own places.
    private static func scrolls(in view: UIView) -> [ViewNames.Scroll] {
        if view is any DebugTree || view.isHidden { return [] }
        let inside = view.subviews.flatMap(scrolls(in:))
        guard let scroll = view as? UIScrollView, !(view is UICollectionView), !(view is UITableView), !(view is UITextView) else { return inside }
        return [ViewNames.Scroll(
            content: scroll.contentSize, frame: scroll.convert(scroll.bounds, to: nil), start: scroll.convert(CGPoint.zero, to: nil), window: uncovered(scroll).cgRect
        )] + inside
    }

    /// What scrolls goes under the bars.
    private static func uncovered(_ scroll: UIScrollView) -> MarkRect { MarkRect(scroll.convert(scroll.bounds, to: nil).inset(by: scroll.safeAreaInsets)) }

    // MARK: Accessibility

    private static func nodes(of object: NSObject, in bounds: CGRect, dialogs: Dialogs, depth: Int = 0) -> [ScreenNode] {
        guard depth < 200 else { return [] }
        let view = object as? UIView
        if let view, view.isHidden || view.alpha < 0.01 || view.accessibilityElementsHidden { return [] }
        if object.isAccessibilityElement { return [leaf(object, in: bounds)].compactMap { $0 } }

        let elements = object.accessibilityElements?.compactMap { $0 as? NSObject } ?? []
        var children = (elements.isEmpty ? view?.subviews ?? [] : elements).flatMap { nodes(of: $0, in: bounds, dialogs: dialogs, depth: depth + 1) }
        let isRow = view is UICollectionViewCell || view is UITableViewCell
        let isDialog = view.map(dialogs.isDialog) ?? false
        let testId = identifier(of: object)
        guard isRow || isDialog || !testId.isEmpty else { return children }

        let frame = view.map { $0.convert($0.bounds, to: nil) } ?? object.accessibilityFrame
        guard !children.isEmpty, frame.intersects(bounds) else { return children }
        // A list keeps its rows in any order.
        if children.allSatisfy({ $0.role == "listitem" }) { children.sort { ($0.frame.y, $0.frame.x) < ($1.frame.y, $1.frame.x) } }
        return [ScreenNode(
            frame: MarkRect(frame), tag: isRow ? "Item" : "View", role: isDialog ? "dialog" : isRow ? "listitem" : "",
            name: isDialog ? object.accessibilityLabel ?? "" : "", testId: testId, isDialog: isDialog, children: children
        )]
    }

    private static func leaf(_ object: NSObject, in bounds: CGRect) -> ScreenNode? {
        let frame = object.accessibilityFrame
        guard frame.width > 0, frame.height > 0, frame.intersects(bounds) else { return nil }
        let (role, tag) = kind(of: object)
        let label = object.accessibilityLabel ?? ""
        // What is typed in a password is never read.
        let isSecret = (object as? UITextField)?.isSecureTextEntry ?? false
        let value = isSecret ? "" : object.accessibilityValue ?? ""
        return ScreenNode(
            frame: MarkRect(frame), tag: tag, role: role, name: label, text: [label, value].filter { !$0.isEmpty }.joined(separator: " "),
            testId: identifier(of: object)
        )
    }

    private static func identifier(of object: NSObject) -> String {
        (object as? any UIAccessibilityIdentification)?.accessibilityIdentifier
            ?? (object.responds(to: Selector(("accessibilityIdentifier"))) ? object.value(forKey: "accessibilityIdentifier") as? String : nil) ?? ""
    }

    private static func kind(of object: NSObject) -> (role: String, tag: String) {
        let traits = object.accessibilityTraits
        if traits.contains(.searchField) { return ("searchbox", "Field") }
        if object is UITextField || object is UITextView { return ("textbox", "Field") }
        if traits.contains(.toggleButton) { return ("switch", "Switch") }
        if traits.contains(.link) { return ("link", "Link") }
        if traits.contains(.button) { return ("button", "Button") }
        if traits.contains(.adjustable) { return ("slider", "Slider") }
        if traits.contains(.header) { return ("heading", "Text") }
        if traits.contains(.image) { return ("img", "Image") }
        return ("", "Text")
    }
}

extension MarkRect {
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

/// The sheets, the popovers and the alerts on the screen: what is behind them does not take a touch. They are found from who shows each one, for
/// the view of a sheet does not say what it is, and all that is inside it says it was shown.
@MainActor
private struct Dialogs {
    private var shown: [ObjectIdentifier: (depth: Int, isWhole: Bool)] = [:]

    init(in windows: [UIWindow]) {
        for window in windows { if let root = window.rootViewController { follow(root, depth: 1) } }
    }

    private mutating func follow(_ controller: UIViewController, depth: Int) {
        if let next = controller.presentedViewController, let view = next.viewIfLoaded, shown[ObjectIdentifier(view)] == nil {
            shown[ObjectIdentifier(view)] = (depth, next.modalPresentationStyle == .fullScreen)
            follow(next, depth: depth + 1)
        }
        for child in controller.children { follow(child, depth: depth) }
    }

    /// How many it is over. One dialog over another is beside it in the window, not in it.
    func depth(of view: UIView) -> Int { shown[ObjectIdentifier(view)]?.depth ?? 0 }

    func isDialog(_ view: UIView) -> Bool { shown[ObjectIdentifier(view)].map { !$0.isWhole } ?? false }
}

/// SwiftUI only builds its accessibility tree for who asks for it, such as VoiceOver or an interface test. This asks as a test does, and only
/// while the screen is read. It is not a public API: that is one more reason for all of this to be out of a release build.
@MainActor
private enum Automation {
    private static let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW)

    static var isOn: Bool {
        guard let symbol = dlsym(library, "_AXSAutomationEnabled") else { return false }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)() != 0
    }

    static func set(_ isOn: Bool) {
        guard let symbol = dlsym(library, "_AXSSetAutomationEnabled") else { return }
        unsafeBitCast(symbol, to: (@convention(c) (Int32) -> Void).self)(isOn ? 1 : 0)
    }
}

/// A hosting view of any content.
@MainActor
private protocol DebugTree { func debugTree() -> [_ViewDebug.Data] }

extension _UIHostingView: DebugTree {
    fileprivate func debugTree() -> [_ViewDebug.Data] { _viewDebugData() }
}
#endif
