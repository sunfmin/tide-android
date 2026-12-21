package dev.tide.todo

import android.content.Context
import android.os.Bundle
import androidx.compose.runtime.*
import org.json.JSONArray
import org.json.JSONObject

internal data class Task(val id: Int, val title: String, val done: Boolean)

internal data class TaskList(val rows: List<Task>, val nextId: Int) {
    fun encode(): String {
        val items = JSONArray()
        for (row in rows) items.put(JSONObject().put("id", row.id)
            .put("title", row.title).put("done", row.done))
        return JSONObject().put("items", items).put("nextId", nextId).toString()
    }

    companion object {
        val Empty = TaskList(emptyList(), 1)

        fun read(data: JSONObject): TaskList {
            val array = data.getJSONArray("items")
            val ids = mutableSetOf<Int>()
            val rows = List(array.length()) { i ->
                val item = array.getJSONObject(i)
                val task = Task(item.getInt("id"), item.getString("title"), item.getBoolean("done"))
                require(task.id in 1 until Int.MAX_VALUE && ids.add(task.id))
                require(task.title.isNotBlank() && validDraft(task.title))
                task
            }
            val high = ids.maxOrNull() ?: 0
            val next = if (data.has("nextId")) data.getInt("nextId") else high + 1
            require(next > high)
            return TaskList(rows, next)
        }
    }
}

internal fun validDraft(text: String): Boolean =
    text.length <= 120 && text.none { it == '\n' || it == '\r' || it == '\u0000' }

internal interface TaskStore {
    fun load(): TaskList
    fun save(list: TaskList)
}

// Only normal launches construct this store. Tests cannot replace a user's list.
internal class PersonalStore(context: Context) : TaskStore {
    private val prefs = context.getSharedPreferences("tide.tasks", Context.MODE_PRIVATE)
    override fun load() = prefs.getString("list.v1", null)?.let { TaskList.read(JSONObject(it)) }
        ?: TaskList.Empty

    override fun save(list: TaskList) {
        prefs.edit().putString("list.v1", list.encode()).apply()
    }
}

internal class FixtureStore(app: JSONObject, fixture: String, saved: Bundle?) : TaskStore {
    private var failed = fixture == "loadError" && saved?.getBoolean("retried") != true
    private var list = saved?.getString("fixtureList")?.let { TaskList.read(JSONObject(it)) }
        ?: if (fixture == "empty") TaskList.Empty else TaskList.read(app)

    override fun load(): TaskList {
        if (failed) {
            failed = false
            throw IllegalStateException("Deliberate first-load failure in a test fixture")
        }
        return list
    }

    override fun save(list: TaskList) { this.list = list }
}

internal class TodoModel(private val store: TaskStore, saved: Bundle?, val recording: Recording? = null) {
    var list by mutableStateOf(TaskList.Empty)
        private set
    var page by mutableStateOf("list")
        private set
    var filter by mutableStateOf("all")
        private set
    var selected by mutableIntStateOf(0)
        private set
    var draft by mutableStateOf("")
        private set
    val canSave get() = draft.isNotBlank() && (page == "edit" || list.nextId < Int.MAX_VALUE)
    val current get() = list.rows.singleOrNull { it.id == selected }
    val visible get() = list.rows.filter { filter == "all" || it.done == (filter == "done") }

    init {
        require(recording == null || store is FixtureStore)
        load()
        if (saved != null && page != "error") {
            filter = saved.getString("filter", "all")
            val restored = saved.getString("page", "list")
            selected = saved.getInt("selected")
            if (restored == "create" || (restored in listOf("edit", "confirm") && current != null)) {
                page = restored
                draft = saved.getString("draft", "")
            }
        }
    }

    fun remember(out: Bundle) {
        recording?.remember(out)
        out.putString("page", page)
        out.putString("filter", filter)
        out.putString("draft", draft)
        out.putInt("selected", selected)
        if (store is FixtureStore && page != "error") {
            out.putString("fixtureList", list.encode())
            out.putBoolean("retried", true)
        }
    }

    private fun load() {
        try {
            list = store.load()
            close()
        } catch (problem: Exception) {
            // Do not overwrite unreadable data with a fresh empty list.
            page = "error"
        }
    }

    private fun close() {
        selected = 0
        draft = ""
        page = "list"
    }

    private fun replace(value: TaskList) {
        store.save(value)
        list = value
    }

    fun type(value: String) {
        if (recording?.acceptsInput == false || draft == value) return
        if (page in listOf("create", "edit") && validDraft(value)) {
            draft = value
            recording?.change(null, selected, this)
        }
    }

    fun action(id: String) {
        if (recording?.full == true) return
        val before = selected
        if (id == "save" && !canSave) return
        when (page) {
            "list" -> when (id) {
                "add" -> page = "create"
                "open", "done", "all" -> filter = id
                else -> {
                    val row = visible.singleOrNull { id == "edit-" + it.id || id == "toggle-" + it.id } ?: return
                    if (id.startsWith("toggle-")) {
                        replace(list.copy(rows = list.rows.map { if (it.id == row.id) it.copy(done = !it.done) else it }))
                    } else {
                        selected = row.id
                        draft = row.title
                        page = "edit"
                    }
                }
            }
            "create", "edit" -> when (id) {
                "cancel" -> close()
                "delete" -> if (page == "edit") page = "confirm"
                "save" -> if (canSave) {
                    val title = draft.trim()
                    if (page == "create") {
                        val item = Task(list.nextId, title, false)
                        replace(TaskList(listOf(item) + list.rows, list.nextId + 1))
                        filter = "all"
                    } else {
                        replace(list.copy(rows = list.rows.map { if (it.id == selected) it.copy(title = title) else it }))
                    }
                    close()
                }
            }
            "confirm" -> when (id) {
                "keep" -> page = "edit"
                "remove" -> {
                    replace(list.copy(rows = list.rows.filterNot { it.id == selected }))
                    close()
                }
            }
            "error" -> if (id == "retry") load()
        }
        recording?.change(id, before, this)
    }
}
