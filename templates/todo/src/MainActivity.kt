package dev.tide.todo

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONObject

class MainActivity : ComponentActivity() {
    private lateinit var model: TodoModel

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = assets.open("app.json").bufferedReader().use { JSONObject(it.readText()) }
        val recording = BuildConfig.DEBUG && intent.getBooleanExtra("dev.tide.test.RECORD", false)
        val fixture = if (BuildConfig.DEBUG) {
            intent.getStringExtra("dev.tide.test.FIXTURE")?.takeIf { it in listOf("sample", "empty", "loadError") }
                ?: if (recording) "sample" else null
        } else null
        val variant = if (BuildConfig.DEBUG) intent.getStringExtra("dev.tide.test.VARIANT") else null
        val testing = BuildConfig.DEBUG && intent.getBooleanExtra("dev.tide.test.DRIVEN", false)
        val store = if (fixture != null) FixtureStore(app, fixture, savedInstanceState) else PersonalStore(this)
        model = TodoModel(store, savedInstanceState,
            if (recording) Recording(requireNotNull(fixture), savedInstanceState) else null)
        setContent {
            TodoTheme(window, variant) {
                BackHandler(model.page in listOf("create", "edit", "confirm")) {
                    model.action(if (model.page == "confirm") "keep" else "cancel")
                }
                val scheme = MaterialTheme.colorScheme
                val tone = if (scheme.background.luminance() < 0.5f) "dark" else "light"
                val scale = LocalDensity.current.fontScale
                val title = app.getJSONObject("scenes").getJSONObject(model.page).getString("title")
                Surface(
                    modifier = Modifier.fillMaxSize().testTag("tide.theme:$tone:$scale"),
                    color = scheme.background
                ) {
                    Box(contentAlignment = Alignment.TopCenter) {
                        key(model.page) {
                            Column(
                                Modifier.widthIn(max = if (wide && model.page == "list") 820.dp else 580.dp).fillMaxSize()
                                    .testTag("tide.scene:" + model.page).padding(horizontal = 20.dp)
                            ) {
                                model.recording?.let {
                                    RecordingBar(it, model.page == "list" || model.page == "error", ::finish)
                                }
                                when (model.page) {
                                    "list" -> Tasks(title, model, BuildConfig.DEBUG && fixture == null) {
                                        startActivity(Intent(this@MainActivity, MainActivity::class.java)
                                            .putExtra("dev.tide.test.RECORD", true))
                                    }
                                    "edit", "create" -> Editor(title, model, focus = fixture == null || (recording && !testing))
                                    "confirm", "error" -> Decision(title, model)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        model.remember(outState)
        super.onSaveInstanceState(outState)
    }
}

private val wide @Composable get() = LocalConfiguration.current.let {
    it.screenWidthDp >= 560 && it.screenWidthDp > it.screenHeightDp
}
private val palette @Composable get() = MaterialTheme.colorScheme
private val largeButton = Modifier.fillMaxWidth().heightIn(min = 56.dp)
private fun tag(id: String) = Modifier.testTag("tide.action:$id")

@Composable
private fun Heading(title: String) {
    Text(title, Modifier.semantics { heading() }, fontSize = if (wide) 22.sp else 27.sp, lineHeight = if (wide) 30.sp else 36.sp,
        fontWeight = FontWeight.Bold, color = palette.onBackground)
}

@Composable
private fun ColumnScope.Tasks(title: String, model: TodoModel, allowRecording: Boolean, start: () -> Unit) {
    val items = model.list.rows
    val done = items.count { it.done }
    val body = rememberScrollState()
    if (wide) {
        Row(Modifier.weight(1f).fillMaxWidth().verticalScroll(body).padding(vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            Column(Modifier.weight(0.44f), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                ListHeading(title, allowRecording, start)
                Progress(done, items.size)
                AddTask(model)
            }
            Column(Modifier.weight(0.56f), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                TaskItems(model)
            }
        }
    } else {
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(body).padding(top = 22.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp)
        ) {
            ListHeading(title, allowRecording, start)
            Progress(done, items.size)
            TaskItems(model)
        }
        Spacer(Modifier.height(12.dp))
        AddTask(model)
        Spacer(Modifier.height(22.dp))
    }
}

@Composable
private fun ListHeading(title: String, allowRecording: Boolean, start: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Image(painterResource(R.drawable.icon), null,
            Modifier.size(35.dp).clip(RoundedCornerShape(11.dp)))
        Spacer(Modifier.width(12.dp))
        Box(Modifier.weight(1f)) { Heading(title) }
        if (allowRecording) StartRecording(start)
    }
}

@Composable
private fun ColumnScope.TaskItems(model: TodoModel) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for ((id, label) in listOf("all" to "全部", "open" to "待完成", "done" to "已完成")) {
            val selected = model.filter == id
            Box(
                Modifier.weight(1f).heightIn(min = 48.dp).clip(CircleShape)
                    .background(if (selected) palette.primaryContainer else palette.background)
                    .then(tag(id)).selectable(selected, role = Role.Tab) { model.action(id) }
                    .padding(vertical = 8.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(label, fontSize = 15.sp, fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                    color = if (selected) palette.onPrimaryContainer else palette.onSurfaceVariant)
            }
        }
    }
    val visible = model.visible
    if (visible.isEmpty()) {
        EmptyList(model.filter)
    } else {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            for (item in visible) key(item.id) { TaskRow(item, model::action) }
        }
    }
}

@Composable
private fun AddTask(model: TodoModel) {
    Button({ model.action("add") }, largeButton.then(tag("add")), shape = RoundedCornerShape(20.dp)) {
        val tint = LocalContentColor.current
        Canvas(Modifier.size(20.dp)) {
            drawLine(tint, Offset(0f, center.y), Offset(size.width, center.y), 2.2.dp.toPx(), StrokeCap.Round)
            drawLine(tint, Offset(center.x, 0f), Offset(center.x, size.height), 2.2.dp.toPx(), StrokeCap.Round)
        }
        Spacer(Modifier.width(10.dp))
        Text("新建待办", fontSize = 17.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun Progress(done: Int, total: Int) {
    val label = when {
        total == 0 -> "从一件事开始"
        done == total -> "全部完成了"
        else -> "还剩 " + (total - done) + " 件"
    }
    val large = LocalDensity.current.fontScale >= 1.3f
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(25.dp)).background(palette.primaryContainer)) {
        Image(painterResource(R.drawable.harbor), null,
            Modifier.align(Alignment.BottomEnd).fillMaxWidth(if (large) 0.37f else if (wide) 0.42f else 0.47f)
                .aspectRatio(168f / 146))
        Column(
            Modifier.fillMaxWidth(if (large) 0.69f else 0.59f).heightIn(min = if (wide) 100.dp else 140.dp)
                .padding(start = 20.dp, top = if (wide) 10.dp else 22.dp, bottom = if (wide) 12.dp else 24.dp),
            verticalArrangement = Arrangement.Center
        ) {
            Text(label, color = palette.onPrimaryContainer, fontSize = 21.sp, lineHeight = 30.sp,
                fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(8.dp))
            Text("已完成 $done / $total", Modifier.testTag("tide.progress"),
                color = palette.onPrimaryContainer, fontSize = 14.sp, lineHeight = 22.sp)
            Spacer(Modifier.height(13.dp))
            LinearProgressIndicator(
                progress = if (total == 0) 0f else done.toFloat() / total,
                modifier = Modifier.fillMaxWidth(0.80f).height(6.dp).clip(CircleShape),
                color = palette.primary, trackColor = palette.onPrimaryContainer.copy(alpha = 0.13f)
            )
        }
    }
}

@Composable
private fun EmptyList(filter: String) {
    val message = when (filter) {
        "done" -> "还没有完成的待办"
        "open" -> "暂时没有待完成的事项"
        else -> "清单还是空的"
    }
    Column(Modifier.fillMaxWidth().padding(vertical = 30.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        val ink = palette.primary
        val muted = palette.primaryContainer
        Canvas(Modifier.size(64.dp)) {
            drawCircle(muted)
            val x = size.width * 0.30f
            repeat(3) { i ->
                val y = size.height * (0.32f + i * 0.18f)
                drawCircle(ink, 2.dp.toPx(), Offset(x, y))
                drawLine(ink, Offset(x + 8.dp.toPx(), y), Offset(size.width * (if (i == 2) 0.6f else 0.72f), y),
                    2.dp.toPx(), StrokeCap.Round)
            }
        }
        Spacer(Modifier.height(17.dp))
        Text(message, fontSize = 18.sp, lineHeight = 27.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(6.dp))
        Text(if (filter == "done") "勾选完成的事项后，会显示在这里。" else if (wide) "点「新建待办」，记下你想做的事。" else "点下方按钮，记下你想做的事。",
            style = MaterialTheme.typography.bodyMedium, color = palette.onSurfaceVariant,
            textAlign = TextAlign.Center)
    }
}

@Composable
private fun TaskRow(task: Task, act: (String) -> Unit) {
    Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(19.dp), color = palette.surface) {
        Row(Modifier.heightIn(min = if (wide) 60.dp else 70.dp).padding(horizontal = 5.dp), verticalAlignment = Alignment.CenterVertically) {
            val ring = if (task.done) palette.secondary else palette.outline
            val tick = palette.surface
            val toggle = "toggle-" + task.id
            Box(
                Modifier.size(52.dp).clip(CircleShape).then(tag(toggle))
                    .semantics { contentDescription = task.title }
                    .toggleable(task.done, role = Role.Checkbox) { act(toggle) },
                contentAlignment = Alignment.Center
            ) {
                Canvas(Modifier.size(25.dp)) {
                    if (task.done) {
                        drawCircle(ring)
                        drawLine(tick, Offset(size.width * .25f, center.y), Offset(size.width * .43f, size.height * .68f),
                            2.dp.toPx(), StrokeCap.Round)
                        drawLine(tick, Offset(size.width * .43f, size.height * .68f), Offset(size.width * .76f, size.height * .32f),
                            2.dp.toPx(), StrokeCap.Round)
                    } else drawCircle(ring, radius = center.x - 1.dp.toPx(), style = Stroke(1.8.dp.toPx()))
                }
            }
            val edit = "edit-" + task.id
            val arrow = palette.outline
            Row(
                Modifier.weight(1f).heightIn(min = if (wide) 56.dp else 64.dp).then(tag(edit))
                    .clickable(role = Role.Button, onClickLabel = "编辑待办") { act(edit) }
                    .padding(start = 4.dp, end = 14.dp, top = 14.dp, bottom = 14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(task.title, Modifier.weight(1f), fontSize = 17.sp, lineHeight = 26.sp,
                    color = if (task.done) palette.onSurfaceVariant else palette.onSurface,
                    textDecoration = if (task.done) TextDecoration.LineThrough else TextDecoration.None)
                Spacer(Modifier.width(12.dp))
                Canvas(Modifier.size(12.dp)) {
                    drawLine(arrow, Offset(3.dp.toPx(), 1.dp.toPx()), Offset(8.dp.toPx(), center.y), 1.7.dp.toPx(), StrokeCap.Round)
                    drawLine(arrow, Offset(8.dp.toPx(), center.y), Offset(3.dp.toPx(), size.height-1.dp.toPx()), 1.7.dp.toPx(), StrokeCap.Round)
                }
            }
        }
    }
}

@Composable
private fun Editor(title: String, model: TodoModel, focus: Boolean) {
    val requester = remember { FocusRequester() }
    if (focus) LaunchedEffect(Unit) { requester.requestFocus() }
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 18.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween) {
            Box(Modifier.weight(1f)) { Heading(title) }
            TextButton({ model.action("cancel") }, tag("cancel")) { Text("取消", fontSize = 16.sp) }
        }
        Spacer(Modifier.height(26.dp))
        OutlinedTextField(
            value = model.draft,
            onValueChange = model::type,
            modifier = Modifier.fillMaxWidth().focusRequester(requester).testTag("tide.input:title"),
            label = { Text("待办内容") },
            placeholder = { Text("想做什么？") },
            supportingText = {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(if (model.draft.isNotEmpty() && model.draft.isBlank()) "请输入有效内容" else "")
                    Text(model.draft.length.toString() + " / 120")
                }
            },
            isError = model.draft.isNotEmpty() && model.draft.isBlank(),
            singleLine = true,
            shape = RoundedCornerShape(16.dp),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = { if (model.canSave) model.action("save") })
        )
        Spacer(Modifier.height(22.dp))
        Button({ model.action("save") }, largeButton.then(tag("save")), enabled = model.canSave,
            shape = RoundedCornerShape(20.dp)) {
            Text("保存", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
        }
        if (model.page == "edit") {
            Spacer(Modifier.height(12.dp))
            TextButton({ model.action("delete") }, largeButton.then(tag("delete"))) {
                Text("删除待办", color = palette.error, fontSize = 16.sp)
            }
        }
    }
}

@Composable
private fun Decision(title: String, model: TodoModel) {
    val confirm = model.page == "confirm"
    Column(
        modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = if (wide) 16.dp else 62.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        if (!wide) Box(Modifier.size(64.dp).clip(CircleShape).background(palette.errorContainer),
            contentAlignment = Alignment.Center) {
            Text("!", fontSize = 32.sp, color = palette.error, fontWeight = FontWeight.Bold)
        }
        if (!wide) Spacer(Modifier.height(24.dp))
        Heading(title)
        Spacer(Modifier.height(16.dp))
        if (confirm) {
            Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(20.dp)) {
                Text(model.current?.title.orEmpty(), Modifier.padding(22.dp).testTag("tide.selected"),
                    fontSize = 18.sp, lineHeight = 27.sp, textAlign = TextAlign.Center)
            }
            Spacer(Modifier.height(16.dp))
        }
        Text(if (confirm) "删除后无法恢复。" else "清单未被更改，请重试。",
            color = palette.onSurfaceVariant, textAlign = TextAlign.Center)
        Spacer(Modifier.height(if (wide) 16.dp else 32.dp))
        val action = if (confirm) "remove" else "retry"
        val submit: @Composable () -> Unit = {
            Button({ model.action(action) }, largeButton.then(tag(action)),
                shape = RoundedCornerShape(20.dp),
                colors = if (confirm) ButtonDefaults.buttonColors(containerColor = palette.error) else ButtonDefaults.buttonColors()) {
                Text(if (confirm) "确认删除" else "重试", fontSize = 17.sp,
                    color = if (confirm) palette.onError else palette.onPrimary, fontWeight = FontWeight.SemiBold)
            }
        }
        if (wide && confirm) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                OutlinedButton({ model.action("keep") }, Modifier.weight(1f).heightIn(min = 56.dp).then(tag("keep"))) {
                    Text("保留待办", fontSize = 16.sp)
                }
                Box(Modifier.weight(1f)) { submit() }
            }
        } else submit()
        if (confirm && !wide) {
            Spacer(Modifier.height(10.dp))
            TextButton({ model.action("keep") }, largeButton.then(tag("keep"))) { Text("保留待办", fontSize = 16.sp) }
        }
    }
}
