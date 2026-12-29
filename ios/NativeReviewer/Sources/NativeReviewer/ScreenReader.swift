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
        // The picture first: what comes next may take a moment, and the screen may change.
        let image = picture(of: windows, bounds: bounds)
        let wasOn = Automation.isOn
        if !wasOn {
            Automation.set(true)
            try? await Task.sleep(for: .milliseconds(200))
        }
        let root = ScreenNode(frame: MarkRect(bounds), children: windows.flatMap { nodes(of: $0, in: bounds) })
        if !wasOn { Automation.set(false) }
        let components = windows.flatMap(components(in:)).filter { $0.frame.intersects(MarkRect(bounds)) }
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

    /// SwiftUI does not tell what is inside a `ForEach`; a row of a `List` is a hosting view of its own, and is told.
    private static func components(in view: UIView) -> [ScreenComponent] {
        if view.isHidden || view.alpha < 0.01 { return [] }
        let own = (view as? any DebugTree).map { ViewNames.components(in: $0.debugTree(), host: MarkRect(view.convert(view.bounds, to: nil))) }
        return (own ?? []) + view.subviews.flatMap(components(in:))
    }

    // MARK: Accessibility

    private static func nodes(of object: NSObject, in bounds: CGRect, depth: Int = 0) -> [ScreenNode] {
        guard depth < 200 else { return [] }
        let view = object as? UIView
        if let view, view.isHidden || view.alpha < 0.01 || view.accessibilityElementsHidden { return [] }
        if object.isAccessibilityElement { return [leaf(object, in: bounds)].compactMap { $0 } }

        let elements = object.accessibilityElements?.compactMap { $0 as? NSObject } ?? []
        var children = (elements.isEmpty ? view?.subviews ?? [] : elements).flatMap { nodes(of: $0, in: bounds, depth: depth + 1) }
        let isRow = view is UICollectionViewCell || view is UITableViewCell
        let isDialog = view.map(isDialog) ?? false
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

    /// The view of a sheet, a popover or an alert: what is behind it does not take a touch.
    private static func isDialog(_ view: UIView) -> Bool {
        guard let controller = view.next as? UIViewController, let presenter = controller.presentingViewController else { return false }
        return presenter.presentedViewController === controller && controller.modalPresentationStyle != .fullScreen
    }
}

extension MarkRect {
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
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
