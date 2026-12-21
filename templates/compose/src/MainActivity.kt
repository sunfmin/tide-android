package dev.tide.walk

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import org.json.JSONObject

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = assets.open("app.json").bufferedReader().use { JSONObject(it.readText()) }
        val start = app.getString("start")
        // Only the debug build accepts a display override for its own activity.
        val variant = if (BuildConfig.DEBUG) intent.getStringExtra("dev.tide.test.VARIANT") else null
        setContent {
            var id by rememberSaveable { mutableStateOf(start) }
            BackHandler(id != start) { id = start }
            WalkTheme(window, variant) { dark ->
                key(id) {
                    Scene(app.getString("name"), id, app.getJSONObject("scenes").getJSONObject(id), dark) {
                        id = it
                    }
                }
            }
        }
    }
}

@Composable
private fun Scene(name: String, id: String, data: JSONObject, dark: Boolean, navigate: (String) -> Unit) {
    val scheme = MaterialTheme.colorScheme
    val type = MaterialTheme.typography
    val tone = if (scheme.surface.luminance() < 0.5f) "dark" else "light"
    val scale = LocalDensity.current.fontScale
    Surface(Modifier.fillMaxSize().testTag("tide.theme:$tone:$scale")) {
        BoxWithConstraints(contentAlignment = Alignment.TopCenter) {
            val viewport = maxHeight
            Column(
                modifier = Modifier.widthIn(max = 560.dp).fillMaxWidth().testTag("tide.scene:$id")
                    .verticalScroll(rememberScrollState()).heightIn(min = viewport)
                    .padding(start = 22.dp, end = 22.dp, top = 18.dp, bottom = 26.dp),
                verticalArrangement = Arrangement.SpaceBetween
            ) {
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Image(painterResource(R.drawable.icon), contentDescription = null,
                            modifier = Modifier.size(34.dp).clip(RoundedCornerShape(11.dp)))
                        Spacer(Modifier.width(11.dp))
                        Text(name, style = type.titleLarge)
                    }
                    Spacer(Modifier.height(18.dp))
                    Image(
                        painter = painterResource(if (dark) R.drawable.bay_night else R.drawable.bay),
                        contentDescription = null,
                        modifier = Modifier.fillMaxWidth().aspectRatio(360f / 228)
                            .clip(RoundedCornerShape(24.dp))
                    )
                    Spacer(Modifier.height(26.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(data.getString("kicker"), style = type.labelLarge, color = scheme.primary)
                        Spacer(Modifier.width(14.dp))
                        HorizontalDivider(Modifier.weight(1f))
                    }
                    Spacer(Modifier.height(8.dp))
                    Text(data.getString("title"), Modifier.semantics { heading() }, style = type.headlineLarge)
                    Spacer(Modifier.height(12.dp))
                    Text(data.getString("body"), style = type.bodyLarge, color = scheme.onSurfaceVariant)
                    Spacer(Modifier.height(28.dp))
                }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    val actions = data.getJSONArray("actions")
                    for (index in 0 until actions.length()) {
                        val action = actions.getJSONObject(index)
                        val button = Modifier.fillMaxWidth().heightIn(min = 58.dp)
                            .testTag("tide.action:" + action.getString("id"))
                        val go = { navigate(action.getString("to")) }
                        val label: @Composable RowScope.() -> Unit = {
                            Text(action.getString("label"), style = type.titleMedium, textAlign = TextAlign.Center)
                        }
                        if (index == 0) Button(onClick = go, modifier = button, content = label)
                        else FilledTonalButton(onClick = go, modifier = button, content = label)
                    }
                }
            }
        }
    }
}
