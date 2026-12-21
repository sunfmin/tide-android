package dev.tide.test

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.os.Bundle
import android.os.Process
import dev.tide.todo.PersonalStore
import dev.tide.todo.TodoModel

/** Two independent instrumentation launches exercise the real store in a private test file. */
class TodoRunner : ComposeRunner() {
    private var phase: String? = null

    override fun onCreate(args: Bundle?) {
        phase = args?.getString("tide_storage")
        super.onCreate(args)
    }

    override fun onStart() {
        if (phase == null) return super.onStart()
        val result = Bundle()
        val isolated = object : ContextWrapper(targetContext) {
            override fun getSharedPreferences(name: String, mode: Int) =
                super.getSharedPreferences("probe." + name, Context.MODE_PRIVATE)
        }
        val prefs = isolated.getSharedPreferences("tide.tasks", 0)
        try {
            when (phase) {
                "write" -> {
                    check(prefs.edit().clear().commit())
                    val model = TodoModel(PersonalStore(isolated), null)
                    check(model.list.rows.isEmpty())
                    model.action("add")
                    model.type("  试读第一章  ")
                    model.action("save")
                    model.action("toggle-1")
                    // A synchronous marker waits for the preceding apply() to reach disk.
                    check(prefs.edit().putInt("probePid", Process.myPid()).commit())
                }
                "read" -> {
                    check(prefs.getInt("probePid", -1) !in listOf(-1, Process.myPid()))
                    val model = TodoModel(PersonalStore(isolated), null)
                    val item = model.list.rows.single()
                    check(item.id == 1 && item.title == "试读第一章" && item.done)
                    model.action("edit-1")
                    model.type("修改后的草稿")
                    val saved = Bundle().also(model::remember)
                    val rotated = TodoModel(PersonalStore(isolated), saved)
                    check(rotated.page == "edit" && rotated.draft == "修改后的草稿")
                    rotated.action("delete")
                    rotated.action("remove")
                    val restarted = TodoModel(PersonalStore(isolated), null)
                    check(restarted.list.rows.isEmpty() && restarted.list.nextId == 2)
                    check(prefs.edit().putString("list.v1", "{broken").commit())
                    val broken = TodoModel(PersonalStore(isolated), null)
                    broken.action("retry")
                    check(broken.page == "error" && prefs.getString("list.v1", "") == "{broken")
                    check(prefs.edit().clear().commit())
                }
                else -> error("Specify write then read")
            }
            result.putString("tide_storage", phase)
            finish(Activity.RESULT_OK, result)
        } catch (error: Throwable) {
            result.putString("tide_error", error.toString())
            finish(Activity.RESULT_CANCELED, result)
        }
    }
}
