#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI

/// Every mark, by screen, starting with the one that is open.
struct MarkList: View {
    enum Filter: String, CaseIterable {
        case open = "Open", check = "To check", approved = "Approved", all = "All"

        func has(_ mark: Mark) -> Bool {
            switch self {
            case .all: true
            case .open: mark.status == .open || mark.status == .reopened
            case .check: mark.status == .resolved
            case .approved: mark.status == .approved
            }
        }

        var empty: String {
            switch self {
            case .all: "No marks yet. Slide a finger over the screen and comment on what you find."
            case .open: "No open marks. Slide a finger over the screen to make one."
            case .check: "Nothing to check. A mark comes here when your agent resolves it."
            case .approved: "Nothing approved yet. A mark comes here after you check it."
            }
        }
    }

    struct Item: Identifiable {
        var mark: Mark
        var round: String
        var id: String { mark.id }
        var path: String { URL(string: mark.url)?.path() ?? "/" }
    }

    private struct Group: Identifiable {
        var id: String
        var items: [Item]
        var path: String
        var title: String
    }

    @Bindable var model: ReviewModel
    @State private var filter = Filter.all
    @State private var problems: [String] = []
    @State private var items: [Item]?
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var found: [Item] {
        (items ?? []).filter { item in
            let mark = item.mark
            let words = [String(mark.number), mark.comment, mark.createdBy ?? "", mark.pageTitle, item.path, ReviewWords.target(mark.element, mark.mark)]
            return search.isEmpty || words.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    /// First the screen that is open, then the notes, which are of no screen.
    private var groups: [Group] {
        var groups: [Group] = []
        for item in found where filter.has(item.mark) {
            let isNote = item.mark.mark == nil
            let id = isNote ? "" : "\(item.mark.app) \(item.path)"
            if let index = groups.firstIndex(where: { $0.id == id }) { groups[index].items.append(item); continue }
            groups.append(Group(id: id, items: [item], path: isNote ? "" : item.path, title: isNote ? "General notes" : item.mark.pageTitle))
        }
        let here = "\(model.screen.app) \(model.screen.path)"
        func rank(_ group: Group) -> Int { group.id == here ? 0 : group.id.isEmpty ? 1 : 2 }
        return groups.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { each in Text("\(each.rawValue) \(found.count { each.has($0.mark) })").tag(each) }
                    }
                    .pickerStyle(.segmented)
                    ForEach(problems, id: \.self) { ReviewProblem(text: $0) }
                    ForEach(groups) { group in
                        ReviewGroup(title: group.title, detail: group.path, count: group.items.count)
                        ForEach(group.items) { item in
                            NavigationLink { MarkDetail(model: model, item: item) { await load() } } label: { MarkCard(model: model, item: item) }.buttonStyle(.plain)
                        }
                    }
                    if items == nil { ProgressView().frame(maxWidth: .infinity).padding(48) } else if groups.isEmpty {
                        ReviewEmpty(text: search.isEmpty ? filter.empty : "No marks with “\(search)”.")
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
            .searchable(text: $search)
            .reviewTray().navigationTitle("Marks")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.ink) } }
        }
        .tint(.pen)
        .modifier(FailureAlert(model: model))
        .task {
            await load()
            let marks = (items ?? []).map(\.mark)
            // The first with work to do.
            filter = [Filter.check, .open].first { marks.contains(where: $0.has) } ?? .all
        }
    }

    private func load() async {
        await model.attempt {
            let rounds = try await model.api.rounds().rounds
            problems = rounds.flatMap { $0.problems + $0.conflicts.map { "\($0) has a merge conflict." } }
            items = rounds.flatMap { round in round.marks.map { Item(mark: $0, round: round.round) } }.sorted { $0.mark.number > $1.mark.number }
        }
        items = items ?? []
    }
}

/// A mark in the list: what was marked, what was said, and how it stands.
private struct MarkCard: View {
    let model: ReviewModel
    let item: MarkList.Item

    private var mark: Mark { item.mark }

    private var place: String {
        if case let .component(name, _) = mark.scope { return "Every \(name)" }
        return ReviewWords.target(mark.element, mark.mark)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumb.overlay(alignment: .topLeading) { Badge(number: mark.number, status: mark.status).padding(4) }
            VStack(alignment: .leading, spacing: 4) {
                Text(mark.comment).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading).frame(maxHeight: .infinity, alignment: .top)
                HStack(spacing: 8) {
                    Text(place).lineLimit(1)
                    Text(ReviewWords.day(mark.createdAt)).fixedSize()
                    if let person = mark.createdBy?.split(separator: " ").first { Text(person).lineLimit(1) }
                    Spacer(minLength: 0)
                    if mark.status == .resolved {
                        Text("Check").fontWeight(.semibold).foregroundStyle(.done).padding(.horizontal, 10).frame(minHeight: 26)
                            .background(.doneWash, in: .rect(cornerRadius: 7)).fixedSize()
                    }
                }
                .font(.caption).foregroundStyle(.soft).frame(minHeight: 26)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.soft).frame(maxHeight: .infinity).accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true).reviewCard().contentShape(.rect)
    }

    private var thumb: some View {
        Color.wash.frame(width: 88, height: 72)
            .overlay {
                if let name = mark.screenshots.crop ?? mark.screenshots.screen {
                    ReviewPicture(api: model.api, round: item.round, name: name) { image in
                        if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "photo").foregroundStyle(.soft) }
                    }
                } else {
                    Image(systemName: "note.text").foregroundStyle(.soft)
                }
            }
            .clipShape(.rect(cornerRadius: 6)).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.line) }.accessibilityHidden(true)
    }
}

/// A mark with its conversation, before and after, and what a person may do with it.
private struct MarkDetail: View {
    let model: ReviewModel
    let item: MarkList.Item
    let onChange: () async -> Void
    @State private var edited = ""
    @State private var isEditing = false
    @State private var isRemoving = false
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    private var mark: Mark { item.mark }
    private var isOpen: Bool { mark.status == .open || mark.status == .reopened }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Badge(number: mark.number, status: mark.status)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(mark.comment).font(.headline)
                        Text(facts).font(.caption).foregroundStyle(.soft)
                    }
                }
                if !mark.talk.isEmpty { Talk(said: mark.talk).reviewCard(padding: 12) }
                answer
                if let before = mark.screenshots.screen { figure("Before", before) }
                ForEach(mark.resolution?.screens ?? [], id: \.screenshot) { screen in figure(screen.title.map { "After, \($0)" } ?? "After", screen.screenshot) }
            }
            .padding(16)
        }
        .reviewTray().navigationTitle("Mark \(mark.number)")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if isOpen { Button("Edit", systemImage: "pencil") { (edited, isEditing) = (mark.comment, true) }.tint(.ink) }
                Button("Delete", systemImage: "trash") { isRemoving = true }.tint(.ink)
            }
        }
        .confirmationDialog("Delete this mark?", isPresented: $isRemoving, titleVisibility: .visible) {
            Button("Really delete", role: .destructive) { act { try await model.api.remove(round: item.round, id: mark.id) } }
        }
        .alert("Edit mark", isPresented: $isEditing) {
            TextField("What about this?", text: $edited)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let comment = edited.written { change(.edit(comment: comment, scope: mark.scope)) } }
        }
    }

    private var facts: String {
        var facts = [ReviewWords.target(mark.element, mark.mark)]
        if case let .component(name, _) = mark.scope { facts.append("Everywhere \(name) is used") }
        return (facts + [ReviewWords.day(mark.createdAt), mark.createdBy ?? ""]).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var answer: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ReviewField(label: isOpen ? "Your reply" : "What is still missing?", text: $text)
            HStack(spacing: 4) {
                if isOpen {
                    Button("Reply") { if let comment = text.written { change(.reply(comment: comment)) } }.buttonStyle(.review(.main)).disabled(text.written == nil)
                } else {
                    Button("Reopen") { if let comment = text.written { change(.reopen(comment: comment)) } }.buttonStyle(.review(.quiet)).disabled(text.written == nil)
                    if mark.status == .resolved { Button("Approve") { change(.approve) }.buttonStyle(.review(.done)) }
                }
            }
        }
    }

    private func figure(_ title: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold))
            ReviewPicture(api: model.api, round: item.round, name: name) { image in
                if let image { Image(uiImage: image).resizable().scaledToFit() } else { ReviewEmpty(text: "This screenshot is not in the folder of the round.") }
            }
            .frame(minHeight: 120)
            .clipShape(.rect(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.line) }
        }
    }

    private func change(_ change: MarkChange) { act { try await model.api.change(round: item.round, id: mark.id, change) } }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            guard await model.attempt(work) else { return }
            await onChange()
            dismiss()
        }
    }
}

/// What the screen does in each situation, for a person to answer before the tests are written.
struct CaseList: View {
    struct Asked: Identifiable {
        var entry: ReviewCase
        var file: String
        var id: String { "\(file)/\(entry.id)" }
    }

    @Bindable var model: ReviewModel
    @State private var files: [CasesState.File]?
    @State private var isAdding = false
    @State private var isExpanded = false
    @State private var isWhole = false
    @State private var removing: String?
    @State private var wrong: String?
    @Environment(\.dismiss) private var dismiss

    private var all: [Asked] { (files ?? []).flatMap { file in file.cases.map { Asked(entry: $0, file: file.file) } } }
    private var asked: [Asked] { all.filter { isWhole || $0.entry.onScreen } }

    private var groups: [(title: String, cases: [Asked])] {
        let decisions = asked.filter { $0.entry.kind == "decision" }
        var titles: [String] = []
        for item in decisions where !titles.contains(item.entry.group) { titles.append(item.entry.group) }
        return titles.map { title in (title, decisions.filter { $0.entry.group == title }) }
    }

    /// A missing case goes with the others of its screen.
    private var file: String? { files?.first { $0.cases.contains(where: \.onScreen) }?.file }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    // With every case on this screen, the two would show the same.
                    if all.contains(where: { !$0.entry.onScreen }) {
                        Picker("Show", selection: $isWhole) {
                            Text("This screen").tag(false)
                            Text("Whole project").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    if files != nil {
                        let waiting = asked.count { $0.entry.isWaiting }
                        Text(waiting > 0 ? "\(waiting) waiting" : "All answered").font(.caption).foregroundStyle(.soft).padding(.horizontal, 4)
                    }
                    ForEach((files ?? []).flatMap { $0.problems + ($0.conflict ? ["\($0.file) has a merge conflict."] : []) }, id: \.self) { ReviewProblem(text: $0) }
                    ForEach(groups, id: \.title) { group in
                        ReviewGroup(title: group.title)
                        ForEach(group.cases) { card($0) }
                    }
                    let rules = asked.filter { $0.entry.kind == "default" }
                    if !rules.isEmpty {
                        Button { isExpanded.toggle() } label: {
                            Label("Covered by default \(rules.count)", systemImage: isExpanded ? "chevron.down" : "chevron.right").foregroundStyle(.soft)
                        }
                        .buttonStyle(.review())
                        if isExpanded { ForEach(rules) { card($0) } }
                    }
                    if let file, !isWhole { missing(file) }
                    if files == nil { ProgressView().frame(maxWidth: .infinity).padding(48) } else if asked.isEmpty { ReviewEmpty(text: "No test cases for this screen.") }
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
            .reviewTray().navigationTitle("Test cases")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.ink) } }
        }
        .tint(.pen)
        .modifier(FailureAlert(model: model))
        .task { await load() }
    }

    @ViewBuilder private func missing(_ file: String) -> some View {
        if isAdding {
            ReviewWriter(label: "What should happen, and when?", save: "Add") { isAdding = false } onSave: { text in
                act { try await model.api.addCase(file: file, path: model.screen.path, text: text) }
            }
        } else {
            Button("Add a missing case") { isAdding = true }.buttonStyle(.review(.quiet)).padding(.top, 4)
        }
    }

    private func card(_ item: Asked) -> some View {
        let entry = item.entry
        let isUnwritten = entry.then.isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if !isUnwritten { Text(entry.given).font(.footnote).foregroundStyle(.soft) }
                    Text(isUnwritten ? entry.given : entry.then).font(.subheadline.weight(entry.isWaiting ? .medium : .regular))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if entry.kind == "decision", wrong != item.id { answers(item) }
            }
            if entry.status == "right", let last = entry.lastAnswer, let person = last.answeredBy {
                Text("\(person), \(ReviewWords.day(last.answeredAt))").font(.caption).foregroundStyle(.soft)
            }
            if isUnwritten { Text("Added by \(entry.lastAnswer?.answeredBy ?? "you"). Your agent still has to write it.").font(.caption).foregroundStyle(.soft) }
            if !entry.messages.isEmpty {
                Divider().overlay(.line)
                Talk(said: entry.messages.map(Said.init))
            }
            if wrong == item.id {
                ReviewWriter(label: "What is wrong?", save: "Save") { wrong = nil } onSave: { text in
                    act { try await model.api.answer(file: item.file, id: entry.id, .wrong(entry, comment: text)) }
                }
            }
        }
        .padding(.leading, 4).reviewCard()
    }

    @ViewBuilder private func answers(_ item: Asked) -> some View {
        let entry = item.entry
        if entry.then.isEmpty {
            Button(removing == item.id ? "Really delete" : "Delete") {
                if removing == item.id { act { try await model.api.removeCase(file: item.file, id: entry.id) } } else { removing = item.id }
            }
            .buttonStyle(.review(removing == item.id ? .danger : .plain))
        } else {
            VStack(spacing: 0) {
                answer("Right", isOn: entry.status == "right", .pen, .penWash) { act { try await model.api.answer(file: item.file, id: entry.id, .right(entry)) } }
                answer("Wrong", isOn: entry.status == "wrong", .alert, .alertWash) { wrong = item.id }
            }
        }
    }

    private func answer(_ title: String, isOn: Bool, _ ink: Color, _ wash: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.footnote.weight(isOn ? .semibold : .regular)).foregroundStyle(isOn ? ink : .soft)
                .padding(.horizontal, 10).frame(minWidth: 60, minHeight: 32).background(isOn ? wash : .clear, in: .rect(cornerRadius: 7))
                .padding(.vertical, 4).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func load() async {
        await model.attempt { files = try await model.api.cases(app: model.screen.app, path: model.screen.path).files }
        files = files ?? []
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            guard await model.attempt(work) else { return }
            (isAdding, removing, wrong) = (false, nil, nil)
            await load()
        }
    }
}
#endif
