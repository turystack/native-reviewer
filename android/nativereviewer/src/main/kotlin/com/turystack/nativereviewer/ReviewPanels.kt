package com.turystack.nativereviewer

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

@Composable
private fun Header(title: String, action: String, onAction: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleLarge)
        TextButton(onAction) { Text(action) }
    }
}

@Composable
private fun Section(title: String) =
    Text(title, Modifier.padding(top = 16.dp, bottom = 4.dp).semantics { heading() }, color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.titleSmall)

@Composable
private fun Small(text: String) = Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)

@Composable
private fun Problem(text: String) = Text(text, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)

/** What to say about a mark, and how far it goes. */
@Composable
internal fun MarkComposer(state: ReviewState, draft: NewMark) {
    var mark by remember(draft) { mutableStateOf(draft) }
    val focus = remember { FocusRequester() }
    val scopes = remember(draft) { state.screen.scopes(draft) }
    LaunchedEffect(draft) { focus.requestFocus() }
    Column(Modifier.fillMaxSize().imePadding().verticalScroll(rememberScrollState())) {
        Header(if (mark.mark == null) "Note" else "Mark", "Cancel") { state.panel = null }
        Column(Modifier.padding(16.dp), Arrangement.spacedBy(12.dp)) {
            Small(ReviewWords.target(mark.element, mark.mark))
            OutlinedTextField(mark.comment, { mark = mark.copy(comment = it) }, Modifier.fillMaxWidth().focusRequester(focus), label = { Text("What should change?") }, minLines = 3)
            if (scopes.size > 1) {
                scopes.forEach { scope ->
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 48.dp).selectable(mark.scope == scope, role = Role.RadioButton) { mark = mark.copy(scope = scope) },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(mark.scope == scope, null)
                        Text(ReviewWords.scope(scope), Modifier.padding(start = 12.dp))
                    }
                }
            }
            Button({ state.save(mark.copy(comment = mark.comment.trim())) }, Modifier.fillMaxWidth(), enabled = mark.comment.isNotBlank() && !state.isBusy) { Text("Save") }
        }
    }
}

private enum class Filter(val label: String, val statuses: Set<MarkStatus>) {
    All("All", MarkStatus.entries.toSet()),
    Open("Open", setOf(MarkStatus.Open, MarkStatus.Reopened)),
    Check("To check", setOf(MarkStatus.Resolved)),
    Approved("Approved", setOf(MarkStatus.Approved)),
}

/** Every mark, by screen, starting with the one that is open. */
@Composable
internal fun MarkList(state: ReviewState) {
    var filter by remember { mutableStateOf(Filter.All) }
    var rounds by remember { mutableStateOf<List<ReviewRound>?>(null) }
    var search by remember { mutableStateOf("") }
    LaunchedEffect(state) {
        rounds = try {
            state.api.rounds()
        } catch (refused: ReviewFailure) {
            state.failure = refused.message
            emptyList()
        }
    }
    val shown = rounds.orEmpty().flatMap { round -> round.marks.map { MarkItem(it, round.round) } }.sortedByDescending { it.mark.number }.filter { item ->
        item.mark.status in filter.statuses && listOf(item.mark.number.toString(), item.mark.comment, item.mark.createdBy.orEmpty()).any { it.contains(search, ignoreCase = true) }
    }
    val (here, others) = shown.partition { it.mark.app == state.screen.app && it.path == state.screen.path }
    val screens = listOf("This screen" to here) + others.groupBy { "${it.mark.app} · ${it.mark.pageTitle}" }.toSortedMap().toList()

    Column(Modifier.fillMaxSize()) {
        Header("Marks", "Close") { state.panel = null }
        LazyColumn(Modifier.padding(horizontal = 16.dp)) {
            item {
                OutlinedTextField(search, { search = it }, Modifier.fillMaxWidth(), label = { Text("Search") }, singleLine = true)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { Filter.entries.forEach { FilterChip(filter == it, { filter = it }, { Text(it.label) }) } }
                rounds.orEmpty().forEach { round ->
                    round.problems.forEach { Problem(it) }
                    round.conflicts.forEach { Problem("$it has a merge conflict.") }
                }
                if (rounds == null) Small("Loading…") else if (shown.isEmpty()) Small("No marks")
            }
            screens.filter { it.second.isNotEmpty() }.forEach { (title, marks) ->
                item { Section(title) }
                items(marks) { item ->
                    Column(Modifier.fillMaxWidth().clickable { state.panel = Panel.Detail(item) }.padding(vertical = 12.dp)) {
                        Text(item.mark.comment, maxLines = 3, overflow = TextOverflow.Ellipsis)
                        Small("${item.mark.number} · ${ReviewWords.status(item.mark.status)} · ${ReviewWords.target(item.mark.element, item.mark.mark)}")
                    }
                    HorizontalDivider()
                }
            }
        }
    }
}

private enum class Writing(val label: String, val action: String) { Reply("Reply", "reply"), Reopen("Reopen", "reopen"), Edit("Edit", "edit") }

/** A mark with its conversation, before and after, and what a person may do with it. */
@Composable
internal fun MarkDetail(state: ReviewState, item: MarkItem) {
    val mark = item.mark
    var isRemoving by remember { mutableStateOf(false) }
    var writing by remember { mutableStateOf<Writing?>(null) }
    fun act(work: suspend () -> Unit) = state.act {
        work()
        state.panel = Panel.Marks
    }

    Column(Modifier.fillMaxSize()) {
        Header("Mark ${mark.number}", "Back") { state.panel = Panel.Marks }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            Small(ReviewWords.target(mark.element, mark.mark))
            Text(mark.comment, Modifier.padding(vertical = 8.dp))
            Small(listOfNotNull(ReviewWords.status(mark.status), ReviewWords.scope(mark.scope), mark.createdBy).joinToString(" · "))
            mark.resolution?.let {
                Section("What was done")
                Text(it.summary)
            }
            mark.screenshot?.let {
                Section("Before")
                Screenshot(state, item.round, it)
            }
            mark.resolution?.screens.orEmpty().forEach {
                Section(listOfNotNull("After", it.title).joinToString(" · "))
                Screenshot(state, item.round, it.screenshot)
            }
            if (mark.messages.isNotEmpty()) Section("Conversation")
            mark.messages.forEach {
                Small(if (it.author == "agent") "Agent" else it.createdBy ?: "Someone")
                Text(it.text, Modifier.padding(bottom = 8.dp))
            }
            Row(Modifier.padding(vertical = 16.dp)) {
                if (mark.status == MarkStatus.Resolved) Button({ act { state.api.change(item.round, mark.id, "approve") } }, enabled = !state.isBusy) { Text("Approve") }
                if (mark.status == MarkStatus.Resolved || mark.status == MarkStatus.Approved) TextButton({ writing = Writing.Reopen }) { Text("Reopen") }
                if (mark.status == MarkStatus.Open || mark.status == MarkStatus.Reopened) {
                    TextButton({ writing = Writing.Reply }) { Text("Reply") }
                    TextButton({ writing = Writing.Edit }) { Text("Edit") }
                }
                TextButton({ isRemoving = true }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            }
        }
    }
    if (isRemoving) {
        AlertDialog(
            onDismissRequest = { isRemoving = false },
            confirmButton = { TextButton({ act { state.api.remove(item.round, mark.id) } }) { Text("Delete", color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ isRemoving = false }) { Text("Cancel") } },
            title = { Text("Delete mark ${mark.number}?") },
        )
    }
    writing?.let { kind ->
        Writer(kind.label, "Comment", if (kind == Writing.Edit) mark.comment else "", { writing = null }) { text ->
            writing = null
            act { state.api.change(item.round, mark.id, kind.action, text, mark.scope.takeIf { kind == Writing.Edit }) }
        }
    }
}

@Composable
private fun Screenshot(state: ReviewState, round: String, name: String) {
    val picture by produceState<Bitmap?>(null, round, name) {
        value = try {
            state.api.screenshot(round, name)
        } catch (_: ReviewFailure) {
            null
        }
    }
    picture?.let { Image(it.asImageBitmap(), name, Modifier.fillMaxWidth().heightIn(max = 520.dp)) }
}

@Composable
private fun Writer(title: String, label: String, start: String, onCancel: () -> Unit, onSave: (String) -> Unit) {
    var text by remember { mutableStateOf(start) }
    AlertDialog(
        onDismissRequest = onCancel,
        confirmButton = { TextButton({ onSave(text.trim()) }, enabled = text.isNotBlank()) { Text("Save") } },
        dismissButton = { TextButton(onCancel) { Text("Cancel") } },
        title = { Text(title) },
        text = { OutlinedTextField(text, { text = it }, label = { Text(label) }) },
    )
}

/** What the screen does in each situation, for a person to answer before the tests are written. */
@Composable
internal fun CaseList(state: ReviewState) {
    var files by remember { mutableStateOf<List<CaseFile>?>(null) }
    var isAdding by remember { mutableStateOf(false) }
    var isWhole by remember { mutableStateOf(false) }
    var wrong by remember { mutableStateOf<Pair<String, ReviewCase>?>(null) }
    suspend fun load() {
        files = state.api.cases(state.screen.app, state.screen.path)
    }
    fun act(work: suspend () -> Unit) = state.act {
        work()
        load()
    }
    LaunchedEffect(state) {
        try {
            load()
        } catch (refused: ReviewFailure) {
            state.failure = refused.message
            files = emptyList()
        }
    }
    val asked = files.orEmpty().flatMap { file -> file.cases.filter { isWhole || it.onScreen }.map { file.file to it } }
    val (defaults, decisions) = asked.partition { it.second.kind == "default" }
    // A missing case goes with the others of its screen.
    val file = files.orEmpty().firstOrNull { file -> file.cases.any { it.onScreen } }?.file

    Column(Modifier.fillMaxSize()) {
        Header("Test cases", "Close") { state.panel = null }
        LazyColumn(Modifier.padding(horizontal = 16.dp)) {
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(!isWhole, { isWhole = false }, { Text("This screen") })
                    FilterChip(isWhole, { isWhole = true }, { Text("Whole project") })
                }
                files.orEmpty().forEach { each ->
                    each.problems.forEach { Problem(it) }
                    if (each.conflict) Problem("${each.file} has a merge conflict.")
                }
                if (files == null) Small("Loading…") else if (asked.isEmpty()) Small("No test cases here")
            }
            decisions.groupBy { it.second.group }.forEach { (group, cases) ->
                item { Section(group) }
                items(cases) { (owner, case) ->
                    CaseWords(case)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(case.status == "right", { act { state.api.answer(owner, case, null) } }, { Text("Right") }, enabled = !state.isBusy)
                        FilterChip(case.status == "wrong", { wrong = owner to case }, { Text("Wrong") }, enabled = !state.isBusy)
                    }
                    HorizontalDivider()
                }
            }
            if (defaults.isNotEmpty()) item { Section("Covered by default") }
            items(defaults) { (_, case) -> CaseWords(case) }
            if (file != null && !isWhole) item { TextButton({ isAdding = true }) { Text("Add a missing case") } }
        }
    }
    wrong?.let { (owner, case) ->
        Writer("What is wrong?", "What should happen", "", { wrong = null }) { text ->
            wrong = null
            act { state.api.answer(owner, case, text) }
        }
    }
    if (isAdding && file != null) {
        Writer("A missing case", "In your own words", "", { isAdding = false }) { text ->
            isAdding = false
            act { state.api.addCase(file, state.screen.path, text) }
        }
    }
}

@Composable
private fun CaseWords(case: ReviewCase) {
    Column(Modifier.padding(vertical = 8.dp)) {
        Text(case.given)
        if (case.then.isNotEmpty()) Text(case.then, color = MaterialTheme.colorScheme.onSurfaceVariant)
        case.messages.forEach { Small(it.text) }
    }
}
