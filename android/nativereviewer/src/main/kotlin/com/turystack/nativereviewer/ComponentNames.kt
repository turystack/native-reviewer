package com.turystack.nativereviewer

import android.view.View
import android.view.ViewGroup
import androidx.compose.runtime.tooling.CompositionData
import androidx.compose.runtime.tooling.CompositionGroup
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.LayoutInfo
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.isDebugInspectorInfoEnabled
import java.util.WeakHashMap
import kotlin.math.absoluteValue

/**
 * The compositions of a screen, in the order they were made. Compose adds each one by itself, a list's row included, to a
 * set it finds on the view: it is how Android Studio's inspector sees them.
 */
internal class Compositions : AbstractMutableSet<CompositionData>() {
    private val known = WeakHashMap<CompositionData, Int>()
    private var last = 0

    override val size: Int get() = synchronized(known) { known.size }

    override fun add(element: CompositionData): Boolean = synchronized(known) { known.putIfAbsent(element, last++) == null }

    override fun iterator(): MutableIterator<CompositionData> =
        synchronized(known) { known.entries.map { it.key to it.value } }.filter { (key, _) -> key != null }.sortedBy { it.second }.map { it.first }.toMutableList().iterator()
}

/** The app's own composables, by the names in the code. */
internal object ComponentNames {
    private val compositions = Compositions()

    /** Before the content is attached, which is when it is composed. */
    fun follow(content: ViewGroup) {
        val screens = (0 until content.childCount).mapNotNull { content.getChildAt(it) as? ComposeView }
        screens.forEach { it.setTag(SET, compositions) }
        // With this on, each view of Compose has a set of its own. It is for a dialog, a view made later: the screen's would lose its order.
        isDebugInspectorInfoEnabled = false
        val last = screens.lastOrNull() ?: return
        last.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(view: View) {
                isDebugInspectorInfoEnabled = true
                view.removeOnAttachStateChangeListener(this)
            }

            override fun onViewDetachedFromWindow(view: View) = Unit
        })
    }

    /** @param windows The one on top last. */
    fun read(windows: List<View>, density: Double): List<ScreenComponent> =
        compositions.flatMap { read(it, density, layer = 0) } + windows.flatMapIndexed { layer, window ->
            window.all<RootForTest>().mapNotNull { (it as? View)?.getTag(SET) as? Set<*> }.filter { it !== compositions }
                .flatMap { set -> set.filterIsInstance<CompositionData>().flatMap { read(it, density, layer) } }
        }

    private fun read(composition: CompositionData, density: Double, layer: Int): List<ScreenComponent> =
        // A composition may be on its way out while it is read: the others still count.
        runCatching { buildList { Reader(density, layer, this).readAll(composition) } }.getOrDefault(emptyList())

    /** One composition: all of it is in one window. */
    private class Reader(private val density: Double, private val layer: Int, private val found: MutableList<ScreenComponent>) {
        /** From the window to the screen. */
        private var shift: Offset? = null

        fun readAll(data: CompositionData): List<MarkRect> = data.compositionGroups.mapNotNull { read(it) }

        /** Where a group is, or null when nothing of it is on the screen. A parent goes before what is inside it. */
        private fun read(group: CompositionGroup): MarkRect? {
            val name = group.sourceInfo?.let(::ownName)
            val place = found.size
            val inside = readAll(group)
            val frame = (group.node as? LayoutInfo)?.let(::frame) ?: inside.reduceOrNull(::union)
            if (name != null && frame != null && frame.area > 0) found.add(place, ScreenComponent(name, frame, layer))
            return frame
        }

        private fun frame(layout: LayoutInfo): MarkRect? {
            if (!layout.isAttached || !layout.isPlaced || layout.width == 0 || layout.height == 0) return null
            // As with an element, only the part that is seen: the rest may be under a header.
            val bounds = layout.coordinates.boundsInWindow()
            if (bounds.isEmpty) return null
            val shift = shift ?: (layout.coordinates.positionOnScreen() - layout.coordinates.positionInWindow()).also { shift = it }
            return MarkRect((bounds.left + shift.x) / density, (bounds.top + shift.y) / density, bounds.width / density, bounds.height / density)
        }
    }

    private fun union(one: MarkRect, other: MarkRect): MarkRect {
        val x = minOf(one.x, other.x)
        val y = minOf(one.y, other.y)
        return MarkRect(x, y, maxOf(one.x + one.width, other.x + other.width) - x, maxOf(one.y + one.height, other.y + other.height) - y)
    }

    private val SET = androidx.compose.ui.R.id.inspection_slot_table_set

    /** Of native-ui: it only goes around a row, and draws nothing. */
    private const val UNSEEN = "TuryDisabledReasonTooltipBox"

    /** What was already told of each function: a screen has the same ones many times. */
    private val names = HashMap<String, String>()

    /**
     * The name of a composable written outside of Compose and AndroidX. The compiler leaves on each one `C(OrderCard)…:Orders.kt#j5t5am`: the
     * function, the file and the package.
     */
    internal fun ownName(source: String): String? = names.getOrPut(source) {
        val name = source.substringBefore(')').substringAfter('(', "")
        val pack = source.substringAfterLast('#', "").toIntOrNull(36)
        val isOwn = source.startsWith("C") && name.firstOrNull()?.isUpperCase() == true && pack != null && pack !in SYSTEM && name != UNSEEN
        if (isOwn) name else ""
    }.ifEmpty { null }

    /** As the Compose compiler writes it in the code. */
    private fun hash(name: String) = name.fold(0) { hash, letter -> hash * 31 + letter.code }.absoluteValue

    private val SYSTEM = buildList {
        for (part in listOf(
            "animation", "animation.core", "foundation", "foundation.gestures", "foundation.interaction", "foundation.layout", "foundation.lazy",
            "foundation.lazy.grid", "foundation.lazy.layout", "foundation.lazy.staggeredgrid", "foundation.pager", "foundation.relocation",
            "foundation.selection", "foundation.text", "foundation.text.contextmenu.internal", "foundation.text.handwriting", "foundation.text.input.internal",
            "foundation.text.selection", "material.icons", "material.ripple", "material3", "material3.carousel", "material3.internal",
            "material3.pulltorefresh", "runtime", "runtime.internal", "runtime.livedata", "runtime.saveable", "ui", "ui.draw", "ui.graphics",
            "ui.graphics.vector", "ui.input.nestedscroll", "ui.layout", "ui.platform", "ui.res", "ui.semantics", "ui.text", "ui.viewinterop", "ui.window",
        )) add("androidx.compose.$part")
        addAll(listOf("androidx.activity.compose", "androidx.lifecycle.compose", "androidx.navigation.compose", "androidx.camera.compose"))
        addAll(listOf("coil3.compose", "coil3.compose.internal", "com.google.maps.android.compose"))
    }.map(::hash).toSet()
}

internal inline fun <reified T> View.all(): List<T> = buildList { visit { if (it is T) add(it) } }

internal fun View.visit(found: (View) -> Unit) {
    if (visibility != View.VISIBLE || alpha == 0f) return
    found(this)
    if (this is ViewGroup) for (index in 0 until childCount) getChildAt(index).visit(found)
}
