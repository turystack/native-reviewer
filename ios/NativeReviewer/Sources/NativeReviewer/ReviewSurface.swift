#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI

/// The screen, still, to be marked: a finger slides over it and what is under it lights up.
struct ReviewSurface: View {
    @Bindable var model: ReviewModel
    @State private var start: CGPoint?

    private var isLow: Bool { (model.frame?.center.y ?? 0) > model.screen.screen.height / 2 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(uiImage: model.image).resizable().frame(width: model.image.size.width, height: model.image.size.height)
                .accessibilityLabel("The screen, still")
                .gesture(DragGesture(minimumDistance: 0).onChanged(slide).onEnded { _ in start = nil })
            Color.black.opacity(0.12).allowsHitTesting(false)
            ForEach(model.pins) { pin in pinView(pin) }
            if let frame = model.frame { outline(frame) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        // On the other half of the screen: the tools never cover what is being marked.
        .overlay(alignment: isLow ? .top : .bottom) { tools.padding(12) }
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
            RoundedRectangle(cornerRadius: 4).stroke(.red, lineWidth: 2).background(Color.red.opacity(0.08))
                .frame(width: frame.width, height: frame.height).offset(x: frame.x, y: frame.y)
            // Above the place, where the hand does not cover it.
            Text(model.label).font(.caption.weight(.semibold)).lineLimit(1).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 4).background(.red, in: .rect(cornerRadius: 6))
                .frame(width: model.screen.screen.width - 16, alignment: .leading)
                .offset(x: 8, y: frame.y > 110 ? frame.y - 34 : min(frame.y + frame.height + 8, model.screen.screen.height - 60))
        }
        .allowsHitTesting(false)
    }

    private func pinView(_ pin: ReviewModel.Pin) -> some View {
        Button { model.isListOpen = true } label: {
            Text("\(pin.number)").font(.caption.bold()).foregroundStyle(.white).frame(minWidth: 24, minHeight: 24)
                .background(pin.status == .resolved ? .green : .red, in: .capsule)
        }
        .accessibilityLabel("Mark \(pin.number), \(ReviewWords.status(pin.status))")
        .offset(x: max(pin.frame.x - 8, 2), y: max(pin.frame.y - 12, 50))
    }

    private var tools: some View {
        VStack(spacing: 10) {
            if let notice = model.notice { Text(notice).font(.footnote.weight(.semibold)) }
            if model.selection == nil {
                Text(model.mode == .element ? "Slide a finger over the screen" : "Drag an area").font(.footnote).foregroundStyle(.secondary)
                Picker("What to mark", selection: $model.mode) { ForEach(ReviewModel.Mode.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                HStack {
                    Button("Whole page") { model.markPage() }
                    Spacer()
                    more
                    Button("Close") { model.onClose() }
                }
            } else {
                HStack {
                    if model.mode == .element {
                        Button("Smaller") { model.shrink() }.disabled(!model.canShrink)
                        Button("Larger") { model.grow() }.disabled(!model.canGrow)
                    }
                    Spacer()
                    Button("Cancel") { model.selection = nil }
                    Button("Comment") { model.comment() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .buttonStyle(.bordered).font(.subheadline)
        .padding(12).background(.regularMaterial, in: .rect(cornerRadius: 18))
    }

    private var more: some View {
        Menu("More") {
            Button("Note") { model.note() }
            Button("List\(count((model.page?.open ?? 0) + (model.page?.check ?? 0)))") { model.isListOpen = true }
            if let waiting = model.page?.waitingCases { Button("Test cases\(count(waiting))") { model.isCasesOpen = true } }
            if model.page?.canFinish == true { Button("Done") { Task { await model.finish() } } }
        }
    }

    private func count(_ value: Int) -> String { value > 0 ? " (\(value))" : "" }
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
    @FocusState private var isWriting: Bool
    @Environment(\.dismiss) private var dismiss

    private var isEmpty: Bool { mark.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section(ReviewWords.target(mark.element, mark.mark)) {
                    TextField("What should change?", text: $mark.comment, axis: .vertical).lineLimit(3 ... 10).focused($isWriting)
                }
                let scopes = model.screen.scopes(of: mark)
                if scopes.count > 1 {
                    Picker("Reach", selection: $mark.scope) { ForEach(scopes, id: \.self) { Text(ReviewWords.scope($0)) } }.pickerStyle(.inline)
                }
            }
            .navigationTitle(mark.mark == nil ? "Note" : "Mark").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(isEmpty || isSaving) }
            }
        }
        .onAppear { isWriting = true }
        .interactiveDismissDisabled(!isEmpty)
        .modifier(FailureAlert(model: model))
        .presentationDetents([.medium, .large])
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
