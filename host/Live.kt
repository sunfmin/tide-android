package dev.tide.test

import android.content.res.Configuration
import android.graphics.Bitmap
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.os.Build
import android.os.SystemClock
import android.util.Base64
import androidx.compose.ui.semantics.*
import androidx.compose.ui.state.ToggleableState
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.security.SecureRandom
import kotlin.math.roundToInt

private const val ELEMENT = "element-6066-11e4-a52e-4f735466cecf"
private const val PROFILE = "1.5"
private fun obj(vararg pairs: Pair<String, Any?>) = JSONObject().apply { pairs.forEach { put(it.first, it.second) } }
private fun rect(x: Number, y: Number, w: Number, h: Number) =
    obj("x" to x, "y" to y, "width" to w, "height" to h)
private fun JSONArray.rows() = List(length()) { getJSONObject(it) }
private fun JSONArray.strings() = List(length()) { getString(it) }
private fun ByteArray.hex() = joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

private class Problem(val code: String, detail: String, val reason: String?, val extra: JSONObject) : Exception(detail)
private fun fail(code: String, detail: String, reason: String? = null, extra: JSONObject = JSONObject()): Nothing =
    throw Problem(code, detail, reason, extra)
private fun invalid(detail: String): Nothing = fail("invalid argument", detail)
private fun unsupported(): Nothing = fail("unsupported operation", "Outside the Android scene profile", "unsupported-feature")

private data class Step(val kind: String, val key: String, val value: String = "", val delta: Int = 0)
private data class Start(val title: String, val fixture: String, val steps: List<Step>)

private class Scene(val id: String, val target: JSONObject?, var scenario: String) {
    var mode = "light"
    var generation = 1
    var revision = 1
    var frame = 1
    var focus: String? = null
    var used = SystemClock.elapsedRealtime()
    val history = ArrayList<Step>()
    val timeouts = obj("implicit" to 0, "pageLoad" to 300000, "script" to 30000)
    fun element(key: String) = "$id.g$generation." +
        Base64.encodeToString(key.toByteArray(), Base64.NO_PADDING or Base64.URL_SAFE or Base64.NO_WRAP)
    fun change() { revision++; frame++ }
}

/** Only in the test APK. ADB connects this one private stream to the loopback provider.
 * All calls are serialized. A session switch reconstructs that client's own fixture. */
internal class Live(private val runner: ComposeRunner, app: JSONObject, tests: JSONArray) {
    private val sessions = mutableMapOf<String, Scene>()
    private val starts = linkedMapOf<String, Start>()
    private val random = SecureRandom()
    private val config = runner.targetContext.resources.configuration
    private val density = runner.targetContext.resources.displayMetrics.density
    private val night = config.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    private val runtime = obj("platform" to "android",
        "deviceFamily" to if (config.smallestScreenWidthDp >= 600) "tablet" else "phone",
        "osVersion" to Build.VERSION.RELEASE, "environment" to if (Build.FINGERPRINT.startsWith("generic") ||
            Build.MODEL.contains("Emulator") || Build.HARDWARE in listOf("goldfish", "ranchu")) "simulator" else "device")
    private lateinit var info: JSONObject
    private var current: Scene? = null
    private var events = JSONArray()
    private var width = 0
    private var height = 0
    private val provider get() = info.getString("provider")

    init {
        val todo = app.optString("kind") == "todo"
        if (todo) {
            starts["sample"] = Start("示例清单", "sample", emptyList())
            starts["empty"] = Start("空清单", "empty", emptyList())
            starts["loadError"] = Start("读取失败", "loadError", emptyList())
        } else starts["home"] = Start(app.getString("name"), "", emptyList())
        tests.rows().forEachIndexed { index, test ->
            val prefix = ArrayList<Step>()
            test.getJSONArray("steps").rows().forEachIndexed { n, item ->
                val action = item.getString("tap")
                prefix += if (action == "input:title") Step("type", "title", item.getString("text"))
                    else Step("click", action)
                val title = app.getJSONObject("scenes").getJSONObject(item.getString("expect")).getString("title")
                starts["case-${index + 1}-${n + 1}"] = Start("${test.getString("name")} · ${n + 1} · $title",
                    test.optString("fixture", "sample"), prefix.toList())
            }
        }
    }

    fun serve(token: String) {
        require(token.matches(Regex("[0-9a-f]{64}")))
        LocalSocket().use { socket ->
            socket.connect(LocalSocketAddress("tide_android_" + token.take(32), LocalSocketAddress.Namespace.ABSTRACT))
            val input = socket.inputStream.bufferedReader()
            val output = socket.outputStream.bufferedWriter()
            fun reply(value: JSONObject) { output.write(value.toString()); output.newLine(); output.flush() }
            reply(obj("secret" to token.drop(32), "runtime" to runtime))
            info = JSONObject(input.readLine() ?: return)
            while (true) {
                val line = input.readLine() ?: break
                events = JSONArray()
                val response = try {
                    val ask = JSONObject(line)
                    val value = route(ask.getString("method"), ask.getString("path"), ask.getJSONObject("body"))
                    obj("status" to 200, "value" to (value ?: JSONObject.NULL), "events" to events)
                } catch (e: Exception) {
                    val error = e as? Problem ?: Problem("unknown error",
                        "Fixture unavailable. Keep the target activity visible and reset the scene.", null, JSONObject())
                    val status = when (error.code) {
                        "invalid argument", "invalid selector", "element not interactable" -> 400
                        "invalid session id", "no such element", "stale element reference", "unknown command" -> 404
                        else -> 500
                    }
                    obj("status" to status, "value" to obj("error" to error.code, "message" to error.message,
                        "stacktrace" to "", "data" to error.reason?.let { error.extra.put("reason", it) }))
                }
                reply(response)
            }
        }
    }

    private fun ready() {
        runner.waitForIdleSync()
        val until = SystemClock.uptimeMillis() + 4000
        do {
            if (runner.ui {
                val root = runner.root()
                if (!root.hasWindowFocus() || root.width == 0 || root.height == 0) false
                else {
                    width = root.width
                    height = root.height
                    runner.nodes().any { it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("tide.scene:") == true }
                }
            }) return
            SystemClock.sleep(40)
        } while (SystemClock.uptimeMillis() < until)
        fail("unknown error", "The test window is not focused")
    }

    private fun variant(mode: String) = obj("locale" to "zh-Hans",
        "width" to (width / density).roundToInt(), "height" to (height / density).roundToInt(),
        "appearance" to if (mode == "dark" || mode == "large" && night) "dark" else "light",
        "textCategory" to (if (mode == "large") 1.5f else config.fontScale).toString())
    private val modes get() = if (config.fontScale == 1.5f) listOf("light","dark") else listOf("light","dark","large")
    private fun state(s: Scene) = obj("provider" to provider, "session" to s.id, "scenario" to s.scenario,
        "variant" to variant(s.mode), "generation" to s.generation, "revision" to s.revision, "frame" to s.frame,
        "observation" to obj("target" to s.target, "runtime" to runtime, "textCategory" to variant(s.mode).getString("textCategory"),
            "bounds" to rect(0,0,width / density,height / density), "scale" to density,
            "limitations" to JSONArray(listOf("isolated-fixture","single-foreground-window","no-software-keyboard"))))

    private fun show(s: Scene) {
        if (current === s) return
        current = null
        val start = starts.getValue(s.scenario)
        runner.openFixture(start.fixture, s.mode)
        ready()
        (start.steps + s.history).forEach { perform(it) }
        current = s
    }

    private fun controls(s: Scene): List<JSONObject> = runner.ui {
        val root = runner.root()
        check(root.hasWindowFocus())
        val origin = IntArray(2).also(root::getLocationInWindow)
        runner.nodes().mapNotNull { node ->
            val spec = node.config
            val tag = spec.getOrNull(SemanticsProperties.TestTag).orEmpty()
            val text = spec.getOrNull(SemanticsProperties.Text).orEmpty().joinToString(" ") { it.text }
            val traits = mutableListOf<String>()
            val key: String
            val role: String
            var value: String? = null
            when {
                tag.startsWith("tide.action:") -> {
                    key = tag.removePrefix("tide.action:")
                    role = if (SemanticsProperties.ToggleableState in spec) "checkbox" else "button"
                    traits += role
                }
                tag == "tide.input:title" && SemanticsProperties.Password !in spec -> {
                    key = "title"; role = "textbox"; traits += "textField"
                    value = spec.getOrNull(SemanticsProperties.EditableText)?.text
                }
                SemanticsProperties.Heading in spec -> { key = "heading"; role = "heading"; traits += "header" }
                tag == "tide.progress" -> { key = "progress"; role = "status" }
                SemanticsActions.ScrollBy in spec -> { key = "scroll"; role = "list"; traits += "scrollable" }
                else -> return@mapNotNull null
            }
            if (SemanticsProperties.Disabled in spec) traits += "disabled"
            if (spec.getOrNull(SemanticsProperties.Selected) == true ||
                spec.getOrNull(SemanticsProperties.ToggleableState) == ToggleableState.On) traits += "selected"
            if (s.focus == key) traits += "focused"
            val b = node.boundsInWindow
            val label = spec.getOrNull(SemanticsProperties.ContentDescription)?.joinToString(" ")
                ?: text.ifBlank { if (role == "textbox") "待办内容" else key }
            obj("element" to s.element(key), "semanticId" to key, "role" to role, "label" to label,
                "traits" to JSONArray(traits), "value" to value, "rect" to rect(
                    (b.left - origin[0]) / density, (b.top - origin[1]) / density, b.width / density, b.height / density))
        }
    }

    private fun perform(step: Step) {
        when (step.kind) {
            "click" -> if (step.key != "title") runner.tap(step.key)
            "type", "clear" -> runner.fillTitle(step.value)
            "scroll" -> {
                val changed = runner.ui {
                    val scroll = runner.nodes().firstOrNull { SemanticsActions.ScrollBy in it.config }
                    scroll?.config?.getOrNull(SemanticsActions.ScrollBy)?.action?.invoke(0f, step.delta * density)
                }
                if (changed != true) fail("element not interactable", "No scroll container", "not-scrollable")
            }
        }
        SystemClock.sleep(if (step.kind == "scroll") 420 else 100)
        ready()
    }

    private fun action(s: Scene, node: JSONObject, kind: String, text: String = "", dy: Int = 0) {
        if (s.history.size >= 100) invalid("Reset the session after 100 steps")
        val key = node.getString("semanticId")
        val role = node.getString("role")
        if ("disabled" in node.getJSONArray("traits").strings())
            fail("element not interactable", "Disabled control")
        if (kind == "click" && role !in listOf("button", "checkbox", "textbox") ||
            kind in listOf("type","clear") && role != "textbox" || kind == "scroll" && role != "list")
            fail("element not interactable", "Unsupported action for $key")
        val next = if (kind == "type") node.optString("value") + text else ""
        if (next.length > 120 || next.any { it in "\n\r\u0000" }) invalid("Invalid title")
        val step = Step(kind, key, next, dy)
        try {
            perform(step)
        } catch (e: Exception) {
            current = null
            throw e
        }
        s.history += step
        s.focus = key.takeIf { role == "textbox" }
        s.change()
        val state = state(s)
        val input = obj("kind" to kind, "semanticId" to key, "redacted" to false)
        if (kind == "type") input.put("text", text)
        if (kind == "scroll") input.put("deltaX", 0).put("deltaY", dy)
        event("action", obj("state" to state, "action" to input, "outcome" to obj("changed" to true, "focus" to s.focus)))
        event("frame", state)
    }

    private fun event(name: String, fields: JSONObject) {
        events.put(obj("type" to "event", "method" to "moonlight:scene.$name", "params" to fields))
    }

    private fun capture(s: Scene, area: JSONObject? = null): JSONObject {
        // PixelCopy is restricted to the fixture activity, including when a client loses focus.
        ready()
        val full = runner.settledContent(true)
        val image = if (area == null) full else {
            val left = (area.getDouble("x") * density).roundToInt().coerceIn(0, full.width)
            val top = (area.getDouble("y") * density).roundToInt().coerceIn(0, full.height)
            val w = (area.getDouble("width") * density).roundToInt().coerceAtMost(full.width - left)
            val h = (area.getDouble("height") * density).roundToInt().coerceAtMost(full.height - top)
            if (w <= 0 || h <= 0) { full.recycle(); fail("element not interactable", "Element out of view") }
            Bitmap.createBitmap(full, left, top, w, h)
        }
        val bytes = try {
            ByteArrayOutputStream().use { out ->
                check(image.compress(Bitmap.CompressFormat.PNG, 100, out))
                out.toByteArray()
            }
        } finally {
            if (image !== full) image.recycle()
            full.recycle()
        }
        return obj("state" to state(s), "image" to Base64.encodeToString(bytes, Base64.NO_WRAP),
            "digest" to "sha256:" + MessageDigest.getInstance("SHA-256").digest(bytes).hex(),
            "pixelWidth" to width, "pixelHeight" to height)
    }

    private fun create(body: JSONObject): JSONObject {
        val caps = body.optJSONObject("capabilities")
        val args = caps?.optJSONObject("alwaysMatch") ?: JSONObject()
        caps?.optJSONArray("firstMatch")?.optJSONObject(0)?.let { first ->
            first.keys().forEach { args.put(it,first.get(it)) }
        }
        val version = args.optString("moonlight:profile", PROFILE)
        if (!version.matches(Regex("1(\\.[0-5])?"))) fail("session not created", "Unsupported profile",
            "version-skew", obj("supported" to JSONArray(listOf(PROFILE))))
        val requested = args.optJSONObject("moonlight:target")
        if (args.has("moonlight:target") && requested == null) invalid("Expected a target")
        if (requested != null) {
            if (requested.opt("platform") !is String || requested.opt("deviceFamily") !is String)
                invalid("Specify platform and device family")
            val accepted = requested.optJSONArray("accept")?.strings() ?: listOf("device")
            if (requested.optString("platform") != "android" ||
                requested.optString("deviceFamily") != runtime.getString("deviceFamily") ||
                runtime.getString("environment") != "device" || "device" !in accepted)
                fail("session not created", "No matching Android device", "target-unavailable",
                    obj("runtimes" to JSONArray().put(runtime)))
        }
        val scenario = args.optString("moonlight:scenario", starts.keys.first())
        if (scenario !in starts) fail("session not created", "Unknown scenario", "unknown-scenario")
        if (sessions.size >= 8) fail("session not created", "Close an unused session first")
        val id = ByteArray(16).also(random::nextBytes).hex()
        val s = Scene(id, requested, scenario)
        show(s)
        sessions[id] = s
        val answer = obj("browserName" to "moonlight", "moonlight:profile" to PROFILE, "moonlight:provider" to provider,
            "moonlight:scenario" to scenario, "moonlight:target" to requested, "moonlight:runtime" to runtime,
            "moonlight:app" to info.getJSONObject("app"),
            "moonlight:features" to JSONArray(listOf("discovery","inspection","frames","reload","actions","screenshots","scrolling","binding")))
        if (args.optBoolean("webSocketUrl")) answer.put("webSocketUrl",
            info.getString("url").replaceFirst("http://", "ws://") + "/session/" + id)
        return obj("sessionId" to id, "capabilities" to answer)
    }

    private fun select(s: Scene, body: JSONObject, operation: String): JSONObject {
        val requested = body.optJSONObject("target")
        if (requested != null && (requested.optString("platform") != s.target?.optString("platform") ||
            requested.optString("deviceFamily") != s.target?.optString("deviceFamily")))
            fail("invalid argument", "The target is fixed for this session", "target-switch")
        val key = if (operation == "select") body.optString("scenario") else s.scenario
        if (key !in starts) fail("invalid argument", "Unknown scenario", "unknown-scenario")
        val pick = body.optJSONObject("variant")
        val chosen = if (pick == null) s.mode else modes.firstOrNull { mode ->
            val offered = variant(mode)
            offered.keys().asSequence().all { it == "textCategory" && !pick.has(it) || offered.opt(it) == pick.opt(it) }
        } ?: invalid("Use a variant listed for this scene")
        val old = s.generation
        s.scenario = key
        s.mode = chosen
        if (operation != "reload") { s.history.clear(); s.focus = null }
        s.generation++
        current = null
        show(s)
        s.change()
        val updated = state(s)
        if (operation == "reload") event("reloaded", obj("previousGeneration" to old, "state" to updated))
        event("frame", updated)
        return updated
    }

    private fun resolve(s: Scene, ref: String): JSONObject {
        if (!ref.startsWith(s.id + ".")) fail("stale element reference","Foreign element","foreign-handle")
        if (!ref.startsWith("${s.id}.g${s.generation}."))
            fail("stale element reference", "Refresh the element reference", "stale-generation", obj("generation" to s.generation))
        return controls(s).singleOrNull { it.getString("element") == ref }
            ?: fail("stale element reference", "Control missing or ambiguous", "missing-target")
    }

    private fun actions(s: Scene, body: JSONObject) {
        val sources = body.optJSONArray("actions")?.rows() ?: invalid("Specify actions")
        if (sources.size != 1) unsupported()
        var pointed: JSONObject? = null
        var down = false
        for (move in sources.single().getJSONArray("actions").rows()) {
            when (move.getString("type")) {
                "pointerMove" -> {
                    val element = move.optJSONObject("origin")?.optString(ELEMENT)
                    pointed = if (element != null) resolve(s, element) else {
                        val x = move.optDouble("x")
                        val y = move.optDouble("y")
                        controls(s).lastOrNull {
                            val rect = it.getJSONObject("rect")
                            x >= rect.getDouble("x") && x < rect.getDouble("x") + rect.getDouble("width") &&
                            y >= rect.getDouble("y") && y < rect.getDouble("y") + rect.getDouble("height")
                        }
                    }
                }
                "pointerDown" -> down = true
                "pointerUp" -> {
                    if (!down) invalid("No pointer down")
                    action(s, pointed ?: fail("no such element", "No button here", "missing-target"), "click")
                    down = false
                }
                "keyDown" -> {
                    val field = controls(s).singleOrNull { it.getString("semanticId") == s.focus }
                        ?: fail("no such element", "Focus a field first", "missing-target")
                    action(s, field, "type", move.getString("value"))
                }
                "scroll" -> {
                    if (move.optInt("deltaX") != 0) unsupported()
                    val list = controls(s).firstOrNull { it.getString("role") == "list" }
                        ?: fail("element not interactable", "No list", "not-scrollable")
                    action(s, list, "scroll", dy = move.getInt("deltaY"))
                }
                "pause", "keyUp" -> Unit
                else -> unsupported()
            }
        }
    }

    private fun route(method: String, path: String, body: JSONObject): Any? {
        val now = SystemClock.elapsedRealtime()
        sessions.values.removeAll { now - it.used >= 600000L }
        if (path == "/status" && method == "GET") return obj("ready" to true, "message" to "Android fixture runner",
            "moonlight:profiles" to JSONArray(listOf(PROFILE)), "moonlight:provider" to provider,
            "moonlight:runtimes" to JSONArray().put(runtime))
        if (path == "/session" && method == "POST") return create(body)
        val parts = path.trim('/').split('/')
        if (parts.first() != "session" || parts.size < 2) fail("unknown command", "Use the scene endpoints")
        val s = sessions[parts[1]] ?: fail("invalid session id", "No such session")
        s.used = now
        if (method == "DELETE" && parts.size == 2) {
            sessions.remove(s.id)
            if (s === current) current = null
            return null
        }
        val op = method + " " + parts.drop(2).joinToString("/")
        if (op == "GET timeouts") return s.timeouts
        if (op == "POST timeouts") {
            body.keys().forEach {
                if (it !in listOf("implicit","script","pageLoad") || body.optLong(it,-1) < 0) invalid("Invalid timeout")
                s.timeouts.put(it,body.getLong(it))
            }
            return null
        }
        if (op == "GET window") return s.id
        if (op == "GET window/handles") return JSONArray(listOf(s.id))
        if (op == "GET moonlight/scenarios") return obj("scenarios" to JSONArray(starts.map { (id, start) ->
            obj("id" to id, "title" to start.title, "variants" to JSONArray(modes.map(::variant)))
        }))
        if (op in setOf("POST moonlight/select","POST moonlight/reset","POST moonlight/reload"))
            return select(s,body,parts.last())
        show(s)
        when (op) {
            "GET moonlight/state" -> return state(s)
            "GET moonlight/inspect" -> return obj("state" to state(s), "controls" to JSONArray(controls(s)))
            "GET moonlight/capture", "POST moonlight/capture" -> return capture(s)
            "GET screenshot" -> return capture(s).getString("image")
            "POST actions" -> { actions(s,body); return null }
            "DELETE actions" -> return null
            "GET element/active" -> return obj(ELEMENT to s.element(s.focus
                ?: fail("no such element","No element focused","missing-target")))
            "POST element", "POST elements" -> {
                if (body.optString("using") != "moonlight:semantic-id")
                    fail("invalid selector","Use moonlight:semantic-id","unsupported-feature")
                val id = body.optString("value")
                val matches = controls(s).filter { it.getString("semanticId") == id }.map { obj(ELEMENT to it.getString("element")) }
                if (op == "POST elements") return JSONArray(matches)
                if (matches.isEmpty()) fail("no such element","No matching control","missing-target")
                if (matches.size > 1) fail("invalid selector","Ambiguous control","ambiguous-target",obj("matches" to matches.size))
                return matches.first()
            }
        }
        if (parts.size != 5 || parts[2] != "element") unsupported()
        val control = resolve(s, parts[3])
        val traits = control.getJSONArray("traits").strings()
        return when (method + " " + parts.last()) {
            "GET rect" -> control.getJSONObject("rect")
            "GET text" -> control.optString("value",control.getString("label"))
            "GET selected" -> "selected" in traits
            "GET enabled" -> "disabled" !in traits
            "GET computedlabel" -> control.getString("label")
            "GET computedrole" -> control.getString("role")
            "GET screenshot" -> capture(s,control.getJSONObject("rect")).getString("image")
            "POST click", "POST clear" -> { action(s, control, parts.last()); null }
            "POST value" -> {
                action(s, control, "type", body.opt("text") as? String ?: invalid("Expected text"))
                null
            }
            else -> unsupported()
        }
    }
}
