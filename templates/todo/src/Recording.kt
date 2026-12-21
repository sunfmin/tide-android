package dev.tide.todo

import android.content.Context
import android.os.Bundle
import android.util.AtomicFile
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/** A recording only observes this fixture model. It never hooks into the system keyboard. */
internal class Recording(private val fixture: String, saved: Bundle?) {
    private val steps = JSONArray(saved?.getString("steps") ?: "[]")
    var size by mutableIntStateOf(steps.length())
        private set
    val full get() = size >= 100
    val acceptsInput get() = !full || steps.optJSONObject(size - 1)?.has("input") == true

    fun remember(out: Bundle) { out.putString("steps", steps.toString()) }

    fun change(action: String?, beforeId: Int, model: TodoModel) {
        val event = JSONObject().put("expect", model.page)
        if (action == null) event.put("input", "title").put("text", model.draft)
        else event.put("tap", action)

        val check = JSONObject()
        when (model.page) {
            "list" -> {
                check.put("count", model.list.rows.size)
                check.put("visible", JSONArray(model.visible.map { it.id }))
                if (action == "remove") check.put("absent", beforeId)
                val changed = when {
                    action == "save" -> if (beforeId == 0) model.list.rows.first().id else beforeId
                    action?.startsWith("toggle-") == true -> action.removePrefix("toggle-").toInt()
                    else -> null
                }
                model.list.rows.singleOrNull { it.id == changed }?.let {
                    check.put("id", it.id).put("title", it.title).put("done", it.done)
                }
            }
            "create", "edit" -> check.put("draft", model.draft).put("saveEnabled", model.canSave)
            "confirm" -> check.put("id", model.selected)
        }
        if (check.length() > 0) event.put("check", check)
        // A complete field replacement represents one input step, including IME composition.
        val replace = action == null && steps.optJSONObject(size - 1)?.has("input") == true
        if (replace) steps.put(size - 1, event) else steps.put(event)
        size = steps.length()
    }

    fun save(context: Context): String {
        check(size in 1..100)
        val dir = File(context.filesDir, "tide-recordings")
        check(dir.isDirectory || dir.mkdirs())
        val id = "r" + System.currentTimeMillis() + "-" + UUID.randomUUID().toString().take(8)
        val path = File(dir, "$id.json")
        check(!path.exists())
        val file = AtomicFile(path)
        val payload = JSONObject().put("version", 1).put("kind", "todo")
            .put("fixture", fixture).put("steps", steps).toString().toByteArray()
        val stream = file.startWrite()
        try {
            stream.write(payload)
            file.finishWrite(stream)
        } catch (problem: Exception) {
            file.failWrite(stream)
            throw problem
        }
        return id
    }
}

@Composable
internal fun StartRecording(start: () -> Unit) {
    var explain by remember { mutableStateOf(false) }
    TextButton(onClick = { explain = true }, modifier = Modifier.testTag("tide.action:record-start")) {
        Box(Modifier.size(9.dp).background(MaterialTheme.colorScheme.error, CircleShape))
        Spacer(Modifier.width(7.dp))
        Text("录制", fontSize = 15.sp)
    }
    if (explain) {
        AlertDialog(
            onDismissRequest = { explain = false },
            title = { Text("录制测试流程") },
            text = { Text("将打开独立的示例清单，不影响个人待办。点「完成」会在本机保存操作和输入的任务标题。请使用示例文字。") },
            confirmButton = { TextButton({ explain = false; start() }) { Text("开始录制") } },
            dismissButton = { TextButton({ explain = false }) { Text("取消") } }
        )
    }
}

@Composable
internal fun RecordingBar(recording: Recording, home: Boolean, exit: () -> Unit) {
    val context = LocalContext.current
    var discard by remember { mutableStateOf(false) }
    var saved by rememberSaveable { mutableStateOf(false) }
    BackHandler((home || recording.full) && !saved) {
        if (recording.size == 0) exit() else discard = true
    }
    Surface(color = MaterialTheme.colorScheme.secondaryContainer,
        shape = RoundedCornerShape(18.dp), modifier = Modifier.padding(top = 8.dp).fillMaxWidth()) {
        Row(Modifier.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Spacer(Modifier.width(6.dp))
            Box(Modifier.size(9.dp).background(MaterialTheme.colorScheme.error, CircleShape))
            Spacer(Modifier.width(7.dp))
            Text(if (recording.full) "已满 100 步" else "录制中 · ${recording.size} 步",
                Modifier.weight(1f), style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.Bold)
            TextButton({ if (recording.size == 0) exit() else discard = true }) { Text("放弃") }
            TextButton(
                onClick = {
                    if (saved) return@TextButton
                    try {
                        recording.save(context)
                        saved = true
                    } catch (e: Exception) {
                        Toast.makeText(context, "保存失败，录制仍在，请重试", Toast.LENGTH_LONG).show()
                    }
                },
                enabled = recording.size > 0 && !saved,
                modifier = Modifier.testTag("tide.action:record-save")
            ) { Text("完成") }
        }
    }
    if (discard) {
        AlertDialog(onDismissRequest = { discard = false },
            title = { Text("放弃这次录制？") },
            text = { Text("本次操作不会保存。") },
            confirmButton = { TextButton(exit) { Text("放弃录制") } },
            dismissButton = { TextButton({ discard = false }) { Text("继续录制") } })
    }
    if (saved) {
        AlertDialog(onDismissRequest = exit, title = { Text("已保存 ${recording.size} 步") },
            text = { Text("回到项目目录，运行以下命令导入为测试用例。\n\ntide-android record . --mode import") },
            confirmButton = { TextButton(exit) { Text("知道了") } })
    }
}
