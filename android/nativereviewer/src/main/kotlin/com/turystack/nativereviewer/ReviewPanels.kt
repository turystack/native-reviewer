package com.turystack.nativereviewer

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

@Composable
private fun Action(icon: ImageVector, label: String, onClick: () -> Unit) = IconButton(onClick) { Icon(icon, label, Modifier.size(20.dp), ink.soft) }

@Composable
private fun Header(title: String, icon: ImageVector, label: String, onLeave: () -> Unit, actions: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Action(icon, label, onLeave)
        Text(title, Modifier.weight(1f).semantics { heading() }, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.titleMedium)
        actions()
    }
}

/** The name of what comes under it. */
@Composable
private fun Group(title: String, detail: String = "", count: Int? = null) {
    Row(Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 12.dp).semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Text(title, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall)
        Small(detail, Modifier.weight(1f), maxLines = 1)
        count?.let { Small("$it") }
    }
}

@Composable
private fun Problem(text: String) = Text(text, color = ink.alert, style = MaterialTheme.typography.bodySmall)

@Composable
private fun Empty(text: String) =
    Text(text, Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 48.dp), color = ink.soft, textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)

@Composable
private fun Quiet(text: String, onClick: () -> Unit, enabled: Boolean = true) =
    OutlinedButton(onClick, enabled = enabled, border = BorderStroke(1.dp, ink.line), colors = ButtonDefaults.outlinedButtonColors(contentColor = ink.ink)) { Text(text) }

/** What to say about a mark, and how far it goes. */
@Composable
internal fun MarkComposer(state: ReviewState, draft: NewMark) {
    var mark by remember(draft) { mutableStateOf(draft) }
    val focus = remember { FocusRequester() }
    val scopes = remember(draft) { state.screen.scopes(draft) }
    LaunchedEffect(draft) { focus.requestFocus() }
    Column(Modifier.fillMaxSize().imePadding()) {
        Header(if (mark.mark == null) "New note" else "New mark", Icons.Close, "Cancel", { state.panel = null }) {
            Button({ state.save(mark.copy(comment = mark.comment.trim())) }, Modifier.padding(end = 8.dp), enabled = mark.comment.isNotBlank() && !state.isBusy) {
                Text(if (state.isBusy) "Saving…" else "Save")
            }
        }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), Arrangement.spacedBy(16.dp)) {
            Text(ReviewWords.target(mark.element, mark.mark), fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyMedium)
            ReviewField(
                mark.comment, { mark = mark.copy(comment = it) }, if (mark.mark == null) "What applies to the whole product?" else "What about this?",
                Modifier.focusRequester(focus), minLines = 4,
            )
            if (scopes.size > 1) {
                Column {
                    Small("Applies to")
                    scopes.forEach { scope -> Choice(scope, mark.scope == scope) { mark = mark.copy(scope = scope) } }
                }
            }
        }
    }
}

@Composable
private fun Choice(scope: MarkScope, isChosen: Boolean, onChoose: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).selectable(isChosen, role = Role.RadioButton, onClick = onChoose), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        RadioButton(isChosen, null)
        Column {
            Text(if (scope is MarkScope.Component) "Everywhere this component is used" else "Only here", style = MaterialTheme.typography.bodyMedium)
            if (scope is MarkScope.Component) Small("${scope.name} · ${scope.matches} on this screen")
        }
    }
}

private enum class Filter(val label: String, val statuses: Set<MarkStatus>, val empty: String) {
    Open("Open", setOf(MarkStatus.Open, MarkStatus.Reopened), "No open marks. Slide a finger over the screen to make one."),
    Check("To check", setOf(MarkStatus.Resolved), "Nothing to check. A mark comes here when your agent resolves it."),
    Approved("Approved", setOf(MarkStatus.Approved), "Nothing approved yet. A mark comes here after you check it."),
    All("All", MarkStatus.entries.toSet(), "No marks yet. Slide a finger over the screen and comment on what you find."),
}

/** Every mark, by screen, starting with the one that is open. */
@Composable
internal fun MarkList(state: ReviewState) {
    var filter by remember { mutableStateOf(Filter.All) }
    var rounds by remember { mutableStateOf<List<ReviewRound>?>(null) }
    var search by remember { mutableStateOf("") }
    LaunchedEffect(state) {
        val read = try {
            state.api.rounds()
        } catch (refused: ReviewFailure) {
            state.failure = refused.message
            emptyList()
        }
        // The first with work to do.
        filter = listOf(Filter.Check, Filter.Open).firstOrNull { each -> read.any { round -> round.marks.any { it.status in each.statuses } } } ?: Filter.All
        rounds = read
    }
    val found = rounds.orEmpty().flatMap { round -> round.marks.map { MarkItem(it, round.round) } }.sortedByDescending { it.mark.number }.filter { item ->
        val mark = item.mark
        listOf("${mark.number}", mark.comment, mark.createdBy.orEmpty(), mark.pageTitle, item.path, ReviewWords.target(mark.element, mark.mark)).any { it.contains(search, ignoreCase = true) }
    }
    val here = "${state.screen.app} ${state.screen.path}"
    // First the screen that is open, then the notes, which are of no screen.
    val groups = found.filter { it.mark.status in filter.statuses }.groupBy { if (it.mark.mark == null) "" else "${it.mark.app} ${it.path}" }.toList()
        .sortedBy { (id) -> if (id == here) 0 else if (id.isEmpty()) 1 else 2 }

    Column(Modifier.fillMaxSize()) {
        Header("Marks", Icons.Close, "Close", { state.panel = null })
        LazyColumn(contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                ReviewField(search, { search = it }, "Search", isSearch = true)
                Row(Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp), Arrangement.spacedBy(6.dp)) {
                    Filter.entries.forEach { each -> FilterChip(filter == each, { filter = each }, { Text("${each.label} ${found.count { it.mark.status in each.statuses }}") }) }
                }
                rounds.orEmpty().forEach { round ->
                    round.problems.forEach { Problem(it) }
                    round.conflicts.forEach { Problem("$it has a merge conflict.") }
                }
                if (rounds == null) Empty("Loading…") else if (groups.isEmpty()) Empty(if (search.isEmpty()) filter.empty else "No marks with “$search”.")
            }
            groups.forEach { (id, marks) ->
                item { Group(if (id.isEmpty()) "General notes" else marks.first().mark.pageTitle, if (id.isEmpty()) "" else marks.first().path, marks.size) }
                items(marks) { MarkCard(state, it) }
            }
        }
    }
}

/** A mark in the list: what was marked, what was said, and how it stands. */
@Composable
private fun MarkCard(state: ReviewState, item: MarkItem) {
    val mark = item.mark
    ReviewCard(onClick = { state.panel = Panel.Detail(item) }) {
        Row(Modifier.padding(8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Box(Modifier.size(88.dp, 72.dp).background(ink.wash, RoundedCornerShape(6.dp)).border(1.dp, ink.line, RoundedCornerShape(6.dp))) {
                (mark.crop ?: mark.screenshot)?.let { Screenshot(state, item.round, it, Modifier.fillMaxSize(), ContentScale.Crop) }
                    ?: Icon(Icons.Note, null, Modifier.align(Alignment.Center).size(20.dp), ink.soft)
                Badge(mark.number, mark.status, Modifier.padding(4.dp))
            }
            Column(Modifier.weight(1f).heightIn(min = 72.dp), Arrangement.SpaceBetween) {
                Text(mark.comment, maxLines = 2, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium)
                Row(Modifier.heightIn(min = 28.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Small((mark.scope as? MarkScope.Component)?.let { "Every ${it.name}" } ?: ReviewWords.target(mark.element, mark.mark), Modifier.weight(1f, fill = false), maxLines = 1)
                    Small(ReviewWords.day(mark.createdAt), maxLines = 1)
                    mark.createdBy?.let { Small(it.substringBefore(" "), maxLines = 1) }
                    if (mark.status == MarkStatus.Resolved) {
                        Text(
                            "Check", Modifier.background(ink.doneWash, RoundedCornerShape(7.dp)).padding(horizontal = 10.dp, vertical = 5.dp), color = ink.done,
                            fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
            Icon(Icons.Right, null, Modifier.size(16.dp), ink.soft)
        }
    }
}

/** A mark with its conversation, before and after, and what a person may do with it. */
@Composable
internal fun MarkDetail(state: ReviewState, item: MarkItem) {
    val mark = item.mark
    val isOpen = mark.status == MarkStatus.Open || mark.status == MarkStatus.Reopened
    val talk = remember(mark) { mark.talk() }
    var isEditing by remember { mutableStateOf(false) }
    var isRemoving by remember { mutableStateOf(false) }
    var text by remember { mutableStateOf("") }
    fun act(work: suspend () -> Unit) = state.act {
        work()
        state.panel = Panel.Marks
    }

    Column(Modifier.fillMaxSize().imePadding()) {
        Header("Mark ${mark.number}", Icons.Left, "Back", { state.panel = Panel.Marks }) {
            if (isOpen) Action(Icons.Edit, "Edit") { isEditing = true }
            Action(Icons.Trash, "Delete") { isRemoving = true }
        }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), Arrangement.spacedBy(16.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Badge(mark.number, mark.status)
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(mark.comment, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyLarge)
                    val reach = (mark.scope as? MarkScope.Component)?.let { "Everywhere ${it.name} is used" }
                    Small(listOfNotNull(ReviewWords.target(mark.element, mark.mark), reach, ReviewWords.day(mark.createdAt), mark.createdBy).joinToString(" · "))
                }
            }
            if (talk.isNotEmpty()) ReviewCard { Talk(talk, Modifier.padding(12.dp)) }
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                ReviewField(text, { text = it }, if (isOpen) "Your reply" else "What is still missing?", minLines = 2)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    val canSend = text.isNotBlank() && !state.isBusy
                    if (isOpen) Button({ act { state.api.change(item.round, mark.id, "reply", text.trim()) } }, enabled = canSend) { Text("Reply") }
                    else Quiet("Reopen", { act { state.api.change(item.round, mark.id, "reopen", text.trim()) } }, canSend)
                    if (mark.status == MarkStatus.Resolved) {
                        Button(
                            { act { state.api.change(item.round, mark.id, "approve") } }, enabled = !state.isBusy,
                            colors = ButtonDefaults.buttonColors(containerColor = ink.done, contentColor = ink.doneInk),
                        ) { Text("Approve") }
                    }
                }
            }
            mark.screenshot?.let { Figure(state, item.round, "Before", it) }
            mark.resolution?.screens.orEmpty().forEach { Figure(state, item.round, listOfNotNull("After", it.title).joinToString(", "), it.screenshot) }
        }
    }
    if (isRemoving) {
        AlertDialog(
            onDismissRequest = { isRemoving = false },
            confirmButton = { TextButton({ act { state.api.remove(item.round, mark.id) } }) { Text("Really delete", color = ink.alert) } },
            dismissButton = { TextButton({ isRemoving = false }) { Text("Keep") } },
            title = { Text("Delete this mark?") },
        )
    }
    if (isEditing) {
        var comment by remember { mutableStateOf(mark.comment) }
        AlertDialog(
            onDismissRequest = { isEditing = false },
            confirmButton = {
                TextButton({
                    isEditing = false
                    act { state.api.change(item.round, mark.id, "edit", comment.trim(), mark.scope) }
                }, enabled = comment.isNotBlank()) { Text("Save") }
            },
            dismissButton = { TextButton({ isEditing = false }) { Text("Cancel") } },
            title = { Text("Edit mark") },
            text = { ReviewField(comment, { comment = it }, "What about this?", minLines = 3) },
        )
    }
}

@Composable
private fun Figure(state: ReviewState, round: String, title: String, name: String) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall)
        Screenshot(state, round, name, Modifier.fillMaxWidth().border(1.dp, ink.line, RoundedCornerShape(6.dp)), ContentScale.FillWidth)
    }
}

/** A field with its two buttons, where the answer goes. */
@Composable
private fun Writer(label: String, save: String, onCancel: () -> Unit, onSave: (String) -> Unit) {
    var text by remember { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    Column(horizontalAlignment = Alignment.End) {
        ReviewField(text, { text = it }, label, Modifier.focusRequester(focus), minLines = 2)
        Row {
            TextButton(onCancel, colors = ButtonDefaults.textButtonColors(contentColor = ink.ink)) { Text("Cancel") }
            Button({ onSave(text.trim()) }, enabled = text.isNotBlank()) { Text(save) }
        }
    }
}

/** What the screen does in each situation, for a person to answer before the tests are written. */
@Composable
internal fun CaseList(state: ReviewState) {
    var files by remember { mutableStateOf<List<CaseFile>?>(null) }
    var isAdding by remember { mutableStateOf(false) }
    var isExpanded by remember { mutableStateOf(false) }
    var isWhole by remember { mutableStateOf(false) }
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
    val all = files.orEmpty().flatMap { file -> file.cases.map { file.file to it } }
    val asked = all.filter { isWhole || it.second.onScreen }
    val (rules, decisions) = asked.partition { it.second.kind == "default" }
    // A missing case goes with the others of its screen.
    val file = files.orEmpty().firstOrNull { file -> file.cases.any { it.onScreen } }?.file

    Column(Modifier.fillMaxSize().imePadding()) {
        Header("Test cases", Icons.Close, "Close", { state.panel = null })
        LazyColumn(contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                // With every case on this screen, the two would show the same.
                if (all.any { !it.second.onScreen }) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(!isWhole, { isWhole = false }, { Text("This screen") })
                        FilterChip(isWhole, { isWhole = true }, { Text("Whole project") })
                    }
                }
                files.orEmpty().forEach { each ->
                    each.problems.forEach { Problem(it) }
                    if (each.conflict) Problem("${each.file} has a merge conflict.")
                }
                if (files == null) Empty("Loading…") else if (asked.isEmpty()) Empty("No test cases for this screen.")
                else Small(asked.count { it.second.isWaiting }.let { if (it > 0) "$it waiting" else "All answered" }, Modifier.padding(horizontal = 4.dp))
            }
            decisions.groupBy { it.second.group }.forEach { (group, cases) ->
                item { Group(group) }
                items(cases, { (owner, case) -> "$owner/${case.id}" }) { (owner, case) -> CaseCard(state, owner, case, ::act) }
            }
            if (rules.isNotEmpty()) {
                item {
                    TextButton({ isExpanded = !isExpanded }, colors = ButtonDefaults.textButtonColors(contentColor = ink.soft)) {
                        Icon(if (isExpanded) Icons.Down else Icons.Right, null, Modifier.size(16.dp))
                        Text("Covered by default ${rules.size}", Modifier.padding(start = 6.dp))
                    }
                }
                if (isExpanded) items(rules) { (owner, case) -> CaseCard(state, owner, case, ::act) }
            }
            if (file != null && !isWhole) {
                item {
                    if (isAdding) {
                        Writer("What should happen, and when?", "Add", { isAdding = false }) { text ->
                            act {
                                state.api.addCase(file, state.screen.path, text)
                                isAdding = false
                            }
                        }
                    } else Quiet("Add a missing case", { isAdding = true })
                }
            }
        }
    }
}

@Composable
private fun CaseCard(state: ReviewState, owner: String, case: ReviewCase, act: (suspend () -> Unit) -> Unit) {
    var isRemoving by remember { mutableStateOf(false) }
    var isWriting by remember { mutableStateOf(false) }
    val isUnwritten = case.then.isEmpty()
    ReviewCard {
        Column(Modifier.padding(start = 12.dp, end = 8.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    if (!isUnwritten) Small(case.given)
                    Text(if (isUnwritten) case.given else case.then, fontWeight = if (case.isWaiting) FontWeight.Medium else null, style = MaterialTheme.typography.bodyMedium)
                }
                if (case.kind == "decision" && !isWriting) {
                    if (isUnwritten) {
                        TextButton({ if (isRemoving) act { state.api.removeCase(owner, case.id) } else isRemoving = true }, enabled = !state.isBusy) {
                            Text(if (isRemoving) "Really delete" else "Delete", color = if (isRemoving) ink.alert else ink.ink)
                        }
                    } else {
                        Column {
                            Answer("Right", case.status == "right", ink.pen, ink.penWash) { act { state.api.answer(owner, case, null) } }
                            Answer("Wrong", case.status == "wrong", ink.alert, ink.alertWash) { isWriting = true }
                        }
                    }
                }
            }
            if (case.status == "right") case.answeredBy?.let { Small("$it, ${ReviewWords.day(case.answeredAt)}") }
            if (isUnwritten) Small("Added by ${case.answeredBy ?: "you"}. Your agent still has to write it.")
            if (case.messages.isNotEmpty()) {
                HorizontalDivider(color = ink.line)
                Talk(case.messages.map { it.said() })
            }
            if (isWriting) {
                Writer("What is wrong?", "Save", { isWriting = false }) { text ->
                    act {
                        state.api.answer(owner, case, text)
                        isWriting = false
                    }
                }
            }
        }
    }
}

@Composable
private fun Answer(text: String, isOn: Boolean, color: Color, wash: Color, onClick: () -> Unit) {
    Box(Modifier.heightIn(min = 40.dp).widthIn(min = 64.dp).clip(RoundedCornerShape(8.dp)).selectable(isOn, role = Role.RadioButton, onClick = onClick), Alignment.Center) {
        Text(
            text, Modifier.background(if (isOn) wash else Color.Transparent, RoundedCornerShape(7.dp)).padding(horizontal = 10.dp, vertical = 6.dp),
            color = if (isOn) color else ink.soft, fontWeight = if (isOn) FontWeight.SemiBold else null, style = MaterialTheme.typography.bodySmall,
        )
    }
}
