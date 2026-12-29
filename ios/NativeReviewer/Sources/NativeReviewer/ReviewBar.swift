#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI
import UIKit

/// The button, in a window of its own as small as it: the app keeps every other touch, its status bar and its keyboard.
@MainActor
final class ReviewBar {
    private static let size = CGSize(width: 112, height: 44)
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
            show(page, in: scene)
            return true
        } catch {
            if window?.rootViewController?.presentedViewController == nil { window?.isHidden = true }
            return false
        }
    }

    private func show(_ page: PageState, in scene: UIWindowScene) {
        var configuration = UIButton.Configuration.filled()
        configuration.title = "Review"
        configuration.image = badge(page)
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 6
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 13, weight: .semibold)
            return attributes
        }
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        configuration.cornerStyle = .fixed
        configuration.background.cornerRadius = 12
        configuration.background.strokeColor = ReviewInk.paper
        configuration.background.strokeWidth = 1
        configuration.baseBackgroundColor = ReviewInk.pen
        configuration.baseForegroundColor = ReviewInk.penInk
        button.configuration = configuration
        button.accessibilityLabel = "Review this screen, \(ReviewWords.marks(page.open).lowercased()) open, \(page.check) to check"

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

    /// What is there to check, or else what is open.
    private func badge(_ page: PageState) -> UIImage? {
        let count = page.check > 0 ? page.check : page.open
        guard count > 0 else { return nil }
        let (ink, back) = page.check > 0 ? (ReviewInk.doneInk, ReviewInk.done) : (ReviewInk.pen, ReviewInk.paper)
        let text = NSAttributedString(string: String(count), attributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold), .foregroundColor: ink.resolvedColor(with: button.traitCollection),
        ])
        let size = CGSize(width: max(20, text.size().width + 12), height: 20)
        return UIGraphicsImageRenderer(size: size).image { _ in
            back.resolvedColor(with: button.traitCollection).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10).fill()
            text.draw(at: CGPoint(x: (size.width - text.size().width) / 2, y: (size.height - text.size().height) / 2))
        }.withRenderingMode(.alwaysOriginal)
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
        // The touch on the button may have taken the key from the window of the app.
        let others = scene.windows.filter { $0 !== window && !$0.isHidden }
        appWindow = others.first(where: \.isKeyWindow) ?? others.last { $0.windowLevel == .normal }
        Task {
            let reading = await ScreenReader.read(app: app, scene: scene, except: window)
            isReading = false
            path = reading.screen.path
            let small = window.frame
            let model = ReviewModel(api: api, reading: reading)
            model.edges = others.reduce(into: .zero) { edges, other in
                edges.top = max(edges.top, other.safeAreaInsets.top)
                edges.bottom = max(edges.bottom, other.safeAreaInsets.bottom)
            }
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
