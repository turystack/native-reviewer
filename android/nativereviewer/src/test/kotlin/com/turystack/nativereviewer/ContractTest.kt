package com.turystack.nativereviewer

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.double
import kotlinx.serialization.json.doubleOrNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same screen and the same records the server and the iOS side are tested with. */
class ContractTest {
    private val folder = generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "contract") }.first { File(it, "note.json").exists() }

    private fun read(name: String): JsonElement = Json.parseToJsonElement(File(folder, name).readText())

    private fun frame(owner: JsonElement) = owner.list("frame").map { (it as JsonPrimitive).double }.let { MarkRect(it[0], it[1], it[2], it[3]) }

    private fun node(node: JsonElement): ScreenNode = ScreenNode(
        frame(node), node.text("tag"), node.text("role"), node.text("name"), node.text("text"), node.text("test_id"), children = node.list("children").map(::node),
    )

    private fun orders(): ReviewScreen {
        val screen = read("orders-screen.json")
        val components = screen.list("components").map { ScreenComponent(it.text("name"), frame(it)) }
        return ReviewScreen("member", ScreenPath.of(components), MarkScreen(400.0, 800.0, 3.0, "pt-BR", isDark = false), ScreenTree(node(screen.at("root")!!), components))
    }

    /** 3 and 3.0 are the same number, and the fixture is the one of iOS. */
    private fun plain(value: JsonElement): Any? = when (value) {
        is JsonObject -> value.mapValues { plain(it.value) }
        is JsonArray -> value.map(::plain)
        is JsonNull -> null
        is JsonPrimitive -> if (value.isString) value.content.replace("ios:", "android:").replace("://ios/", "://android/") else value.doubleOrNull ?: value.content
    }

    private val secondPay = MarkPoint(310.0, 272.0)

    @Test
    fun writesTheMarkOfAnElementAsTheContractHasIt() {
        val screen = orders()
        val mark = screen.mark(screen.tree.target(secondPay)!!, secondPay)
        val written = mark.copy(comment = "Use the same green as the other badges", scope = screen.scopes(mark).last())
        assertEquals(plain(read("element-mark.json")), plain(written.json()))
    }

    @Test
    fun writesANoteAsTheContractHasIt() {
        assertEquals(plain(read("note.json")), plain(orders().note().copy(comment = "Dates always with the weekday").json()))
    }

    @Test
    fun readsWhatTheServerAnswers() {
        val round = Answers.rounds(read("answers/rounds.json")).single()
        val page = Answers.page(read("answers/page.json"))
        val cases = Answers.cases(read("answers/cases.json")).single()
        assertEquals(listOf(1, 2), round.marks.map { it.number })
        assertEquals("20261227-140211-a07c-after.png", round.marks[0].resolution?.screens?.single()?.screenshot)
        assertNull(round.marks[1].mark)
        assertEquals(listOf(1, 1, 1), listOf(page.waitingCases, page.open, page.check))
        assertEquals(listOf("pay-twice", "empty"), cases.cases.filter { it.onScreen }.map { it.id })
    }

    @Test
    fun findsTheSameRowAgainAndNotAnother() {
        val tree = orders().tree
        val anchor = Answers.page(read("answers/page.json")).entries.single().element!!
        assertEquals(260.0, tree.nodes[tree.locate(anchor)!!].node.frame.y, 0.0)
        assertNull(tree.locate(anchor.copy(near = listOf("Order 9", "Open"), nearOnlyHere = listOf("Order 9"))))
    }

    @Test
    fun goesToTheOneAroundAndBack() {
        val tree = orders().tree
        val button = tree.target(secondPay)!!
        val row = tree.larger(button)!!
        assertEquals("listitem", tree.nodes[row].node.role)
        assertEquals(button, tree.smaller(row, secondPay))
    }

    @Test
    fun marksAnAreaByWhatItCovers() {
        val mark = orders().mark(MarkRect(10.0, 250.0, 200.0, 70.0))
        assertEquals(listOf("Order 2", "Open"), mark.mark?.covers)
        assertEquals("listitem", mark.element?.role)
        assertEquals(listOf("OrderCard", "OrdersPage"), mark.components)
    }

    @Test
    fun onlyWhatIsOnTopTakesTheFinger() {
        val behind = ScreenNode(MarkRect(0.0, 500.0, 50.0, 50.0), role = "button", name = "Behind")
        val title = ScreenNode(MarkRect(0.0, 420.0, 400.0, 40.0), "Text", "heading", "Refund", "Refund")
        val dialog = ScreenNode(MarkRect(0.0, 400.0, 400.0, 400.0), isDialog = true, children = listOf(title))
        val tree = ScreenTree(ScreenNode(MarkRect(0.0, 0.0, 400.0, 800.0), children = listOf(behind, dialog)), emptyList())
        assertEquals("Refund", tree.describe(tree.target(MarkPoint(10.0, 510.0))!!).insideDialog)
        assertEquals("Refund", tree.title)
    }

    @Test
    fun readsTheAddressFromTheNameOfTheScreen() {
        assertEquals(listOf("/sea-session-request", "/home", null, null), listOf("SeaSessionRequestPage", "HomePage", "Page", "OrderCard").map(ScreenPath::of))
    }
}
