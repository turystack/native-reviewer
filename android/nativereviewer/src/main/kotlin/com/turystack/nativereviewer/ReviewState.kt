package com.turystack.nativereviewer

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.Build
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal sealed interface Selection {
    data class Element(val index: Int, val point: MarkPoint) : Selection

    data class Area(val area: MarkRect) : Selection
}

internal enum class Mode { Element, Area }

internal data class MarkItem(val mark: Mark, val round: String) {
    /** What is after the platform in `shop://android/orders`. */
    val path: String get() = "/" + mark.url.substringAfter("://").substringAfter("/", "").substringBefore("?")
}

/** What is open over the still screen. */
internal sealed interface Panel {
    data class Composer(val mark: NewMark) : Panel

    data object Marks : Panel

    data class Detail(val item: MarkItem) : Panel

    data object Cases : Panel
}

internal data class Pin(val number: Int, val status: MarkStatus, val frame: MarkRect)

internal class ReviewState(val api: ReviewApi, reading: Reading, private val scope: CoroutineScope) {
    val image: Bitmap = reading.image
    val screen: ReviewScreen = reading.screen

    var failure by mutableStateOf<String?>(null)
    var isBusy by mutableStateOf(false)
        private set
    var mode by mutableStateOf(Mode.Element)
    var notice by mutableStateOf<String?>(null)
    var page by mutableStateOf<PageState?>(null)
        private set
    var panel by mutableStateOf<Panel?>(null)
    var selection by mutableStateOf<Selection?>(null)

    val frame: MarkRect?
        get() = when (val selection = selection) {
            is Selection.Element -> screen.tree.nodes[selection.index].node.frame
            is Selection.Area -> selection.area
            null -> null
        }

    val label: String
        get() = when (val selection = selection) {
            is Selection.Element -> screen.mark(selection.index, selection.point).let { mark ->
                listOfNotNull(ReviewWords.target(mark.element, mark.mark), mark.components.firstOrNull()).joinToString(" · ")
            }
            is Selection.Area -> "Area of the screen"
            null -> ""
        }

    /** The marks of this screen that are still in play, where their element is now. */
    val pins: List<Pin>
        get() = page?.entries.orEmpty().mapNotNull { entry ->
            val index = entry.element?.let(screen.tree::locate) ?: return@mapNotNull null
            val frame = screen.tree.nodes[index].node.frame
            val area = entry.mark?.areaInElement
            Pin(entry.number, entry.status, area?.copy(x = frame.x + area.x, y = frame.y + area.y) ?: frame)
        }

    fun point(point: MarkPoint) {
        screen.tree.target(point)?.let { selection = Selection.Element(it, point) }
    }

    val larger: Selection? get() = (selection as? Selection.Element)?.let { from -> screen.tree.larger(from.index)?.let { from.copy(index = it) } }

    val smaller: Selection? get() = (selection as? Selection.Element)?.let { from -> screen.tree.smaller(from.index, from.point)?.let { from.copy(index = it) } }

    fun comment() {
        panel = Panel.Composer(
            when (val selection = selection) {
                is Selection.Element -> screen.mark(selection.index, selection.point)
                is Selection.Area -> screen.mark(selection.area)
                null -> return
            },
        )
    }

    /** What was written stays on the screen when it could not be saved. */
    fun save(mark: NewMark) = act {
        val (crop, whole) = withContext(Dispatchers.Default) { pictures(mark) }
        val number = api.create(mark, crop, whole)
        notice = "Mark $number saved"
        selection = null
        panel = null
    }

    fun finish() = act {
        api.finish()
        notice = "Round closed"
    }

    fun act(work: suspend () -> Unit) {
        if (isBusy) return
        isBusy = true
        scope.launch {
            try {
                work()
                refresh()
            } catch (refused: ReviewFailure) {
                failure = refused.message
            } finally {
                isBusy = false
            }
        }
    }

    suspend fun refresh() {
        page = try {
            api.page(screen.app, screen.path)
        } catch (_: ReviewFailure) {
            null
        }
    }

    private fun pictures(mark: NewMark): Pair<String?, String?> {
        val place = mark.mark ?: return null to null
        if (place.mode == MarkMode.Page) return null to address(image)
        val scale = screen.screen.pixelRatio
        val left = (place.inViewport.x * scale).roundToInt().coerceIn(0, image.width - 1)
        val top = (place.inViewport.y * scale).roundToInt().coerceIn(0, image.height - 1)
        val right = ((place.inViewport.x + place.inViewport.width) * scale).roundToInt().coerceIn(left + 1, image.width)
        val bottom = ((place.inViewport.y + place.inViewport.height) * scale).roundToInt().coerceIn(top + 1, image.height)
        val outlined = image.copy(Bitmap.Config.ARGB_8888, true)
        val paint = Paint().apply {
            color = Color.RED
            style = Paint.Style.STROKE
            strokeWidth = (3 * scale).toFloat()
        }
        Canvas(outlined).drawRect(left.toFloat(), top.toFloat(), right.toFloat(), bottom.toFloat(), paint)
        return address(Bitmap.createBitmap(image, left, top, right - left, bottom - top)) to address(outlined)
    }

    private fun address(bitmap: Bitmap): String {
        val content = ByteArrayOutputStream()
        @Suppress("DEPRECATION")
        val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP
        bitmap.compress(format, 80, content)
        return "data:image/webp;base64," + Base64.encodeToString(content.toByteArray(), Base64.NO_WRAP)
    }
}
