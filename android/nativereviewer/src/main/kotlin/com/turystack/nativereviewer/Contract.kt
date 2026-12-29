package com.turystack.nativereviewer

import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put

// The record of react-reviewer (`@turystack/react-reviewer/record`), as the server sends and takes it. What the contract
// has as null is written as null: a missing key is refused.

internal data class MarkPoint(val x: Double, val y: Double) {
    fun json() = buildJsonObject {
        put("x", x.roundToInt())
        put("y", y.roundToInt())
    }
}

internal data class MarkRect(val x: Double, val y: Double, val width: Double, val height: Double) {
    val area get() = width * height
    val center get() = MarkPoint(x + width / 2, y + height / 2)

    operator fun contains(point: MarkPoint) = point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height

    /** With a point of slack: a layout rounds to the pixel. */
    operator fun contains(other: MarkRect) =
        other.x >= x - 1 && other.y >= y - 1 && other.x + other.width <= x + width + 1 && other.y + other.height <= y + height + 1

    fun intersects(other: MarkRect) = x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height

    fun json() = buildJsonObject {
        put("height", height.roundToInt())
        put("width", width.roundToInt())
        put("x", x.roundToInt())
        put("y", y.roundToInt())
    }
}

internal enum class MarkStatus { Open, Resolved, Approved, Reopened }

internal enum class MarkMode { Element, Area, Page }

internal sealed interface MarkScope {
    data object Here : MarkScope

    data object General : MarkScope

    data class Component(val name: String, val matches: Int) : MarkScope

    fun json() = buildJsonObject {
        when (val scope = this@MarkScope) {
            Here -> put("type", "here")
            General -> put("type", "general")
            is Component -> {
                put("type", "component")
                put("component", scope.name)
                put("matches_on_page", scope.matches)
            }
        }
    }
}

internal data class ElementAnchor(
    val inRepeatedItem: Boolean,
    val insideDialog: String?,
    val name: String,
    val near: List<String>,
    val nearOnlyHere: List<String>,
    val role: String,
    val selector: String,
    val tag: String,
    val text: String,
) {
    fun json() = buildJsonObject {
        put("in_repeated_item", inRepeatedItem)
        put("inside_dialog", insideDialog)
        put("name", name)
        put("near", near.json())
        put("near_only_here", nearOnlyHere.json())
        put("role", role)
        put("selector", selector)
        put("tag", tag)
        put("text", text)
    }
}

internal data class MarkPlace(
    val mode: MarkMode,
    val inViewport: MarkRect,
    val areaInElement: MarkRect? = null,
    val clickInElement: MarkPoint? = null,
    val covers: List<String> = emptyList(),
) {
    fun json() = buildJsonObject {
        put("area_in_element", areaInElement?.json() ?: JsonNull)
        put("click_in_element", clickInElement?.json() ?: JsonNull)
        put("covers", covers.json())
        put("in_document", inViewport.json())
        put("in_viewport", inViewport.json())
        put("mode", mode.name.lowercase())
    }
}

internal data class MarkScreen(val width: Double, val height: Double, val pixelRatio: Double, val locale: String, val isDark: Boolean) {
    fun json() = buildJsonObject {
        put("height", height.roundToInt())
        put("locale", locale)
        put("pixel_ratio", pixelRatio)
        put("theme", if (isDark) "dark" else "light")
        put("width", width.roundToInt())
    }
}

internal data class NewMark(
    val app: String,
    val componentFiles: Map<String, String>,
    val components: List<String>,
    val element: ElementAnchor?,
    val mark: MarkPlace?,
    val pageTitle: String,
    val scope: MarkScope,
    val screen: MarkScreen,
    val url: String,
    val comment: String = "",
) {
    fun json() = buildJsonObject {
        put("app", app)
        put("comment", comment)
        put("component_files", JsonObject(componentFiles.mapValues { JsonPrimitive(it.value) }))
        put("components", components.json())
        put("element", element?.json() ?: JsonNull)
        put("mark", mark?.json() ?: JsonNull)
        put("page_title", pageTitle)
        put("scope", scope.json())
        put("screen", screen.json())
        // A frozen screen has no scroll to go back to: the contract has it, and it is always empty here.
        put("scroll", buildJsonObject {
            put("containers", JsonArray(emptyList()))
            put("window", MarkPoint(0.0, 0.0).json())
        })
        put("url", url)
    }
}

internal data class MarkMessage(val author: String, val createdAt: String?, val createdBy: String?, val text: String)

internal data class ResolutionScreen(val screenshot: String, val title: String?)

internal data class Resolution(val summary: String, val screens: List<ResolutionScreen>, val resolvedAt: String?)

internal data class Mark(
    val id: String,
    val number: Int,
    val status: MarkStatus,
    val app: String,
    val comment: String,
    val createdAt: String,
    val createdBy: String?,
    val element: ElementAnchor?,
    val mark: MarkPlace?,
    val messages: List<MarkMessage>,
    val pageTitle: String,
    val previousResolutions: List<Resolution>,
    val resolution: Resolution?,
    val scope: MarkScope,
    val crop: String?,
    val screenshot: String?,
    val url: String,
)

internal data class ReviewRound(val round: String, val marks: List<Mark>, val conflicts: List<String>, val problems: List<String>)

internal data class PinnedMark(val id: String, val number: Int, val status: MarkStatus, val element: ElementAnchor?, val mark: MarkPlace?)

internal data class PageState(
    val canFinish: Boolean,
    val check: Int,
    val open: Int,
    val entries: List<PinnedMark>,
    /** Cases of this screen still waiting; null in a project without cases. */
    val waitingCases: Int?,
)

internal data class ReviewCase(
    val id: String,
    val given: String,
    val then: String,
    val group: String,
    val kind: String,
    val status: String,
    val messages: List<MarkMessage>,
    val onScreen: Boolean,
    val answeredAt: String? = null,
    val answeredBy: String? = null,
) {
    val isWaiting get() = kind == "decision" && status == "pending"
}

internal data class CaseFile(val file: String, val cases: List<ReviewCase>, val conflict: Boolean, val problems: List<String>)

/** Reads the answers of the server. */
internal object Answers {
    fun rounds(answer: JsonElement) = answer.list("rounds").map { round ->
        ReviewRound(round.text("round"), round.list("marks").map(::mark), round.texts("conflicts"), round.texts("problems"))
    }

    fun page(answer: JsonElement) = PageState(
        canFinish = answer.flag("can_finish"),
        check = answer.number("check").toInt(),
        open = answer.number("open").toInt(),
        entries = answer.list("entries").map { entry ->
            val mark = entry.at("mark")!!
            PinnedMark(mark.text("id"), mark.number("number").toInt(), status(mark), mark.at("element")?.let(::element), mark.at("mark")?.let(::place))
        },
        waitingCases = answer.at("waiting_cases")?.let { answer.number("waiting_cases").toInt() },
    )

    fun cases(answer: JsonElement) = answer.list("files").map { file ->
        CaseFile(
            file = file.text("file"),
            cases = file.list("cases").map {
                ReviewCase(
                    it.text("id"), it.text("given"), it.text("then"), it.text("group"), it.text("kind"), it.text("status"), messages(it), it.flag("on_screen"),
                    it.at("last_answer")?.textOrNull("answered_at"), it.at("last_answer")?.textOrNull("answered_by"),
                )
            },
            conflict = file.flag("conflict"),
            problems = file.texts("problems"),
        )
    }

    fun mark(mark: JsonElement) = Mark(
        id = mark.text("id"),
        number = mark.number("number").toInt(),
        status = status(mark),
        app = mark.text("app"),
        comment = mark.text("comment"),
        createdAt = mark.text("created_at"),
        createdBy = mark.textOrNull("created_by"),
        element = mark.at("element")?.let(::element),
        mark = mark.at("mark")?.let(::place),
        messages = messages(mark),
        pageTitle = mark.text("page_title"),
        previousResolutions = mark.list("previous_resolutions").map(::resolution),
        resolution = mark.at("resolution")?.let(::resolution),
        scope = scope(mark.at("scope")!!),
        crop = mark.at("screenshots")?.textOrNull("crop"),
        screenshot = mark.at("screenshots")?.textOrNull("screen"),
        url = mark.text("url"),
    )

    private fun status(mark: JsonElement) = MarkStatus.entries.first { it.name.lowercase() == mark.text("status") }

    private fun messages(owner: JsonElement) =
        owner.list("messages").map { MarkMessage(it.text("author"), it.textOrNull("created_at"), it.textOrNull("created_by"), it.text("text")) }

    private fun resolution(resolution: JsonElement) = Resolution(
        resolution.text("summary"), resolution.list("screens").map { ResolutionScreen(it.text("screenshot"), it.textOrNull("title")) }, resolution.textOrNull("resolved_at"),
    )

    private fun scope(scope: JsonElement) = when (scope.text("type")) {
        "component" -> MarkScope.Component(scope.text("component"), scope.number("matches_on_page").toInt())
        "general" -> MarkScope.General
        else -> MarkScope.Here
    }

    private fun element(element: JsonElement) = ElementAnchor(
        element.flag("in_repeated_item"), element.textOrNull("inside_dialog"), element.text("name"), element.texts("near"), element.texts("near_only_here"),
        element.text("role"), element.text("selector"), element.text("tag"), element.text("text"),
    )

    private fun place(place: JsonElement) = MarkPlace(
        mode = MarkMode.entries.first { it.name.lowercase() == place.text("mode") },
        inViewport = rect(place.at("in_viewport")!!),
        areaInElement = place.at("area_in_element")?.let(::rect),
        clickInElement = place.at("click_in_element")?.let { MarkPoint(it.number("x"), it.number("y")) },
        covers = place.texts("covers"),
    )

    private fun rect(rect: JsonElement) = MarkRect(rect.number("x"), rect.number("y"), rect.number("width"), rect.number("height"))
}

internal fun List<String>.json() = JsonArray(map(::JsonPrimitive))

internal fun JsonElement.at(key: String): JsonElement? = (this as? JsonObject)?.get(key)?.takeUnless { it is JsonNull }

internal fun JsonElement.list(key: String): List<JsonElement> = at(key) as? JsonArray ?: emptyList()

internal fun JsonElement.textOrNull(key: String): String? = (at(key) as? JsonPrimitive)?.contentOrNull

internal fun JsonElement.text(key: String): String = textOrNull(key).orEmpty()

internal fun JsonElement.number(key: String): Double = (at(key) as? JsonPrimitive)?.doubleOrNull ?: 0.0

internal fun JsonElement.flag(key: String): Boolean = (at(key) as? JsonPrimitive)?.booleanOrNull ?: false

private fun JsonElement.texts(key: String): List<String> = list(key).mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
