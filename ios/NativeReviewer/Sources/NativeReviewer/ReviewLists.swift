#if canImport(UIKit) && DEBUG
import NativeReviewerCore
import SwiftUI

/// Every mark, by screen, starting with the one that is open.
struct MarkList: View {
    enum Filter: String, CaseIterable { case all = "All", open = "Open", check = "To check", approved = "Approved" }

    struct Item: Identifiable {
        var mark: Mark
        var round: String
        var id: String { mark.id }
        var path: String { URL(string: mark.url)?.path() ?? "/" }
    }

    @Bindable var model: ReviewModel
    @State private var filter = Filter.all
    @State private var problems: [String] = []
    @State private var items: [Item]?
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var shown: [Item] {
        (items ?? []).filter { item in
            let isIn = switch filter {
            case .all: true
            case .open: item.mark.status == .open || item.mark.status == .reopened
            case .check: item.mark.status == .resolved
            case .approved: item.mark.status == .approved
            }
            let words = [String(item.mark.number), item.mark.comment, item.mark.createdBy ?? ""]
            return isIn && (search.isEmpty || words.contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    private var screens: [(title: String, items: [Item])] {
        let here = shown.filter { $0.mark.app == model.screen.app && $0.path == model.screen.path }
        let others = Dictionary(grouping: shown.filter { item in !here.contains { $0.id == item.id } }) { "\($0.mark.app) · \($0.mark.pageTitle)" }
        return (here.isEmpty ? [] : [("This screen", here)]) + others.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Show", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                ForEach(problems, id: \.self) { Text($0).font(.footnote).foregroundStyle(.red) }
                ForEach(screens, id: \.title) { screen in
                    Section(screen.title) {
                        ForEach(screen.items) { item in
                            NavigationLink { MarkDetail(model: model, item: item) { await load() } } label: { row(item.mark) }
                        }
                    }
                }
            }
            .overlay { if items == nil { ProgressView() } else if shown.isEmpty { ContentUnavailableView("No marks", systemImage: "text.bubble") } }
            .searchable(text: $search)
            .navigationTitle("Marks").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
        .modifier(FailureAlert(model: model))
        .task { await load() }
    }

    private func row(_ mark: Mark) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mark.comment).lineLimit(3)
            Text("\(mark.number) · \(ReviewWords.status(mark.status)) · \(ReviewWords.target(mark.element, mark.mark))").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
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

/// A mark with its conversation, before and after, and what a person may do with it.
private struct MarkDetail: View {
    enum Writing: String, Identifiable {
        case reply = "Reply", reopen = "Reopen", edit = "Edit"
        var id: String { rawValue }
    }

    let model: ReviewModel
    let item: MarkList.Item
    let onChange: () async -> Void
    @State private var isRemoving = false
    @State private var text = ""
    @State private var writing: Writing?
    @Environment(\.dismiss) private var dismiss

    private var mark: Mark { item.mark }

    var body: some View {
        List {
            Section(ReviewWords.target(mark.element, mark.mark)) {
                Text(mark.comment)
                LabeledContent("Reach", value: ReviewWords.scope(mark.scope))
                if let person = mark.createdBy { LabeledContent("By", value: person) }
            }
            if let resolution = mark.resolution { Section("What was done") { Text(resolution.summary) } }
            if let before = mark.screenshots.screen { Section("Before") { picture(before) } }
            if let resolution = mark.resolution { ForEach(resolution.screens, id: \.screenshot) { screen in Section("After\(screen.title.map { " · \($0)" } ?? "")") { picture(screen.screenshot) } } }
            if !mark.messages.isEmpty {
                Section("Conversation") {
                    ForEach(Array(mark.messages.enumerated()), id: \.offset) { _, message in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(message.author == "agent" ? "Agent" : message.createdBy ?? "Someone").font(.footnote).foregroundStyle(.secondary)
                            Text(message.text)
                        }
                    }
                }
            }
            Section {
                if mark.status == .resolved { Button("Approve") { change(.approve) } }
                if mark.status == .resolved || mark.status == .approved { Button("Reopen") { write(.reopen) } }
                if mark.status == .open || mark.status == .reopened {
                    Button("Reply") { write(.reply) }
                    Button("Edit") { write(.edit, mark.comment) }
                }
                Button("Delete", role: .destructive) { isRemoving = true }
            }
        }
        .navigationTitle("Mark \(mark.number)")
        .confirmationDialog("Delete mark \(mark.number)?", isPresented: $isRemoving, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { act { try await model.api.remove(round: item.round, id: mark.id) } }
        }
        .alert(writing?.rawValue ?? "", isPresented: Binding { writing != nil } set: { if !$0 { writing = nil } }, presenting: writing) { writing in
            TextField("Comment", text: $text)
            Button("Cancel", role: .cancel) {}
            Button("Save") { save(writing) }
        }
    }

    private func picture(_ name: String) -> some View {
        AsyncImage(url: model.api.screenshot(round: item.round, name: name)) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
            .frame(maxWidth: .infinity, maxHeight: 520)
    }

    private func write(_ kind: Writing, _ start: String = "") { (text, writing) = (start, kind) }

    private func save(_ kind: Writing) {
        let comment = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !comment.isEmpty else { return }
        switch kind {
        case .reply: change(.reply(comment: comment))
        case .reopen: change(.reopen(comment: comment))
        case .edit: change(.edit(comment: comment, scope: mark.scope))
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
    @State private var isWhole = false
    @State private var text = ""
    @State private var wrong: Asked?
    @Environment(\.dismiss) private var dismiss

    private var asked: [Asked] {
        (files ?? []).flatMap { file in file.cases.filter { isWhole || $0.onScreen }.map { Asked(entry: $0, file: file.file) } }
    }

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
            List {
                Picker("Show", selection: $isWhole) {
                    Text("This screen").tag(false)
                    Text("Whole project").tag(true)
                }
                .pickerStyle(.segmented)
                ForEach((files ?? []).flatMap { $0.problems + ($0.conflict ? ["\($0.file) has a merge conflict."] : []) }, id: \.self) {
                    Text($0).font(.footnote).foregroundStyle(.red)
                }
                ForEach(groups, id: \.title) { group in Section(group.title) { ForEach(group.cases) { row($0) } } }
                let defaults = asked.filter { $0.entry.kind == "default" }
                if !defaults.isEmpty { Section("Covered by default") { ForEach(defaults) { words($0.entry) } } }
                if file != nil, !isWhole { Button("Add a missing case") { (text, isAdding) = ("", true) } }
            }
            .overlay { if files == nil { ProgressView() } else if asked.isEmpty { ContentUnavailableView("No test cases here", systemImage: "checklist") } }
            .navigationTitle("Test cases").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
            .alert("What is wrong?", isPresented: Binding { wrong != nil } set: { if !$0 { wrong = nil } }, presenting: wrong) { item in
                TextField("What should happen", text: $text)
                Button("Cancel", role: .cancel) {}
                Button("Save") { if let comment = written { act { try await model.api.answer(file: item.file, id: item.entry.id, .wrong(item.entry, comment: comment)) } } }
            }
            .alert("A missing case", isPresented: $isAdding) {
                TextField("In your own words", text: $text)
                Button("Cancel", role: .cancel) {}
                Button("Save") { if let file, let written { act { try await model.api.addCase(file: file, path: model.screen.path, text: written) } } }
            }
        }
        .modifier(FailureAlert(model: model))
        .task { await load() }
    }

    private var written: String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func words(_ entry: ReviewCase) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.given).fontWeight(.medium)
            if !entry.then.isEmpty { Text(entry.then).foregroundStyle(.secondary) }
            ForEach(Array(entry.messages.enumerated()), id: \.offset) { _, message in Text(message.text).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private func row(_ item: Asked) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            words(item.entry)
            HStack {
                Button(item.entry.status == "right" ? "✓ Right" : "Right") { act { try await model.api.answer(file: item.file, id: item.entry.id, .right(item.entry)) } }
                    .tint(item.entry.status == "right" ? .green : nil)
                Button(item.entry.status == "wrong" ? "✕ Wrong" : "Wrong") { (text, wrong) = ("", item) }
                    .tint(item.entry.status == "wrong" ? .red : nil)
            }
            .buttonStyle(.bordered).font(.subheadline)
        }
    }

    private func load() async {
        await model.attempt { files = try await model.api.cases(app: model.screen.app, path: model.screen.path).files }
        files = files ?? []
    }

    private func act(_ work: @escaping () async throws -> Void) { Task { if await model.attempt(work) { await load() } } }
}
#endif
