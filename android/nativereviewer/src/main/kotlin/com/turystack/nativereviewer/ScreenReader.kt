package com.turystack.nativereviewer

import android.app.Activity
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.PixelCopy
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.view.inspector.WindowInspector
import androidx.annotation.RequiresApi
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.window.DialogWindowProvider
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine

internal class Reading(val image: Bitmap, val screen: ReviewScreen)

/**
 * Reads what is on the screen: what is there from the semantics tree, the app's own composables from the compositions,
 * and a picture of it. Places are in dp, from the corner of the screen.
 */
@RequiresApi(Build.VERSION_CODES.Q)
internal object ScreenReader {
    /** Every window of the app on the screen, the one on top last. */
    fun windows(own: View?): List<View> = WindowInspector.getGlobalWindowViews().filter { it !== own && it.isShown && it.windowVisibility == View.VISIBLE }

    suspend fun read(app: String, activity: Activity, own: View?): Reading {
        val decor = activity.window.decorView
        val density = activity.resources.displayMetrics.density.toDouble()
        val windows = windows(own)
        // The picture first: the screen may change while the rest is read.
        val image = picture(activity, windows)
        val screen = MarkRect(0.0, 0.0, decor.width / density, decor.height / density)
        val children = windows.flatMap { window ->
            val nodes = window.all<RootForTest>().flatMap { nodes(it.semanticsOwner.unmergedRootSemanticsNode, density, isRow = false) }
            if (window === decor || nodes.isEmpty()) nodes else listOf(dialog(window, nodes))
        }
        val components = ComponentNames.read(windows, density).filter { it.frame.intersects(screen) }
        val configuration = activity.resources.configuration
        return Reading(
            image,
            ReviewScreen(
                app = app,
                path = ScreenPath.of(components),
                screen = MarkScreen(
                    screen.width, screen.height, density, configuration.locales[0].toLanguageTag(),
                    isDark = configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES,
                ),
                tree = ScreenTree(ScreenNode(screen, children = children), components),
            ),
        )
    }

    // Semantics

    private fun dialog(window: View, nodes: List<ScreenNode>): ScreenNode {
        val x = nodes.minOf { it.frame.x }
        val y = nodes.minOf { it.frame.y }
        val frame = MarkRect(x, y, nodes.maxOf { it.frame.x + it.frame.width } - x, nodes.maxOf { it.frame.y + it.frame.height } - y)
        val name = window.all<RootForTest>().firstNotNullOfOrNull { pane(it.semanticsOwner.unmergedRootSemanticsNode) }
        return ScreenNode(frame, role = "dialog", name = name.orEmpty(), isDialog = true, children = nodes)
    }

    private fun pane(node: SemanticsNode): String? = node.config.getOrNull(SemanticsProperties.PaneTitle) ?: node.children.firstNotNullOfOrNull(::pane)

    private fun nodes(node: SemanticsNode, density: Double, isRow: Boolean): List<ScreenNode> {
        val config = node.config
        if (config.contains(SemanticsProperties.HideFromAccessibility)) return emptyList()
        val isList = config.contains(SemanticsActions.ScrollToIndex) || config.contains(SemanticsProperties.IndexForKey)
        val children = node.children.flatMap { nodes(it, density, isRow = isList) }
        // What is cut by a scroll keeps only the part that is seen.
        val bounds = node.boundsInWindow
        if (bounds.isEmpty) return children
        val coordinates = node.layoutInfo.coordinates
        val shift = if (coordinates.isAttached) coordinates.positionOnScreen() - coordinates.positionInWindow() else return children
        val frame = MarkRect((bounds.left + shift.x) / density, (bounds.top + shift.y) / density, bounds.width / density, bounds.height / density)

        val (role, tag) = kind(node)
        // What is typed in a password is never read.
        val typed = if (config.contains(SemanticsProperties.Password)) null else config.getOrNull(SemanticsProperties.EditableText)?.text
        val text = listOfNotNull(config.getOrNull(SemanticsProperties.Text)?.joinToString(" ") { it.text }, typed).joinToString(" ")
        val label = config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString(" ").orEmpty()
        val name = label.ifEmpty { if (role.isEmpty() || role == "textbox") "" else text.ifEmpty { children.joinToString(" ") { words(it) }.trim() } }
        val testId = config.getOrNull(SemanticsProperties.TestTag).orEmpty()
        val found = ScreenNode(frame, tag, role, name, text, testId, children = children)
        return when {
            isRow -> listOf(ScreenNode(frame, "Item", "listitem", children = if (role.isEmpty() && text.isEmpty() && testId.isEmpty()) children else listOf(found)))
            role.isEmpty() && name.isEmpty() && text.isEmpty() && testId.isEmpty() -> children
            else -> listOf(found)
        }
    }

    private fun words(node: ScreenNode): String = node.name.ifEmpty { node.text }.ifEmpty { node.children.joinToString(" ") { words(it) }.trim() }

    private fun kind(node: SemanticsNode): Pair<String, String> {
        val config = node.config
        return when (config.getOrNull(SemanticsProperties.Role)) {
            Role.Button -> "button" to "Button"
            Role.Checkbox -> "checkbox" to "Checkbox"
            Role.Switch -> "switch" to "Switch"
            Role.RadioButton -> "radio" to "Radio"
            Role.Tab -> "tab" to "Tab"
            Role.DropdownList -> "combobox" to "Field"
            Role.Image -> "img" to "Image"
            else -> when {
                config.contains(SemanticsActions.SetText) -> "textbox" to "Field"
                config.contains(SemanticsActions.SetProgress) -> "slider" to "Slider"
                config.contains(SemanticsProperties.Heading) -> "heading" to "Text"
                config.contains(SemanticsActions.OnClick) -> "button" to "Button"
                config.contains(SemanticsProperties.Text) -> "" to "Text"
                else -> "" to "View"
            }
        }
    }

    // Picture

    private suspend fun picture(activity: Activity, windows: List<View>): Bitmap {
        val decor = activity.window.decorView
        val whole = Bitmap.createBitmap(decor.width, decor.height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(whole)
        for (view in windows) {
            if (view.width == 0 || view.height == 0) continue
            val window = if (view === decor) activity.window else view.all<DialogWindowProvider>().firstOrNull()?.window
            val dim = (view.layoutParams as? WindowManager.LayoutParams)?.takeIf { it.flags and WindowManager.LayoutParams.FLAG_DIM_BEHIND != 0 }
            if (dim != null) canvas.drawColor(Color.argb((dim.dimAmount * 255).toInt(), 0, 0, 0))
            val corner = IntArray(2).also(view::getLocationOnScreen)
            val part = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
            // Without the window, a picture that Android keeps in the graphics memory cannot be drawn again.
            if (!copy(window, view, part)) runCatching { view.draw(Canvas(part)) }
            canvas.drawBitmap(part, corner[0].toFloat(), corner[1].toFloat(), null)
        }
        return whole
    }

    private suspend fun copy(window: Window?, view: View, into: Bitmap): Boolean = suspendCancellableCoroutine { waiting ->
        val handler = Handler(Looper.getMainLooper())
        try {
            when {
                window != null -> PixelCopy.request(window, into, { waiting.resume(it == PixelCopy.SUCCESS) }, handler)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> PixelCopy.request(
                    PixelCopy.Request.Builder.ofWindow(view).setDestinationBitmap(into).build(), handler::post,
                ) { waiting.resume(it.status == PixelCopy.SUCCESS) }
                else -> waiting.resume(false)
            }
        } catch (_: IllegalArgumentException) {
            // The window has nothing drawn yet.
            waiting.resume(false)
        }
    }
}
