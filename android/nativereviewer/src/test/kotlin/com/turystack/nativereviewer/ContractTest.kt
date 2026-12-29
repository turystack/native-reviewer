package com.turystack.nativereviewer

import java.io.File
import java.time.LocalDate
import java.time.ZoneOffset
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

    @Test
    fun aComposableOfTheAppByWhatTheCompilerLeavesOnIt() {
        assertEquals("OrdersPage", ComponentNames.ownName("C(OrdersPage)68@3325L18,70@3391L467:Orders.kt#j5t5am"))
        assertEquals("OrderCard", ComponentNames.ownName("C(OrderCard):Orders.kt#j5t5am"))
        for (other in listOf(
            "CC(ReusableComposeNode)P(1,2)355@14017L9:Composables.kt#9igjgp", "CC(Row)P(2,1,3)99@5124L58:Row.kt#2w3rfo", "CC(remember):Orders.kt#9igjgp",
            "C(rememberOrders)10@1L2:Orders.kt#j5t5am", "C68@3325L18:Orders.kt#j5t5am", "C(OrdersPage)", "", "C(TuryDisabledReasonTooltipBox)P(1):T.kt#hfzfhw",
        )) assertEquals(other, null, ComponentNames.ownName(other))
    }

    @Test
    fun saysTheDayTheShortWay() {
        val today = LocalDate.of(2026, 12, 29)
        fun day(text: String?) = ReviewWords.day(text, today, ZoneOffset.UTC)
        assertEquals(listOf("Today", "Yesterday", "Dec 23", "Dec 29, 2025"), listOf("2026-12-29T14:02:11.000Z", "2026-12-28T23:59:00Z", "2026-12-23T10:00:00Z", "2025-12-29T10:00:00Z").map(::day))
        assertEquals(listOf("", ""), listOf(day(null), day("soon")))
    }

    @Test
    fun tellsAConversationInOrder() {
        val mark = Answers.rounds(Json.parseToJsonElement(File(folder, "answers/rounds.json").readText()))[0].marks[0]
        assertEquals(listOf("Agent", "Someone", "What was done"), mark.talk().map { it.name })
        assertEquals("What was done", mark.copy(resolution = mark.resolution!!.copy(resolvedAt = null)).talk().last().name)
    }

    @Test
    fun whatIsOnTopGoesFirst() {
        val whole = MarkRect(0.0, 0.0, 400.0, 800.0)
        val components = listOf(
            ScreenComponent("HomePage", whole), ScreenComponent("OrderCard", MarkRect(0.0, 500.0, 400.0, 100.0)),
            ScreenComponent("FilterSheet", MarkRect(0.0, 400.0, 400.0, 400.0), layer = 1), ScreenComponent("FilterChip", MarkRect(10.0, 510.0, 80.0, 30.0), layer = 1),
        )
        val tree = ScreenTree(ScreenNode(whole), components)
        assertEquals(listOf("FilterChip", "FilterSheet", "OrderCard", "HomePage"), tree.components(MarkRect(20.0, 515.0, 20.0, 10.0)))
    }

    @Test
    fun theAddressIsTheOneOfTheScreenOnTop() {
        fun path(vararg names: String) = ScreenPath.of(names.map { ScreenComponent(it, MarkRect(0.0, 0.0, 400.0, 800.0)) })
        assertEquals("/home", path("HomePage", "TuryPage"))
        assertEquals("/orders", path("HomePage", "TuryPage", "OrdersPage", "TuryPage", "OrderCard"))
        assertEquals("/detail", path("DetailPage", "TuryPage", "PageScreen"))
        assertEquals("/", path("TuryPage"))
    }
}
