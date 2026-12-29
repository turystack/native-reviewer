#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import Observation
import UIKit

@MainActor @Observable
final class ReviewModel {
    enum Mode: String, CaseIterable { case element = "Element", area = "Area" }
    enum Selection: Equatable { case element(Int, MarkPoint), area(MarkRect) }

    struct Draft: Identifiable {
        let id = UUID()
        var mark: NewMark
    }

    struct Pin: Identifiable {
        var id: String
        var frame: MarkRect
        var number: Int
        var status: MarkStatus
    }

    let api: ReviewApi
    let image: UIImage
    let screen: ReviewScreen
    var onClose: () -> Void = {}
    /// What the clock, the camera and the home bar take. The window of the review is not told of them.
    var edges = UIEdgeInsets.zero

    var draft: Draft?
    var failure: String?
    var isCasesOpen = false
    var isListOpen = false
    var mode = Mode.element
    var notice: String?
    var page: PageState?
    var selection: Selection?

    init(api: ReviewApi, reading: ScreenReader.Reading) { (self.api, image, screen) = (api, reading.image, reading.screen) }

    var frame: MarkRect? {
        switch selection {
        case let .element(index, _): screen.tree.nodes[index].node.frame
        case let .area(area): area
        case nil: nil
        }
    }

    var label: String {
        switch selection {
        case let .element(index, point):
            let mark = screen.mark(element: index, at: point)
            let component = mark.components.first.map { " · \($0)" } ?? ""
            return ReviewWords.target(mark.element, mark.mark) + component
        case .area: return "Area of the screen"
        case nil: return ""
        }
    }

    /// The marks of this screen that are still in play, where their element is now.
    var pins: [Pin] {
        (page?.entries ?? []).compactMap { entry in
            guard let anchor = entry.mark.element, let index = screen.tree.locate(anchor) else { return nil }
            var frame = screen.tree.nodes[index].node.frame
            if let area = entry.mark.mark?.areaInElement { frame = MarkRect(x: frame.x + area.x, y: frame.y + area.y, width: area.width, height: area.height) }
            return Pin(id: entry.mark.id, frame: frame, number: entry.mark.number, status: entry.mark.status)
        }
    }

    // MARK: Marking

    func point(at point: MarkPoint) { if let index = screen.tree.target(at: point) { selection = .element(index, point) } }

    var canGrow: Bool { grown != nil }
    var canShrink: Bool { shrunk != nil }

    private var grown: Selection? {
        guard case let .element(index, point) = selection else { return nil }
        return screen.tree.larger(than: index).map { .element($0, point) }
    }

    private var shrunk: Selection? {
        guard case let .element(index, point) = selection else { return nil }
        return screen.tree.smaller(than: index, at: point).map { .element($0, point) }
    }

    func grow() { selection = grown ?? selection }
    func shrink() { selection = shrunk ?? selection }

    func comment() {
        switch selection {
        case let .element(index, point): draft = Draft(mark: screen.mark(element: index, at: point))
        case let .area(area): draft = Draft(mark: screen.mark(area: area))
        case nil: break
        }
    }

    func markPage() { draft = Draft(mark: screen.markPage()) }
    func note() { draft = Draft(mark: screen.note()) }

    /// True when it was saved: what was written stays on the screen when it was not.
    func save(_ mark: NewMark) async -> Bool {
        await attempt {
            let saved = try await self.api.create(mark, self.screenshots(of: mark))
            self.notice = "Mark \(saved.number) saved"
            self.selection = nil
        }
    }

    private func screenshots(of mark: NewMark) -> Screenshots {
        guard let place = mark.mark else { return Screenshots(crop: nil, screen: nil) }
        let frame = place.inViewport.cgRect
        guard place.mode != .page else { return Screenshots(crop: nil, screen: address(of: image)) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        let outlined = UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            image.draw(at: .zero)
            ReviewInk.outline.setStroke()
            context.cgContext.setLineWidth(3)
            context.cgContext.stroke(frame.insetBy(dx: -2, dy: -2))
        }
        let part = frame.intersection(CGRect(origin: .zero, size: image.size))
        let crop = part.isEmpty ? nil : UIGraphicsImageRenderer(size: part.size, format: format).image { _ in
            image.draw(at: CGPoint(x: -part.minX, y: -part.minY))
        }
        return Screenshots(crop: crop.flatMap(address), screen: address(of: outlined))
    }

    private func address(of image: UIImage) -> String? { image.pngData().map { "data:image/png;base64,\($0.base64EncodedString())" } }

    // MARK: Server

    @discardableResult
    func attempt(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            await refresh()
            return true
        } catch {
            failure = error.localizedDescription
            return false
        }
    }

    func refresh() async { page = try? await api.page(app: screen.app, path: screen.path) }

    func finish() async { await attempt { try await self.api.finish(); self.notice = "Round closed" } }
}
#endif
