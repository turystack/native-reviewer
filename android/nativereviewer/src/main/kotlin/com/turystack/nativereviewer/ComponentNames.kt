@file:OptIn(UiToolingDataApi::class)

package com.turystack.nativereviewer

import android.view.View
import android.view.ViewGroup
import androidx.compose.runtime.tooling.CompositionData
import androidx.compose.ui.layout.LayoutInfo
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.tooling.data.Group
import androidx.compose.ui.tooling.data.NodeGroup
import androidx.compose.ui.tooling.data.UiToolingDataApi
import androidx.compose.ui.tooling.data.asTree
import java.util.WeakHashMap
import kotlin.math.absoluteValue

/**
 * The compositions of the app, in the order they were made. Compose adds each one by itself, a list's row and a dialog's
 * content included, to a set it finds on the view: it is how Android Studio's inspector sees them.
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
        for (index in 0 until content.childCount) {
            (content.getChildAt(index) as? ComposeView)?.setTag(androidx.compose.ui.R.id.inspection_slot_table_set, compositions)
        }
    }

    fun read(density: Double): List<ScreenComponent> = compositions.flatMap { composition ->
        // A composition may be on its way out while it is read: the others still count.
        runCatching { buildList { collect(composition.asTree(), density) } }.getOrDefault(emptyList())
    }

    /** Where a group is, or null when nothing of it is on the screen. A parent goes before what is inside it. */
    private fun MutableList<ScreenComponent>.collect(group: Group, density: Double): MarkRect? {
        val name = group.name?.takeIf { it.first().isUpperCase() && isOwn(group) }
        val place = size
        val inside = group.children.mapNotNull { collect(it, density) }
        val frame = ((group as? NodeGroup)?.node as? LayoutInfo)?.let { frame(it, density) } ?: inside.reduceOrNull(::union)
        if (name != null && frame != null && frame.area > 0) add(place, ScreenComponent(name, frame))
        return frame
    }

    private fun frame(layout: LayoutInfo, density: Double): MarkRect? {
        if (!layout.isAttached || !layout.isPlaced || layout.width == 0 || layout.height == 0) return null
        val corner = layout.coordinates.positionOnScreen()
        return MarkRect(corner.x / density, corner.y / density, layout.width / density, layout.height / density)
    }

    private fun union(one: MarkRect, other: MarkRect): MarkRect {
        val x = minOf(one.x, other.x)
        val y = minOf(one.y, other.y)
        return MarkRect(x, y, maxOf(one.x + one.width, other.x + other.width) - x, maxOf(one.y + one.height, other.y + other.height) - y)
    }

    /** Written outside of Compose and AndroidX: what it calls says which file, and so which package, it is in. */
    private fun isOwn(group: Group): Boolean = packageOf(group.children)?.let { it !in SYSTEM } ?: false

    private fun packageOf(groups: Collection<Group>): Int? = groups.firstNotNullOfOrNull { group ->
        group.location?.packageHash?.takeIf { it > 0 } ?: if (group.name == null) packageOf(group.children) else null
    }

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
