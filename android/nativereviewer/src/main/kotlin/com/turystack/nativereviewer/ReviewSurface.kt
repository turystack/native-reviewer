package com.turystack.nativereviewer

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlin.math.abs

/** The screen, still, to be marked: a finger slides over it and what is under it lights up. */
@Composable
internal fun ReviewSurface(state: ReviewState, onClose: () -> Unit) {
    ReviewTheme {
        LaunchedEffect(state) { state.refresh() }
        BackHandler(state.selection != null) { state.selection = null }
        Box(Modifier.fillMaxSize()) {
            StillScreen(state)
            val isLow = (state.frame?.center?.y ?: 0.0) > state.screen.screen.height / 2
            // On the other half of the screen: the tools never cover what is being marked.
            Tools(state, onClose, Modifier.align(if (isLow) Alignment.TopCenter else Alignment.BottomCenter))
            state.panel?.let { panel ->
                BackHandler { state.panel = if (panel is Panel.Detail) Panel.Marks else null }
                Surface(Modifier.fillMaxSize()) {
                    Box(Modifier.safeDrawingPadding()) {
                        when (panel) {
                            is Panel.Composer -> MarkComposer(state, panel.mark)
                            Panel.Marks -> MarkList(state)
                            is Panel.Detail -> MarkDetail(state, panel.item)
                            Panel.Cases -> CaseList(state)
                        }
                    }
                }
            }
        }
        state.failure?.let { message ->
            AlertDialog(
                onDismissRequest = { state.failure = null },
                confirmButton = { TextButton({ state.failure = null }) { Text("OK") } },
                title = { Text("It did not work") },
                text = { Text(message) },
            )
        }
    }
}

@Composable
private fun StillScreen(state: ReviewState) {
    val image = remember(state) { state.image.asImageBitmap() }
    Image(
        image, "The screen, still", contentScale = ContentScale.FillBounds,
        // A finger that starts at the edge is marking, not going back.
        modifier = Modifier.size(state.screen.screen.width.dp, state.screen.screen.height.dp).systemGestureExclusion().pointerInput(state) {
            fun place(offset: Offset) = MarkPoint((offset.x / density).toDouble(), (offset.y / density).toDouble())
            awaitEachGesture {
                val from = place(awaitFirstDown().position)
                state.notice = null
                slide(state, from, from)
                while (true) {
                    val change = awaitPointerEvent().changes.firstOrNull() ?: break
                    if (!change.pressed) break
                    slide(state, from, place(change.position))
                    change.consume()
                }
            }
        },
    )
    state.pins.forEach { pin ->
        Badge(
            pin.number, pin.status, size = 24.dp,
            modifier = Modifier.offset(maxOf(pin.frame.x - 8, 2.0).dp, maxOf(pin.frame.y - 12, 40.0).dp).shadow(3.dp, CircleShape)
                .clickable(onClickLabel = "Open the list") { state.panel = Panel.Marks },
        )
    }
    state.frame?.let { frame ->
        val shape = RoundedCornerShape(4.dp)
        Box(
            Modifier.offset(frame.x.dp, frame.y.dp).size(frame.width.dp, frame.height.dp)
                .background(if (state.mode == Mode.Area) ink.pen.copy(alpha = 0.1f) else Color.Transparent, shape).border(2.dp, ink.pen, shape),
        )
        // Above the place, where the hand does not cover it.
        val top = if (frame.y > 90) frame.y - 26 else minOf(frame.y + frame.height + 6, state.screen.screen.height - 60)
        val left = frame.x.coerceIn(8.0, maxOf(8.0, state.screen.screen.width - 168))
        Text(
            state.label, color = ink.penInk, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelMedium,
            modifier = Modifier.offset(left.dp, top.dp).widthIn(max = (state.screen.screen.width - left - 8).dp).background(ink.pen, shape).padding(horizontal = 6.dp, vertical = 3.dp),
        )
    }
}

private fun slide(state: ReviewState, from: MarkPoint, to: MarkPoint) {
    if (state.mode == Mode.Element) return state.point(to)
    val area = MarkRect(minOf(from.x, to.x), minOf(from.y, to.y), abs(to.x - from.x), abs(to.y - from.y))
    // Smaller than this is a touch, not an area.
    state.selection = Selection.Area(area).takeIf { area.width > 8 && area.height > 8 }
}

/** A word of the bar, small enough for all of them to fit in a line. */
@Composable
private fun Tool(text: String, onClick: () -> Unit, enabled: Boolean = true) =
    TextButton(onClick, enabled = enabled, contentPadding = PaddingValues(horizontal = 10.dp), colors = ButtonDefaults.textButtonColors(contentColor = ink.ink)) { Text(text) }

@Composable
private fun Tools(state: ReviewState, onClose: () -> Unit, modifier: Modifier) {
    Surface(modifier.safeDrawingPadding().padding(8.dp).fillMaxWidth(), RoundedCornerShape(16.dp), ink.paper, ink.ink, shadowElevation = 6.dp, border = BorderStroke(1.dp, ink.line)) {
        Column(Modifier.padding(4.dp)) {
            if (state.selection == null) {
                Row(Modifier.padding(start = 10.dp, end = 10.dp, top = 6.dp)) {
                    state.notice?.let { Text(it, Modifier.weight(1f), fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall) }
                        ?: Small(if (state.mode == Mode.Element) "Slide a finger over the screen" else "Drag an area", Modifier.weight(1f))
                    Text(ReviewWords.marks(state.page?.open ?: 0), fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall)
                    state.page?.check?.takeIf { it > 0 }?.let { Small(" · $it to check") }
                }
                Row(Modifier.padding(horizontal = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Mode.entries.forEach { mode -> FilterChip(state.mode == mode, { state.mode = mode }, { Text(mode.name) }) }
                    Spacer(Modifier.weight(1f))
                    OutlinedButton(
                        { state.panel = Panel.Composer(state.screen.markPage()) }, contentPadding = PaddingValues(horizontal = 14.dp), border = BorderStroke(1.dp, ink.line),
                        colors = ButtonDefaults.outlinedButtonColors(contentColor = ink.ink),
                    ) { Text("Whole page") }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Tool("List", { state.panel = Panel.Marks })
                    state.page?.waitingCases?.let { waiting ->
                        TextButton(
                            { state.panel = Panel.Cases }, Modifier.semantics { contentDescription = "Test cases, $waiting waiting on this screen" },
                            contentPadding = PaddingValues(horizontal = 10.dp), colors = ButtonDefaults.textButtonColors(contentColor = ink.ink),
                        ) {
                            Text("Cases")
                            if (waiting > 0) Badge(waiting, MarkStatus.Open, Modifier.padding(start = 6.dp))
                        }
                    }
                    Tool("Note", { state.panel = Panel.Composer(state.screen.note()) })
                    Tool("Done", state::finish, enabled = state.page?.canFinish == true)
                    Spacer(Modifier.weight(1f))
                    Tool("Exit", onClose)
                }
            } else {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (state.mode == Mode.Element) {
                        Tool("Smaller", { state.selection = state.smaller }, enabled = state.smaller != null)
                        Tool("Larger", { state.selection = state.larger }, enabled = state.larger != null)
                    }
                    Spacer(Modifier.weight(1f))
                    Tool("Cancel", { state.selection = null })
                    Button(state::comment) { Text("Comment") }
                }
            }
        }
    }
}
