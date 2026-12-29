package com.turystack.nativereviewer

import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale

/** The screen a mark is made on: who asked, where they were and what was there. */
internal class ReviewScreen(val app: String, val path: String, val screen: MarkScreen, val tree: ScreenTree) {
    private val viewport get() = MarkRect(0.0, 0.0, screen.width, screen.height)

    /** Without the comment, which the person has not written yet. */
    private fun draft(element: ElementAnchor?, place: MarkPlace?, around: MarkRect?): NewMark {
        val components = around?.let(tree::components).orEmpty()
        return NewMark(
            app = app,
            componentFiles = components.associateWith { "$PLATFORM:$app:$it" },
            components = components,
            element = element,
            mark = place,
            pageTitle = tree.title.ifEmpty { path },
            scope = if (place == null) MarkScope.General else MarkScope.Here,
            screen = screen,
            url = "$app://$PLATFORM$path",
        )
    }

    fun mark(index: Int, point: MarkPoint?): NewMark {
        val frame = tree.nodes[index].node.frame
        val click = point?.let { MarkPoint(it.x - frame.x, it.y - frame.y) }
        return draft(tree.describe(index), MarkPlace(MarkMode.Element, frame, clickInElement = click), frame)
    }

    fun mark(area: MarkRect): NewMark {
        val container = tree.container(area)
        val frame = tree.nodes[container].node.frame
        val inside = area.copy(x = area.x - frame.x, y = area.y - frame.y)
        return draft(tree.describe(container), MarkPlace(MarkMode.Area, area, areaInElement = inside, covers = tree.covered(area)), area)
    }

    fun markPage(): NewMark = draft(null, MarkPlace(MarkMode.Page, viewport), viewport)

    fun note(): NewMark = draft(null, null, null)

    /** The component a mark may go for everywhere it is used: the smallest around it, never the screen itself. */
    fun scopes(mark: NewMark): List<MarkScope> {
        if (mark.mark == null) return listOf(MarkScope.General)
        val name = mark.components.firstOrNull()?.takeIf { mark.mark.mode != MarkMode.Page && ScreenPath.of(it) == null } ?: return listOf(MarkScope.Here)
        return listOf(MarkScope.Here, MarkScope.Component(name, tree.matches(name)))
    }

    companion object {
        /** The platform is the host of the address: the same screen has the same path on both, and so the same test cases. */
        const val PLATFORM = "android"
    }
}

/** The address of a screen, from the name of what draws it: `SeaSessionRequestPage` is `/sea-session-request`. */
internal object ScreenPath {
    private val SUFFIXES = listOf("Page", "Screen")

    /** Those of native-ui, which any screen may be made of: they are screens, and never say which. */
    private fun isOfTheKit(name: String) = name.startsWith("Tury") || name == "PageScreen" || name == "WizardStepScreen"

    fun of(component: String): String? {
        val suffix = SUFFIXES.firstOrNull { component.endsWith(it) && component.length > it.length } ?: return null
        return "/" + component.removeSuffix(suffix).fold("") { path, letter -> path + (if (letter.isUpperCase() && path.isNotEmpty()) "-" else "") + letter.lowercase() }
    }

    /** The last one drawn is the one on top. */
    fun of(components: List<ScreenComponent>): String = components.asReversed().filterNot { isOfTheKit(it.name) }.firstNotNullOfOrNull { of(it.name) } ?: "/"
}

/** The words of the bar, the ones of react-reviewer. */
internal object ReviewWords {
    private val ROLES = mapOf(
        "button" to "Button", "checkbox" to "Checkbox", "combobox" to "Field", "heading" to "Heading", "img" to "Image", "link" to "Link",
        "listitem" to "Item", "radio" to "Option", "searchbox" to "Field", "switch" to "Switch", "tab" to "Tab", "textbox" to "Field",
    )

    fun status(status: MarkStatus): String = if (status == MarkStatus.Resolved) "To check" else status.name

    private fun shorten(text: String) = if (text.length > 44) "${text.take(43)}…" else text

    /** What was marked, said the way someone sees it on the screen. */
    fun target(element: ElementAnchor?, place: MarkPlace?): String = when (place?.mode) {
        null -> "General note"
        MarkMode.Page -> "Whole page"
        MarkMode.Area -> place.covers.firstOrNull()?.let { "Area with “${shorten(it)}”" } ?: "Area of the screen"
        MarkMode.Element -> {
            val label = ROLES[element?.role]
            val text = element?.name.orEmpty().ifEmpty { element?.text.orEmpty() }
            if (text.isEmpty()) label ?: "Element" else listOfNotNull(label, "“${shorten(text)}”").joinToString(" ")
        }
    }

    fun marks(count: Int): String = if (count == 0) "No marks" else "$count ${if (count == 1) "mark" else "marks"}"

    /** The day something happened, the short way. */
    fun day(text: String?, today: LocalDate = LocalDate.now(), zone: ZoneId = ZoneId.systemDefault()): String {
        val day = try {
            OffsetDateTime.parse(text.orEmpty()).atZoneSameInstant(zone).toLocalDate()
        } catch (_: DateTimeParseException) {
            return ""
        }
        return when (day) {
            today -> "Today"
            today.minusDays(1) -> "Yesterday"
            else -> day.format(DateTimeFormatter.ofPattern(if (day.year == today.year) "MMM d" else "MMM d, yyyy", Locale.US))
        }
    }

    fun scope(scope: MarkScope): String = when (scope) {
        MarkScope.Here -> "Only here"
        MarkScope.General -> "The whole product"
        is MarkScope.Component -> "Everywhere ${scope.name} is used${if (scope.matches > 1) " (${scope.matches} here)" else ""}"
    }
}

/** One thing said about a mark or a case. */
internal data class Said(val isAgent: Boolean, val name: String, val text: String, val at: String?)

internal fun MarkMessage.said() = (author == "agent").let { Said(it, if (it) "Agent" else createdBy ?: "You", text, createdAt) }

/** Everything said after its comment, in order: also the earlier attempts. */
internal fun Mark.talk(): List<Said> =
    // Without a date, the current resolution is still the last word.
    messages.map { it.said() to it.createdAt.orEmpty() }
        .plus(previousResolutions.map { it.said() to it.resolvedAt.orEmpty() })
        .plus(listOfNotNull(resolution?.let { it.said() to (it.resolvedAt ?: "9") }))
        .sortedBy { it.second.take(19) }.map { it.first }

private fun Resolution.said() = Said(true, "What was done", summary, resolvedAt)
