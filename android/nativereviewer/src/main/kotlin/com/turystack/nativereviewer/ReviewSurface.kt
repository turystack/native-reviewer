package com.turystack.nativereviewer

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlin.math.abs

/** The screen, still, to be marked: a finger slides over it and what is under it lights up. */
@Composable
internal fun ReviewSurface(state: ReviewState, onClose: () -> Unit) {
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
        LaunchedEffect(state) { state.refresh() }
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
        modifier = Modifier.size(state.screen.screen.width.dp, state.screen.screen.height.dp).pointerInput(state) {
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
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.12f)))
    state.pins.forEach { pin ->
        Text(
            "${pin.number}", color = Color.White, style = MaterialTheme.typography.labelMedium,
            modifier = Modifier.offset(maxOf(pin.frame.x - 8, 2.0).dp, maxOf(pin.frame.y - 12, 40.0).dp)
                .background(if (pin.status == MarkStatus.Resolved) Color(0xFF1B7F3B) else Color(0xFFC62828), CircleShape)
                .clickable(onClickLabel = "Open the list") { state.panel = Panel.Marks }.padding(horizontal = 8.dp, vertical = 4.dp),
        )
    }
    state.frame?.let { frame ->
        Box(
            Modifier.offset(frame.x.dp, frame.y.dp).size(frame.width.dp, frame.height.dp)
                .background(Color.Red.copy(alpha = 0.08f), RoundedCornerShape(4.dp)).border(2.dp, Color.Red, RoundedCornerShape(4.dp)),
        )
        // Above the place, where the hand does not cover it.
        val top = if (frame.y > 90) frame.y - 34 else minOf(frame.y + frame.height + 8, state.screen.screen.height - 60)
        Text(
            state.label, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelMedium,
            modifier = Modifier.offset(8.dp, top.dp).padding(end = 16.dp).background(Color(0xFFC62828), RoundedCornerShape(6.dp)).padding(horizontal = 8.dp, vertical = 5.dp),
        )
    }
}

private fun slide(state: ReviewState, from: MarkPoint, to: MarkPoint) {
    if (state.mode == Mode.Element) return state.point(to)
    val area = MarkRect(minOf(from.x, to.x), minOf(from.y, to.y), abs(to.x - from.x), abs(to.y - from.y))
    // Smaller than this is a touch, not an area.
    state.selection = Selection.Area(area).takeIf { area.width > 8 && area.height > 8 }
}

@Composable
private fun Tools(state: ReviewState, onClose: () -> Unit, modifier: Modifier) {
    Surface(modifier.safeDrawingPadding().padding(12.dp).fillMaxWidth(), shape = RoundedCornerShape(20.dp), shadowElevation = 6.dp) {
        Column(Modifier.padding(12.dp), Arrangement.spacedBy(6.dp)) {
            state.notice?.let { Text(it, style = MaterialTheme.typography.labelLarge) }
            if (state.selection == null) {
                Text(
                    if (state.mode == Mode.Element) "Slide a finger over the screen" else "Drag an area",
                    color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Mode.entries.forEach { mode -> FilterChip(state.mode == mode, { state.mode = mode }, { Text(mode.name) }) }
                    TextButton({ state.panel = Panel.Composer(state.screen.markPage()) }) { Text("Whole page") }
                }
                Row {
                    More(state)
                    Spacer(Modifier.weight(1f))
                    TextButton(onClose) { Text("Close") }
                }
            } else {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (state.mode == Mode.Element) {
                        TextButton({ state.selection = state.smaller }, enabled = state.smaller != null) { Text("Smaller") }
                        TextButton({ state.selection = state.larger }, enabled = state.larger != null) { Text("Larger") }
                    }
                    Spacer(Modifier.weight(1f))
                    TextButton({ state.selection = null }) { Text("Cancel") }
                    Button(state::comment) { Text("Comment") }
                }
            }
        }
    }
}

@Composable
private fun More(state: ReviewState) {
    var isOpen by remember { mutableStateOf(false) }
    fun count(value: Int) = if (value > 0) " ($value)" else ""

    @Composable
    fun Item(text: String, onClick: () -> Unit) = DropdownMenuItem({ Text(text) }, {
        isOpen = false
        onClick()
    })

    Box {
        TextButton({ isOpen = true }) { Text("More") }
        DropdownMenu(isOpen, { isOpen = false }) {
            Item("Note") { state.panel = Panel.Composer(state.screen.note()) }
            Item("List" + count(state.page?.let { it.open + it.check } ?: 0)) { state.panel = Panel.Marks }
            state.page?.waitingCases?.let { waiting -> Item("Test cases" + count(waiting)) { state.panel = Panel.Cases } }
            if (state.page?.canFinish == true) Item("Done") { state.finish() }
        }
    }
}
