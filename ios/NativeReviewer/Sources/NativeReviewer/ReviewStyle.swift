#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI
import UIKit

/// The colors of react-reviewer, light and dark.
enum ReviewInk {
    static let ink = pair(0x1B1B1D, 0xEDEDEF)
    static let soft = pair(0x5B5B62, 0xABABB2)
    static let line = pair(0x141419, 0xFFFFFF, alpha: 0.12)
    static let paper = pair(0xFFFFFF, 0x252528)
    static let tray = pair(0xF4F4F5, 0x1A1A1C)
    static let wash = pair(0xEBEBEE, 0x333337)
    static let pen = pair(0x1C8235, 0x28BD4D)
    static let penInk = pair(0xFFFFFF, 0x06210F)
    static let penWash = pair(0xE2F1E6, 0x1D3A26)
    static let done = pair(0x7333CC, 0xB98CF2)
    static let doneInk = pair(0xFFFFFF, 0x1B0A33)
    static let doneWash = pair(0xEEE6FA, 0x35264D)
    static let alert = pair(0xB42318, 0xFF9A8F)
    static let alertWash = pair(0xFCEAE8, 0x44231F)
    /// On a screenshot, which is the same for whoever opens it.
    static let outline = color(0x1C8235)

    private static func pair(_ light: Int, _ dark: Int, alpha: CGFloat = 1) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? color(dark, alpha: alpha) : color(light, alpha: alpha) }
    }

    private static func color(_ value: Int, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }
}

extension ShapeStyle where Self == Color {
    static var ink: Color { Color(ReviewInk.ink) }
    static var soft: Color { Color(ReviewInk.soft) }
    static var line: Color { Color(ReviewInk.line) }
    static var paper: Color { Color(ReviewInk.paper) }
    static var tray: Color { Color(ReviewInk.tray) }
    static var wash: Color { Color(ReviewInk.wash) }
    static var pen: Color { Color(ReviewInk.pen) }
    static var penInk: Color { Color(ReviewInk.penInk) }
    static var penWash: Color { Color(ReviewInk.penWash) }
    static var done: Color { Color(ReviewInk.done) }
    static var doneInk: Color { Color(ReviewInk.doneInk) }
    static var doneWash: Color { Color(ReviewInk.doneWash) }
    static var alert: Color { Color(ReviewInk.alert) }
    static var alertWash: Color { Color(ReviewInk.alertWash) }
}

struct ReviewButtonStyle: ButtonStyle {
    enum Kind { case plain, main, done, quiet, danger }

    var kind = Kind.plain
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let (ink, back): (Color, Color) = switch kind {
        case .plain, .quiet: (.ink, .clear)
        case .main: (.penInk, .pen)
        case .done: (.doneInk, .done)
        case .danger: (.alert, .clear)
        }
        configuration.label
            .font(.subheadline.weight(kind == .main || kind == .done ? .semibold : .regular)).lineLimit(1).foregroundStyle(ink)
            .padding(.horizontal, 10).frame(minHeight: 36)
            .background(configuration.isPressed && back == .clear ? .wash : back, in: .rect(cornerRadius: 8))
            .overlay { if kind == .quiet { RoundedRectangle(cornerRadius: 8).strokeBorder(.line) } }
            .opacity(!isEnabled ? 0.5 : configuration.isPressed ? 0.85 : 1)
            // A finger needs more than what is drawn.
            .padding(.vertical, 4).contentShape(.rect)
    }
}

extension ButtonStyle where Self == ReviewButtonStyle {
    static func review(_ kind: ReviewButtonStyle.Kind = .plain) -> ReviewButtonStyle { ReviewButtonStyle(kind: kind) }
}

/// The number and how the mark stands, in one: by color, and by a drawing too.
struct Badge: View {
    let number: Int
    var status = MarkStatus.open
    var isPin = false

    var body: some View {
        let (ink, back): (Color, Color) = switch status {
        case .open, .reopened: (.penInk, .pen)
        case .resolved: (.doneInk, .done)
        case .approved: (.done, .doneWash)
        }
        HStack(spacing: 2) {
            if status == .approved { Image(systemName: "checkmark") }
            if status == .reopened { Image(systemName: "arrow.uturn.backward") }
            Text(String(number)).monospacedDigit()
        }
        .font(.caption2.bold()).foregroundStyle(ink).padding(.horizontal, 6).frame(minWidth: isPin ? 24 : 20, minHeight: isPin ? 24 : 20)
        .background(back, in: .capsule).overlay { Capsule().stroke(.paper, lineWidth: 2) }
        .accessibilityElement().accessibilityLabel("Mark \(number), \(ReviewWords.status(status).lowercased())")
    }
}

struct ReviewCard: ViewModifier {
    var padding: CGFloat = 8

    func body(content: Content) -> some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(.paper, in: .rect(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.line) }
    }
}

extension View {
    func reviewCard(padding: CGFloat = 8) -> some View { modifier(ReviewCard(padding: padding)) }

    /// What a sheet of the review looks like: a tray, with the cards over it.
    func reviewTray() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background(.tray).foregroundStyle(.ink).navigationBarTitleDisplayMode(.inline)
    }
}

/// A conversation: people in a filled circle, the agent in a square.
struct Talk: View {
    let said: [Said]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(said.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: item.isAgent ? "terminal" : "person").font(.caption2.weight(.semibold))
                        .foregroundStyle(item.isAgent ? .soft : .paper).frame(width: 24, height: 24)
                        .background(item.isAgent ? .wash : .ink, in: .rect(cornerRadius: item.isAgent ? 7 : 12)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(item.name).font(.footnote.weight(.semibold))
                            Text(ReviewWords.day(item.when)).font(.caption).foregroundStyle(.soft)
                        }
                        .frame(minHeight: 24)
                        Text(item.text).font(.subheadline)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A place to write, on paper.
struct ReviewField: View {
    let label: String
    var lines = 2 ... 8
    @Binding var text: String
    @FocusState private var isWriting: Bool
    var startsWriting = false

    var body: some View {
        TextField(label, text: $text, prompt: Text(label).foregroundStyle(.soft), axis: .vertical).lineLimit(lines).font(.subheadline).focused($isWriting)
            .padding(12).background(.paper, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(isWriting ? .pen : .line) }
            .onAppear { if startsWriting { isWriting = true } }
    }
}

/// A field with its two buttons, where the answer goes.
struct ReviewWriter: View {
    let label: String
    let save: String
    let onCancel: () -> Void
    let onSave: (String) -> Void
    @State private var text = ""

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ReviewField(label: label, text: $text, startsWriting: true)
            HStack(spacing: 4) {
                Button("Cancel", action: onCancel).buttonStyle(.review())
                Button(save) { onSave(text.written ?? "") }.buttonStyle(.review(.main)).disabled(text.written == nil)
            }
        }
    }
}

/// A picture of a mark. It is asked for again when it was left halfway, as a list does to what goes out of it.
struct ReviewPicture<Content: View>: View {
    let api: ReviewApi
    let round: String
    let name: String
    /// Nothing while it loads; an image that is not there is nil.
    @ViewBuilder let content: (UIImage?) -> Content
    @State private var image: UIImage?
    @State private var isRead = false

    var body: some View {
        Group { if isRead { content(image) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) } }
            .task(id: name) {
                guard image == nil else { return }
                let read = try? await api.screenshot(round: round, name: name)
                if Task.isCancelled { return }
                (image, isRead) = (read, true)
            }
    }
}

struct ReviewEmpty: View {
    let text: String

    var body: some View { Text(text).font(.subheadline).foregroundStyle(.soft).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.vertical, 48).frame(maxWidth: .infinity) }
}

struct ReviewProblem: View {
    let text: String

    var body: some View { Text(text).font(.caption).foregroundStyle(.alert).frame(maxWidth: .infinity, alignment: .leading) }
}

/// The name of what comes under it.
struct ReviewGroup: View {
    let title: String
    var detail = ""
    var count: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.soft).lineLimit(1)
            Spacer(minLength: 0)
            if let count { Text(String(count)).font(.caption).monospacedDigit().foregroundStyle(.soft) }
        }
        .padding(.horizontal, 4).padding(.top, 12).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

extension String {
    /// What is written in it, or nil when nothing is.
    var written: String? {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
#endif
