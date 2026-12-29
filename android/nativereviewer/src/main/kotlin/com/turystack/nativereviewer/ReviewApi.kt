package com.turystack.nativereviewer

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

internal class ReviewFailure(override val message: String) : Exception(message)

/** The routes of the server on the computer, the same ones the bar of react-reviewer has. `adb reverse` brings them here. */
internal class ReviewApi(port: Int) {
    private val origin = "http://localhost:$port"

    private fun encoded(text: String) = URLEncoder.encode(text, "UTF-8").replace("+", "%20")

    private fun path(vararg parts: String) = parts.joinToString("/", transform = ::encoded)

    private fun screen(route: String, app: String, path: String) = "$route?app=${encoded(app)}&path=${encoded(path)}"

    private suspend fun ask(path: String, method: String = "GET", body: JsonObject? = null): ByteArray = withContext(Dispatchers.IO) {
        val connection = URL("$origin/@native-reviewer/$path").openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 2_000
            connection.readTimeout = 20_000
            connection.requestMethod = method
            if (method != "GET") {
                // The server refuses a write that does not say where it comes from.
                connection.setRequestProperty("Origin", origin)
                connection.setRequestProperty("Content-Type", "application/json")
                connection.doOutput = true
                connection.outputStream.use { it.write((body ?: buildJsonObject {}).toString().toByteArray()) }
            }
            val status = connection.responseCode
            if (status in 200..299) {
                connection.inputStream.use { it.readBytes() }
            } else {
                val answer = connection.errorStream?.use { it.readBytes().decodeToString() }.orEmpty()
                val message = runCatching { Json.parseToJsonElement(answer).textOrNull("message") }.getOrNull()
                throw ReviewFailure(message ?: "The server refused the request ($status).")
            }
        } catch (_: IOException) {
            throw ReviewFailure("The review server did not answer. Try again.")
        } finally {
            connection.disconnect()
        }
    }

    private suspend fun read(path: String): JsonElement = Json.parseToJsonElement(ask(path).decodeToString())

    suspend fun page(app: String, path: String): PageState = Answers.page(read(screen("page", app, path)))

    suspend fun rounds(): List<ReviewRound> = Answers.rounds(read("rounds"))

    suspend fun cases(app: String, path: String): List<CaseFile> = Answers.cases(read(screen("cases", app, path)))

    /** The number the mark was given. */
    suspend fun create(mark: NewMark, crop: String?, screen: String?): Int {
        val body = buildJsonObject {
            put("mark", mark.json())
            put("screenshots", buildJsonObject {
                put("crop", crop)
                put("screen", screen)
            })
        }
        return Json.parseToJsonElement(ask("marks", "POST", body).decodeToString()).at("mark")!!.number("number").toInt()
    }

    suspend fun change(round: String, id: String, action: String, comment: String? = null, scope: MarkScope? = null) {
        ask(path("marks", round, id), "PATCH", buildJsonObject {
            put("action", action)
            comment?.let { put("comment", it) }
            scope?.let { put("scope", it.json()) }
        })
    }

    suspend fun remove(round: String, id: String) {
        ask(path("marks", round, id), "DELETE")
    }

    suspend fun finish() {
        ask("finish", "POST")
    }

    /** With the text the person had on the screen: another one is not what they answered. A [comment] says it is wrong. */
    suspend fun answer(file: String, case: ReviewCase, comment: String?) {
        ask(path("cases", file, case.id), "PATCH", buildJsonObject {
            put("answer", if (comment == null) "right" else "wrong")
            comment?.let { put("comment", it) }
            put("given", case.given)
            put("then", case.then)
        })
    }

    suspend fun addCase(file: String, path: String, text: String) {
        ask(path("cases", file), "POST", buildJsonObject {
            put("path", path)
            put("text", text)
        })
    }

    suspend fun removeCase(file: String, id: String) {
        ask(path("cases", file, id), "DELETE")
    }

    suspend fun screenshot(round: String, name: String): Bitmap? = ask(path("files", round, name)).let { BitmapFactory.decodeByteArray(it, 0, it.size) }
}
