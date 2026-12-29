package com.turystack.nativereviewer

/** Something a person sees on the screen, as the semantics tree tells it. */
internal data class ScreenNode(
    val frame: MarkRect,
    val tag: String = "View",
    val role: String = "",
    val name: String = "",
    val text: String = "",
    val testId: String = "",
    val isDialog: Boolean = false,
    val children: List<ScreenNode> = emptyList(),
)

/** A composable of the app's own code, with where it is. A dialog's are in a layer over the ones of what is behind it. */
internal data class ScreenComponent(val name: String, val frame: MarkRect, val layer: Int = 0)

/** The screen at one moment, flat: a node is its place in [nodes], and a parent always comes before its children. */
internal class ScreenTree(root: ScreenNode, val components: List<ScreenComponent>) {
    class Entry(val node: ScreenNode, val parent: Int?) {
        val children = mutableListOf<Int>()
    }

    val nodes: List<Entry> = buildList { append(root, null) }

    private fun MutableList<Entry>.append(node: ScreenNode, parent: Int?) {
        val index = size
        add(Entry(node, parent))
        parent?.let { this[it].children += index }
        node.children.forEach { append(it, index) }
    }

    // Reading

    private fun ancestors(index: Int): List<Int> = generateSequence(nodes[index].parent) { nodes[it].parent }.toList()

    private fun descendants(index: Int): List<Int> = nodes[index].children.flatMap { listOf(it) + descendants(it) }

    /** The texts inside a node, in the order they appear. */
    private fun texts(index: Int, except: Int? = null): List<String> {
        if (index == except) return emptyList()
        val own = clean(nodes[index].node.text)
        val inside = nodes[index].children.flatMap { texts(it, except) }
        // A node that already says what is inside it says it once.
        return if (own.isEmpty()) inside else listOf(own) + inside.filter { it !in own }
    }

    fun text(index: Int): String = clean(texts(index).joinToString(" "))

    private fun dialogName(index: Int): String? = (listOf(index) + ancestors(index)).firstOrNull { nodes[it].node.isDialog }?.let { dialog ->
        nodes[dialog].node.name.ifEmpty { descendants(dialog).firstOrNull { nodes[it].node.role == "heading" }?.let(::text).orEmpty() }
    }

    /** Only what is on top takes the finger: with a dialog open, what is behind it does not count. */
    private val reachable: List<Int> = nodes.indexOfLast { it.node.isDialog }.let { top -> if (top < 0) nodes.indices.toList() else listOf(top) + descendants(top) }

    /** The first heading on top of everything, which is what the person calls the screen. */
    val title: String get() = reachable.firstOrNull { nodes[it].node.role == "heading" }?.let(::text).orEmpty()

    // Pointing

    private fun isMeaningful(index: Int) = with(nodes[index].node) { name.isNotEmpty() || text.isNotEmpty() || testId.isNotEmpty() || role.isNotEmpty() }

    /** On a tie the later one, which is drawn on top. */
    private fun smallest(candidates: List<Int>): Int? = candidates.asReversed().minByOrNull { nodes[it].node.frame.area }

    /** What the person meant to point at: an icon becomes the button around it. */
    fun target(point: MarkPoint): Int? {
        val hit = reachable.filter { point in nodes[it].node.frame }
        val found = smallest(hit.filter(::isMeaningful)) ?: smallest(hit) ?: return null
        return (listOf(found) + ancestors(found)).firstOrNull { nodes[it].node.role in CONTROLS } ?: found
    }

    /** The next one around it that is not the same place again. */
    fun larger(index: Int): Int? = ancestors(index).firstOrNull { nodes[it].node.frame.area > nodes[index].node.frame.area + 1 }

    /** The one inside it under the point, on the way back down. */
    fun smaller(index: Int, point: MarkPoint): Int? {
        val inside = descendants(index).filter { nodes[it].node.frame.area > 0 && nodes[it].node.frame.area < nodes[index].node.frame.area - 1 }
        return inside.filter { point in nodes[it].node.frame }.ifEmpty { inside }.maxByOrNull { nodes[it].node.frame.area }
    }

    fun container(area: MarkRect): Int = smallest(reachable.filter { area in nodes[it].node.frame }) ?: 0

    // Describing

    private fun selector(index: Int): String {
        val steps = mutableListOf<String>()
        for (current in listOf(index) + ancestors(index)) {
            val node = nodes[current].node
            if (node.testId.isNotEmpty() && nodes.count { it.node.testId == node.testId } == 1) {
                steps.add(0, "[testId=\"${node.testId}\"]")
                break
            }
            val alike = nodes[current].parent?.let { parent -> nodes[parent].children.filter { nodes[it].node.tag == node.tag } }.orEmpty()
            steps.add(0, if (alike.size > 1) "${node.tag}:nth-of-type(${alike.indexOf(current) + 1})" else node.tag)
        }
        return steps.joinToString(" > ").take(2000)
    }

    private class Neighborhood(val isRepeated: Boolean, val near: List<String>, val onlyHere: List<String>)

    /** What is written around it. In a row, the row's own texts: they are what tells one "Pay" from another. */
    private fun neighborhood(index: Int): Neighborhood {
        ancestors(index).firstOrNull { nodes[it].node.role == "listitem" }?.let { item ->
            val near = texts(item, index).distinct()
            if (near.isNotEmpty()) {
                val others = nodes[item].parent?.let { nodes[it].children }.orEmpty().filter { it != item }.flatMap { texts(it) }.toSet()
                return Neighborhood(true, near.take(NEAR_LIMIT), near.filter { it !in others }.take(NEAR_LIMIT))
            }
        }
        val near = ancestors(index).asSequence().map { texts(it, index).distinct() }.firstOrNull { it.isNotEmpty() }.orEmpty()
        return Neighborhood(false, near.take(NEAR_LIMIT), emptyList())
    }

    fun describe(index: Int): ElementAnchor {
        val node = nodes[index].node
        val around = neighborhood(index)
        return ElementAnchor(around.isRepeated, dialogName(index), clean(node.name), around.near, around.onlyHere, node.role, selector(index), node.tag, text(index))
    }

    /** The app's composables around a place, the ones on top first and from the smallest to the largest. On a tie the later one, which is inside the other. */
    fun components(around: MarkRect): List<String> =
        components.asReversed().filter { around in it.frame }.sortedWith(compareBy({ -it.layer }, { it.frame.area })).map { it.name }.distinct().take(60)

    fun matches(component: String): Int = components.count { it.name == component }

    /** The names of what fits inside an area, for whoever reads the record without the screen. */
    fun covered(area: MarkRect): List<String> = reachable
        .filter { nodes[it].children.isEmpty() && nodes[it].node.frame.center in area }
        .map { clean(nodes[it].node.name).ifEmpty { text(it) } }
        .filter { it.isNotEmpty() }.distinct().take(20)

    // Finding again

    private fun nearness(index: Int, anchor: ElementAnchor): Double {
        val near = neighborhood(index).near.toSet()
        if (anchor.near.isEmpty()) return if (near.isEmpty()) 1.0 else 0.5
        fun share(texts: List<String>) = texts.count { it in near }.toDouble() / texts.size
        return if (anchor.nearOnlyHere.isEmpty()) share(anchor.near) else share(anchor.nearOnlyHere) * 0.9 + share(anchor.near) * 0.1
    }

    /** Where a mark's element is now. In doubt it is null: pointing at the wrong place is worse than not finding it. */
    fun locate(anchor: ElementAnchor): Int? {
        val alike = nodes.indices.filter { nodes[it].node.tag == anchor.tag && nodes[it].node.role == anchor.role && dialogName(it) == anchor.insideDialog }
        val hasWords = anchor.name.isNotEmpty() || anchor.text.isNotEmpty()
        val candidates = alike.filter { if (hasWords) clean(nodes[it].node.name) == anchor.name && text(it) == anchor.text else selector(it) == anchor.selector }
        val scored = candidates.associateWith { nearness(it, anchor) }
        val best = scored.values.maxOrNull() ?: return null
        if ((candidates.size > 1 || anchor.inRepeatedItem) && best < 0.5) return null
        val tied = candidates.filter { scored[it] == best }
        return tied.singleOrNull() ?: tied.firstOrNull { selector(it) == anchor.selector }
    }

    private companion object {
        const val NEAR_LIMIT = 8
        const val TEXT_LIMIT = 160
        val CONTROLS = setOf("button", "checkbox", "combobox", "link", "radio", "searchbox", "slider", "switch", "tab", "textbox")
        val SPACES = Regex("\\s+")

        fun clean(text: String): String = text.trim().replace(SPACES, " ").let { if (it.length > TEXT_LIMIT) "${it.take(TEXT_LIMIT - 1)}…" else it }
    }
}
