package dev.tide.test

import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.*
import org.json.JSONObject

/** Inspect only the target activity's merged Compose tree on its main thread. */
class ComposeRunner : DeviceRunner() {
    private var scrolling = false

    private fun semantics(view: View): SemanticsNode? {
        if (view is ViewRootForTest) return view.semanticsOwner.rootSemanticsNode
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) semantics(view.getChildAt(i))?.let { return it }
        }
        return null
    }

    private fun nodes() = buildList {
        fun visit(node: SemanticsNode) {
            add(node)
            node.children.forEach(::visit)
        }
        visit(semantics(root()) ?: error("missing Compose view"))
    }

    private val SemanticsNode.tag get() = config.getOrNull(SemanticsProperties.TestTag)
    private val SemanticsNode.text get() = config.getOrNull(SemanticsProperties.Text)?.map { it.text }.orEmpty()
    private val SemanticsNode.enabled get() = SemanticsProperties.Disabled !in config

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

    private fun button(tree: List<SemanticsNode>, id: String) =
        tree.singleOrNull { it.tag == "tide.action:$id" && it.enabled }
            ?: error("missing or duplicate button $id")

    override fun reveal(id: String) {
        scrolling = false
        val tree = nodes()
        val node = button(tree, id)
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
