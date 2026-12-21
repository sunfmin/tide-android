package dev.tide.test

import android.view.View
import android.view.ViewGroup
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.*
import org.json.JSONObject

/** Inspect only the target activity's merged Compose tree on its main thread. */
class ComposeRunner : DeviceRunner() {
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
        val tree = nodes()
        val node = button(tree, id)
        val scroll = tree.firstOrNull { SemanticsActions.ScrollBy in it.config } ?: return
        val viewport = scroll.boundsInWindow
        val top = node.positionInWindow.y
        val bottom = top + node.size.height
        if (top < viewport.top || bottom > viewport.bottom) {
            val delta = (top + bottom) / 2f - viewport.center.y
            check(scroll.config[SemanticsActions.ScrollBy].action?.invoke(0f, delta) == true) {
                "cannot scroll to $id"
            }
        }
    }

    override fun center(id: String): FloatArray {
        val bounds = button(nodes(), id).boundsInWindow
        check(!bounds.isEmpty) { "button offscreen: $id" }
        return floatArrayOf(bounds.center.x, bounds.center.y)
    }
}
