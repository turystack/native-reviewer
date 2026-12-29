#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI
import UIKit

/// The button, in a window of its own as small as it: the app keeps every other touch, its status bar and its keyboard.
@MainActor
final class ReviewBar {
    private static let size = CGSize(width: 92, height: 44)
    private static let margin: CGFloat = 12

    private let app: String
    private let api: ReviewApi
    private let button = UIButton(configuration: .filled())
    private var window: UIWindow?
    private weak var appWindow: UIWindow?
    private var path = "/"
    private var isReading = false
    private var origin = CGPoint.zero

    init(app: String, api: ReviewApi) {
        (self.app, self.api) = (app, api)
        button.addAction(UIAction { [weak self] _ in self?.open() }, for: .touchUpInside)
        button.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag)))
        button.accessibilityIdentifier = "native-reviewer"
        Task { [weak self] in
            while let self {
                let isThere = await self.refresh()
                try? await Task.sleep(for: .seconds(isThere ? 5 : 15))
            }
        }
    }

    private var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
    }

    /// The button is only there while the server is.
    private func refresh() async -> Bool {
        guard let scene else { return true }
        do {
            let page = try await api.page(app: app, path: path)
            show(waiting: page.open + page.check, in: scene)
            return true
        } catch {
            if window?.rootViewController?.presentedViewController == nil { window?.isHidden = true }
            return false
        }
    }

    private func show(waiting: Int, in scene: UIWindowScene) {
        var configuration = UIButton.Configuration.filled()
        configuration.title = waiting > 0 ? "Review \(waiting)" : "Review"
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 13, weight: .semibold)
            return attributes
        }
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .black
        configuration.baseForegroundColor = .white
        button.configuration = configuration

        if window?.windowScene !== scene {
            let bounds = scene.screen.bounds
            let window = UIWindow(windowScene: scene)
            // Above a sheet and an alert, so either can be marked.
            window.windowLevel = .alert + 1
            window.frame = CGRect(origin: CGPoint(x: bounds.maxX - Self.size.width - Self.margin, y: bounds.maxY * 0.7), size: Self.size)
            let controller = UIViewController()
            controller.view.backgroundColor = .clear
            button.frame = CGRect(origin: .zero, size: Self.size)
            controller.view.addSubview(button)
            window.rootViewController = controller
            self.window = window
        }
        window?.isHidden = false
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        guard let window, let bounds = window.windowScene?.screen.bounds else { return }
        // The window moves with the finger: what it moved is counted from the screen, not from it.
        let finger = window.convert(gesture.location(in: window), to: window.screen.coordinateSpace)
        if gesture.state == .began { origin = CGPoint(x: finger.x - window.frame.minX, y: finger.y - window.frame.minY) }
        let area = bounds.insetBy(dx: Self.margin, dy: 60)
        window.frame.origin = CGPoint(
            x: min(max(finger.x - origin.x, area.minX), area.maxX - Self.size.width),
            y: min(max(finger.y - origin.y, area.minY), area.maxY - Self.size.height)
        )
    }

    private func open() {
        guard !isReading, let window, let scene = window.windowScene else { return }
        isReading = true
        appWindow = scene.windows.first { $0.isKeyWindow && $0 !== window }
        Task {
            let reading = await ScreenReader.read(app: app, scene: scene, except: window)
            isReading = false
            path = reading.screen.path
            let small = window.frame
            let model = ReviewModel(api: api, reading: reading)
            model.onClose = { [weak self] in
                window.rootViewController?.dismiss(animated: false) {
                    window.frame = small
                    self?.button.isHidden = false
                    self?.appWindow?.makeKey()
                }
                Task { _ = await self?.refresh() }
            }
            let controller = UIHostingController(rootView: ReviewSurface(model: model))
            controller.modalPresentationStyle = .fullScreen
            button.isHidden = true
            window.frame = scene.screen.bounds
            window.rootViewController?.present(controller, animated: false)
        }
    }
}
#endif
