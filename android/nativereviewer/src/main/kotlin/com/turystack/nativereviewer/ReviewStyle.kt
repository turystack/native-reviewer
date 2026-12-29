package com.turystack.nativereviewer

import android.graphics.Bitmap
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** The colors of react-reviewer. */
internal class Ink(
    val ink: Color,
    val soft: Color,
    val line: Color,
    val paper: Color,
    val tray: Color,
    val wash: Color,
    val pen: Color,
    val penInk: Color,
    val penWash: Color,
    val done: Color,
    val doneInk: Color,
    val doneWash: Color,
    val alert: Color,
    val alertWash: Color,
)

internal val LightInk = Ink(
    ink = Color(0xFF1B1B1D), soft = Color(0xFF5B5B62), line = Color(0x1F141419), paper = Color(0xFFFFFFFF), tray = Color(0xFFF4F4F5), wash = Color(0xFFEBEBEE),
    pen = Color(0xFF1C8235), penInk = Color(0xFFFFFFFF), penWash = Color(0xFFE2F1E6), done = Color(0xFF7333CC), doneInk = Color(0xFFFFFFFF),
    doneWash = Color(0xFFEEE6FA), alert = Color(0xFFB42318), alertWash = Color(0xFFFCEAE8),
)

internal val DarkInk = Ink(
    ink = Color(0xFFEDEDEF), soft = Color(0xFFABABB2), line = Color(0x1FFFFFFF), paper = Color(0xFF252528), tray = Color(0xFF1A1A1C), wash = Color(0xFF333337),
    pen = Color(0xFF28BD4D), penInk = Color(0xFF06210F), penWash = Color(0xFF1D3A26), done = Color(0xFFB98CF2), doneInk = Color(0xFF1B0A33),
    doneWash = Color(0xFF35264D), alert = Color(0xFFFF9A8F), alertWash = Color(0xFF44231F),
)

/** On a screenshot, which is the same for whoever opens it. */
internal val OUTLINE = LightInk.pen.toArgb()

internal val ink: Ink @Composable get() = if (isSystemInDarkTheme()) DarkInk else LightInk

@Composable
internal fun ReviewTheme(content: @Composable () -> Unit) {
    val ink = ink
    val scheme = (if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()).copy(
        primary = ink.pen, onPrimary = ink.penInk, primaryContainer = ink.penWash, onPrimaryContainer = ink.pen,
        secondaryContainer = ink.wash, onSecondaryContainer = ink.ink, tertiary = ink.done, onTertiary = ink.doneInk,
        background = ink.tray, onBackground = ink.ink, surface = ink.tray, onSurface = ink.ink, onSurfaceVariant = ink.soft,
        surfaceContainerLowest = ink.paper, surfaceContainerLow = ink.paper, surfaceContainer = ink.paper, surfaceContainerHigh = ink.paper,
        surfaceContainerHighest = ink.paper, outline = ink.soft, outlineVariant = ink.line, error = ink.alert, surfaceTint = ink.paper,
    )
    MaterialTheme(colorScheme = scheme, content = content)
}

/** The drawings of react-reviewer. */
internal object Icons {
    val Agent = drawing("M5 5.5h14v13H5zM8.5 10l2.5 2-2.5 2M13 14h2.5")
    val Back = drawing("M9 8L5 12l4 4M5 12h10a4 4 0 0 1 0 8h-2")
    val Check = drawing("M5 12.5l4.5 4.5L19 7.5")
    val Close = drawing("M6 6l12 12M18 6L6 18")
    val Down = drawing("M6 9l6 6 6-6")
    val Edit = drawing("M4.5 19.5l1-4L16 5l3 3L8.5 18.5l-4 1z")
    val Left = drawing("M15 6l-6 6 6 6")
    val Note = drawing("M5 4h14v11l-5 5H5zM14 20v-5h5")
    val Person = drawing("M12 11.5a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zM5.5 19.5c.6-3.4 3.2-5 6.5-5s5.9 1.6 6.5 5")
    val Right = drawing("M9 6l6 6-6 6")
    val Search = drawing("M10.5 17a6.5 6.5 0 1 0 0-13 6.5 6.5 0 0 0 0 13zM20 20l-4.8-4.8")
    val Trash = drawing("M4 7h16M9 7V4.5h6V7M6.5 7l1 12.5h9l1-12.5")

    private fun drawing(path: String): ImageVector = ImageVector.Builder(defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .addPath(addPathNodes(path), stroke = SolidColor(Color.Black), strokeLineWidth = 1.75f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round).build()
}

/** The number and how the mark stands, in one: by color, and by a drawing too. */
@Composable
internal fun Badge(number: Int, status: MarkStatus, modifier: Modifier = Modifier, size: Dp = 20.dp) {
    val (content, back) = when (status) {
        MarkStatus.Open, MarkStatus.Reopened -> ink.penInk to ink.pen
        MarkStatus.Resolved -> ink.doneInk to ink.done
        MarkStatus.Approved -> ink.done to ink.doneWash
    }
    Row(
        modifier.clearAndSetSemantics { contentDescription = "Mark $number, ${ReviewWords.status(status).lowercase()}" }.border(2.dp, ink.paper, CircleShape).padding(1.dp)
            .background(back, CircleShape).heightIn(min = size).widthIn(min = size).padding(horizontal = 6.dp),
        Arrangement.spacedBy(2.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
    ) {
        if (status == MarkStatus.Approved) Icon(Icons.Check, null, Modifier.size(11.dp), content)
        if (status == MarkStatus.Reopened) Icon(Icons.Back, null, Modifier.size(11.dp), content)
        Text("$number", color = content, fontWeight = FontWeight.Bold, style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
internal fun ReviewCard(modifier: Modifier = Modifier, onClick: (() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    val border = BorderStroke(1.dp, ink.line)
    if (onClick == null) Surface(modifier.fillMaxWidth(), shape, ink.paper, ink.ink, border = border) { Column(content = content) }
    else Surface(onClick, modifier.fillMaxWidth(), shape = shape, color = ink.paper, contentColor = ink.ink, border = border) { Column(content = content) }
}

@Composable
internal fun Small(text: String, modifier: Modifier = Modifier, maxLines: Int = Int.MAX_VALUE) =
    Text(text, modifier, color = ink.soft, maxLines = maxLines, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)

/** A conversation: people in a filled circle, the agent in a square. */
@Composable
internal fun Talk(said: List<Said>, modifier: Modifier = Modifier) {
    Column(modifier, Arrangement.spacedBy(12.dp)) {
        said.forEach { item ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.size(24.dp).background(if (item.isAgent) ink.wash else ink.ink, if (item.isAgent) RoundedCornerShape(7.dp) else CircleShape), Alignment.Center) {
                    Icon(if (item.isAgent) Icons.Agent else Icons.Person, null, Modifier.size(14.dp), if (item.isAgent) ink.soft else ink.paper)
                }
                Column {
                    Row(Modifier.heightIn(min = 24.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                        Text(item.name, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall)
                        Small(ReviewWords.day(item.at))
                    }
                    Text(item.text, style = MaterialTheme.typography.bodyMedium)
                }
            }
        }
    }
}

/** A place to write, on paper. */
@Composable
internal fun ReviewField(text: String, onText: (String) -> Unit, label: String, modifier: Modifier = Modifier, isSearch: Boolean = false, minLines: Int = 1) {
    OutlinedTextField(
        text, onText, modifier.fillMaxWidth(), placeholder = { Text(label) }, minLines = minLines, singleLine = isSearch, shape = RoundedCornerShape(8.dp),
        leadingIcon = if (isSearch) ({ Icon(Icons.Search, null, Modifier.size(18.dp)) }) else null, textStyle = MaterialTheme.typography.bodyMedium.copy(LocalContentColor.current),
        colors = OutlinedTextFieldDefaults.colors(focusedContainerColor = ink.paper, unfocusedContainerColor = ink.paper, unfocusedBorderColor = ink.line),
    )
}

@Composable
internal fun Screenshot(state: ReviewState, round: String, name: String, modifier: Modifier, scale: ContentScale) {
    val picture by produceState<Bitmap?>(null, round, name) {
        value = try {
            state.api.screenshot(round, name)
        } catch (_: ReviewFailure) {
            null
        }
    }
    picture?.let { Image(it.asImageBitmap(), null, modifier.clip(RoundedCornerShape(6.dp)), contentScale = scale) }
}
