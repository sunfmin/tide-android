package dev.tide.walk

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONObject

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = assets.open("app.json").bufferedReader().use { JSONObject(it.readText()) }
        val start = app.getString("start")
        setContent {
            var id by rememberSaveable { mutableStateOf(start) }
            BackHandler(id != start) { id = start }
            key(id) {
                Scene(app.getString("name"), id, app.getJSONObject("scenes").getJSONObject(id)) {
                    id = it
                }
            }
        }
    }
}

@Composable
private fun Scene(name: String, id: String, data: JSONObject, navigate: (String) -> Unit) {
    val ink = Color(0xFF153D37)
    val green = Color(0xFF134F46)
    Box(Modifier.fillMaxSize().background(Color(0xFFFAF8EF)), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 560.dp).fillMaxWidth().testTag("tide.scene:$id")
                .verticalScroll(rememberScrollState()).padding(horizontal = 22.dp, vertical = 20.dp)
        ) {
            BasicText(name, style = TextStyle(ink, 19.sp, FontWeight.Bold))
            Spacer(Modifier.height(18.dp))
            Image(painterResource(R.drawable.bay), contentDescription = null,
                modifier = Modifier.fillMaxWidth().aspectRatio(360f / 228).clip(RoundedCornerShape(16.dp)))
            Spacer(Modifier.height(24.dp))
            BasicText(data.getString("kicker"), style = TextStyle(green, 14.sp, FontWeight.Medium))
            Spacer(Modifier.height(6.dp))
            BasicText(data.getString("title"), Modifier.semantics { heading() },
                style = TextStyle(ink, 30.sp, FontWeight.Bold, lineHeight = 40.sp))
            Spacer(Modifier.height(12.dp))
            BasicText(data.getString("body"),
                style = TextStyle(Color(0xFF48615B), 17.sp, lineHeight = 26.sp))
            Spacer(Modifier.height(16.dp))
            val actions = data.getJSONArray("actions")
            for (index in 0 until actions.length()) {
                val action = actions.getJSONObject(index)
                Spacer(Modifier.height(12.dp))
                Box(
                    Modifier.fillMaxWidth().heightIn(min = 56.dp)
                        .testTag("tide.action:" + action.getString("id"))
                        .clip(RoundedCornerShape(18.dp))
                        .background(if (index == 0) green else Color(0xFFE2EDE4))
                        .clickable(role = Role.Button) { navigate(action.getString("to")) }
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                    contentAlignment = Alignment.Center
                ) {
                    BasicText(action.getString("label"),
                        style = TextStyle(if (index == 0) Color.White else green, 17.sp, FontWeight.Bold))
                }
            }
        }
    }
}
