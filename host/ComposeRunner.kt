package dev.tide.test

import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.*
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.AnnotatedString
import org.json.JSONObject
import org.json.JSONArray

/** Inspect only the target activity's merged Compose tree on its main thread. */
open class ComposeRunner : DeviceRunner() {
    private var scrolling = false

    private fun semantics(view: View): SemanticsNode? {
        if (view is ViewRootForTest) return view.semanticsOwner.rootSemanticsNode
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) semantics(view.getChildAt(i))?.let { return it }
        }
        return null
    }

    internal fun nodes() = buildList {
        fun visit(node: SemanticsNode) {
            add(node)
            node.children.forEach(::visit)
        }
        visit(semantics(root()) ?: error("missing Compose view"))
    }

    private val SemanticsNode.tag get() = config.getOrNull(SemanticsProperties.TestTag)
    private val SemanticsNode.text get() = config.getOrNull(SemanticsProperties.Text)?.map { it.text }.orEmpty()
    private val SemanticsNode.enabled get() = SemanticsProperties.Disabled !in config

    override fun live(channel: String, app: JSONObject, scenarios: JSONArray) {
        Live(this, app, scenarios).serve(channel)
    }

    internal fun fillTitle(value: String) = input("title", value)

    override fun checkScene(id: String, scene: JSONObject) {
        val tree = nodes()
        if (variant != "system") {
            val theme = tree.mapNotNull { it.tag }.singleOrNull { it.startsWith("tide.theme:") }
                ?: error("missing tide.theme tag for display override")
            val parts = theme.split(':')
            val matches = when (variant) {
                "light", "dark" -> parts.getOrNull(1) == variant
                "large" -> parts.getOrNull(2)?.toFloatOrNull() == 1.5f
                else -> false
            }
            check(matches) { "expected display variant $variant, found $theme" }
        }
        val pages = tree.mapNotNull { it.tag }.filter { it.startsWith("tide.scene:") }
        check(pages == listOf("tide.scene:$id")) { "expected $id, found $pages" }
        expectedState?.let { return checkTodo(tree, id, scene, it) }
        val buttons = tree.filter { SemanticsActions.OnClick in it.config }
        val texts = tree.filterNot { it in buttons }.flatMap { it.text }
        for (key in listOf("title", "kicker", "body")) {
            check(scene.getString(key) in texts) { "wrong $key for $id" }
        }
        val actions = scene.getJSONArray("actions")
        check(buttons.size == actions.length()) { "unexpected button count for $id" }
        buttons.forEachIndexed { index, node ->
            val action = actions.getJSONObject(index)
            val name = action.getString("id")
            check(node.enabled && node.tag == "tide.action:$name" &&
                node.text == listOf(action.getString("label"))) { "wrong or disabled button $name" }
        }
    }

    private fun List<SemanticsNode>.tagged(id: String) =
        singleOrNull { it.tag == id } ?: error("missing or duplicate control $id")

    private fun checkTodo(tree: List<SemanticsNode>, id: String, scene: JSONObject, state: JSONObject) {
        check(tree.any { scene.getString("title") in it.text && SemanticsProperties.Heading in it.config }) {
            "wrong heading for $id"
        }
        fun action(key: String, text: String, enabled: Boolean = true): SemanticsNode {
            val node = tree.tagged("tide.action:$key")
            check(SemanticsActions.OnClick in node.config && node.enabled == enabled && text in node.text) {
                "incorrect label or enabled state for $key"
            }
            return node
        }
        val items = state.getJSONArray("items")
        when (id) {
            "list" -> {
                action("add", "新建待办")
                for ((key, label) in mapOf("all" to "全部", "open" to "待完成", "done" to "已完成")) {
                    val tab = action(key, label)
                    check(tab.config.getOrNull(SemanticsProperties.Selected) == (state.getString("filter") == key)) {
                        "wrong active filter $key"
                    }
                }
                val progress = "已完成 " + state.getInt("completed") + " / " + state.getInt("count")
                check(progress in tree.tagged("tide.progress").text) { "expected $progress" }
                val keys = List(items.length()) { i -> items.getJSONObject(i).getInt("id") }
                for (prefix in listOf("edit-", "toggle-")) {
                    val actual = tree.mapNotNull { it.tag }.filter { it.startsWith("tide.action:$prefix") }
                    check(actual == keys.map { "tide.action:$prefix$it" }) { "wrong visible tasks or order: $actual" }
                }
                keys.forEachIndexed { index, key ->
                    val row = items.getJSONObject(index)
                    action("edit-$key", row.getString("title"))
                    val box = button(tree, "toggle-$key")
                    val expected = if (row.getBoolean("done")) ToggleableState.On else ToggleableState.Off
                    check(box.config.getOrNull(SemanticsProperties.ToggleableState) == expected &&
                        SemanticsActions.OnClick in box.config) { "wrong completion state for $key" }
                }
            }
            "create", "edit" -> {
                val field = tree.tagged("tide.input:title")
                check(field.config.getOrNull(SemanticsProperties.EditableText)?.text == state.getString("draft")
                    && SemanticsActions.SetText in field.config) { "wrong title input or draft" }
                action("save", "保存", state.getBoolean("saveEnabled"))
                action("cancel", "取消")
                if (id == "edit") action("delete", "删除待办")
            }
            "confirm" -> {
                val selected = (0 until items.length()).map { items.getJSONObject(it) }
                    .single { it.getInt("id") == state.getInt("selected") }
                check(selected.getString("title") in tree.tagged("tide.selected").text) { "wrong task to delete" }
                action("remove", "确认删除")
                action("keep", "保留待办")
            }
            "error" -> action("retry", "重试")
            else -> error("unknown task page $id")
        }
    }

    override fun input(field: String, text: String) {
        ui {
            val node = nodes().tagged("tide.input:$field")
            check(root().hasWindowFocus() && node.enabled && !node.boundsInWindow.isEmpty &&
                node.config.getOrNull(SemanticsActions.SetText)?.action?.invoke(AnnotatedString(text)) == true) {
                "cannot enter text in $field"
            }
        }
        waitForIdleSync()
    }

    private fun button(tree: List<SemanticsNode>, id: String) =
        tree.singleOrNull { it.tag == "tide.action:$id" && it.enabled }
            ?: error("missing or duplicate button $id")

    override fun reveal(id: String) {
        scrolling = false
        val tree = nodes()
        val node = button(tree, id)
        if (node.boundsInWindow.height >= node.size.height - 1f && !node.boundsInWindow.isEmpty) return
        val scroll = tree.firstOrNull { SemanticsActions.ScrollBy in it.config } ?: return
        val viewport = scroll.boundsInWindow
        val top = node.positionInWindow.y
        val bottom = top + node.size.height
        if (top < viewport.top || bottom > viewport.bottom) {
            val axis = scroll.config[SemanticsProperties.VerticalScrollAxisRange]
            val offset = axis.value()
            // Animating past the end keeps consuming touches even when pixels stop moving.
            val desired = offset + (top + bottom) / 2f - viewport.center.y
            val delta = desired.coerceIn(0f, axis.maxValue()) - offset
            check(scroll.config[SemanticsActions.ScrollBy].action?.invoke(0f, delta) == true) {
                "cannot scroll to $id"
            }
            scrolling = true
        }
    }

    // ScrollBy starts a coroutine. An idle main queue can precede the first frame.
    // Wait on the instrumentation thread until the visible target stops moving.
    override fun waitForReveal(id: String) {
        super.waitForReveal(id)
        if (!scrolling) return
        val deadline = SystemClock.uptimeMillis() + 3500
        var last: Float? = null
        var stable = 0
        do {
            val y = ui {
                val node = button(nodes(), id)
                if (node.boundsInWindow.isEmpty) null else node.positionInWindow.y
            }
            stable = if (y != null && y == last) stable + 1 else 0
            if (stable >= 3) return
            last = y
            SystemClock.sleep(40)
        } while (SystemClock.uptimeMillis() < deadline)
        error("button not visible and stationary after scroll: $id")
    }

    override fun center(id: String): FloatArray {
        val bounds = button(nodes(), id).boundsInWindow
        check(!bounds.isEmpty) { "button offscreen: $id" }
        return floatArrayOf(bounds.center.x, bounds.center.y)
    }
}
