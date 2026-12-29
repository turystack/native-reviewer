#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI

/// The screen, still, to be marked: a finger slides over it and what is under it lights up.
struct ReviewSurface: View {
    @Bindable var model: ReviewModel
    @State private var start: CGPoint?

    private var isLow: Bool { (model.frame?.center.y ?? 0) > model.screen.screen.height / 2 }

    var body: some View {
        // On the other half of the screen: the tools never cover what is being marked. They keep out of the clock and the camera.
        ZStack(alignment: isLow ? .top : .bottom) {
            ZStack(alignment: .topLeading) {
                Image(uiImage: model.image).resizable().frame(width: model.image.size.width, height: model.image.size.height)
                    .accessibilityLabel("The screen, still")
                    .gesture(DragGesture(minimumDistance: 0).onChanged(slide).onEnded { _ in start = nil })
                ForEach(model.pins) { pin in pinView(pin) }
                if let frame = model.frame { outline(frame) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            tools.padding(.horizontal, 8).padding(.top, model.edges.top).padding(.bottom, max(model.edges.bottom, 8))
        }
        .ignoresSafeArea()
        .tint(.pen)
        .task { await model.refresh() }
        .sheet(item: $model.draft) { MarkComposer(model: model, mark: $0.mark) }
        .sheet(isPresented: $model.isListOpen) { MarkList(model: model) }
        .sheet(isPresented: $model.isCasesOpen) { CaseList(model: model) }
        .modifier(FailureAlert(model: model, isActive: model.draft == nil && !model.isListOpen && !model.isCasesOpen))
    }

    private func slide(_ value: DragGesture.Value) {
        model.notice = nil
        let point = MarkPoint(x: value.location.x, y: value.location.y)
        switch model.mode {
        case .element: model.point(at: point)
        case .area:
            let from = start ?? value.startLocation
            start = from
            let size = CGSize(width: abs(value.location.x - from.x), height: abs(value.location.y - from.y))
            // Smaller than this is a touch, not an area.
            model.selection = size.width > 8 && size.height > 8
                ? .area(MarkRect(x: min(from.x, value.location.x), y: min(from.y, value.location.y), width: size.width, height: size.height))
                : nil
        }
    }

    private func outline(_ frame: MarkRect) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).stroke(.pen, lineWidth: 2).background(model.mode == .area ? Color.pen.opacity(0.1) : .clear)
                .frame(width: frame.width, height: frame.height).offset(x: frame.x, y: frame.y)
            // Above the place, where the hand does not cover it.
            Text(model.label).font(.caption.weight(.semibold)).lineLimit(1).foregroundStyle(.penInk)
                .padding(.horizontal, 6).padding(.vertical, 3).background(.pen, in: .rect(cornerRadius: 4))
                .frame(width: max(model.screen.screen.width - max(frame.x, 8) - 8, 160), alignment: .leading)
                .offset(x: min(max(frame.x - 1, 8), model.screen.screen.width - 168), y: frame.y > 100 ? frame.y - 28 : min(frame.y + frame.height + 6, model.screen.screen.height - 60))
        }
        .allowsHitTesting(false)
    }

    private func pinView(_ pin: ReviewModel.Pin) -> some View {
        Button { model.isListOpen = true } label: { Badge(number: pin.number, status: pin.status, isPin: true).shadow(color: .black.opacity(0.35), radius: 2, y: 1) }
            .buttonStyle(.plain).offset(x: max(pin.frame.x - 8, 2), y: max(pin.frame.y - 12, 50))
    }

    private var tools: some View {
        VStack(spacing: 4) {
            if model.selection == nil {
                HStack {
                    if let notice = model.notice { Text(notice).fontWeight(.semibold) } else {
                        Text(model.mode == .element ? "Slide a finger over the screen" : "Drag an area").foregroundStyle(.soft)
                    }
                    Spacer()
                    count
                }
                .font(.footnote).padding(.horizontal, 8).padding(.top, 6)
                HStack(spacing: 8) {
                    Picker("What to mark", selection: $model.mode) { ForEach(ReviewModel.Mode.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                    Button("Whole page") { model.markPage() }.buttonStyle(.review(.quiet))
                }
                .padding(.horizontal, 4)
                HStack(spacing: 0) {
                    Button("List") { model.isListOpen = true }
                    if let waiting = model.page?.waitingCases {
                        Button { model.isCasesOpen = true } label: { HStack(spacing: 6) { Text("Cases"); if waiting > 0 { Badge(number: waiting) } } }
                            .accessibilityLabel("Test cases, \(waiting) waiting on this screen")
                    }
                    Button("Note") { model.note() }
                    Button("Done") { Task { await model.finish() } }.disabled(model.page?.canFinish != true).accessibilityHint("Close this round of marks")
                    Spacer()
                    Button("Exit") { model.onClose() }
                }
            } else {
                HStack(spacing: 0) {
                    if model.mode == .element {
                        Button("Smaller") { model.shrink() }.disabled(!model.canShrink)
                        Button("Larger") { model.grow() }.disabled(!model.canGrow)
                    }
                    Spacer()
                    Button("Cancel") { model.selection = nil }
                    Button("Comment") { model.comment() }.buttonStyle(.review(.main))
                }
            }
        }
        .buttonStyle(.review())
        .padding(4).background(.paper, in: .rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.line) }
        .foregroundStyle(.ink).shadow(color: .black.opacity(0.16), radius: 16, y: 8)
    }

    private var count: some View {
        let check = model.page?.check ?? 0
        return Text("\(Text(ReviewWords.marks(model.page?.open ?? 0)).fontWeight(.semibold))\(Text(check > 0 ? " · \(check) to check" : "").foregroundStyle(.soft))").monospacedDigit()
    }
}

struct FailureAlert: ViewModifier {
    @Bindable var model: ReviewModel
    /// Only what is on top can show it.
    var isActive = true

    func body(content: Content) -> some View {
        content.alert("Not saved", isPresented: Binding { isActive && model.failure != nil } set: { if !$0 { model.failure = nil } }) {
            Button("OK") {}
        } message: { Text(model.failure ?? "") }
    }
}

/// What to say about a mark, and how far it goes.
struct MarkComposer: View {
    let model: ReviewModel
    @State var mark: NewMark
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    private var isEmpty: Bool { mark.comment.written == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(ReviewWords.target(mark.element, mark.mark)).font(.subheadline.weight(.semibold))
                    ReviewField(label: mark.mark == nil ? "What applies to the whole product?" : "What about this?", lines: 4 ... 10, text: $mark.comment, startsWriting: true)
                    let scopes = model.screen.scopes(of: mark)
                    if scopes.count > 1 {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Applies to").font(.caption).foregroundStyle(.soft)
                            ForEach(scopes, id: \.self) { choice($0) }
                        }
                    }
                }
                .padding(16)
            }
            .reviewTray().navigationTitle(mark.mark == nil ? "New note" : "New mark")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(isSaving ? "Saving…" : "Save", action: save).disabled(isEmpty || isSaving) }
            }
        }
        .tint(.pen)
        .interactiveDismissDisabled(!isEmpty)
        .modifier(FailureAlert(model: model))
        .presentationDetents([.medium, .large])
    }

    private func choice(_ scope: MarkScope) -> some View {
        Button { mark.scope = scope } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: mark.scope == scope ? "largecircle.fill.circle" : "circle").foregroundStyle(mark.scope == scope ? .pen : .soft)
                VStack(alignment: .leading, spacing: 2) {
                    if case let .component(name, matches) = scope {
                        Text("Everywhere this component is used")
                        Text("\(name) · \(matches) on this screen").font(.caption).foregroundStyle(.soft)
                    } else { Text("Only here") }
                }
            }
            .font(.subheadline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(mark.scope == scope ? .isSelected : [])
    }

    private func save() {
        isSaving = true
        Task {
            if await model.save(mark) { dismiss() }
            isSaving = false
        }
    }
}
#endif
