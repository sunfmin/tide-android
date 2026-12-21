package dev.tide.walk

import android.view.Window
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat

private val Day = lightColorScheme(
    primary = Color(0xFF12594E), onPrimary = Color.White,
    secondaryContainer = Color(0xFFDEECE4), onSecondaryContainer = Color(0xFF164E45),
    surface = Color(0xFFFAF9F2), onSurface = Color(0xFF153D37),
    onSurfaceVariant = Color(0xFF445F59), outlineVariant = Color(0xFFCDDCD2)
)

private val Night = darkColorScheme(
    primary = Color(0xFF89DBC1), onPrimary = Color(0xFF00392F),
    secondaryContainer = Color(0xFF24483F), onSecondaryContainer = Color(0xFFBDEDDD),
    surface = Color(0xFF0E211F), onSurface = Color(0xFFE5F5ED),
    onSurfaceVariant = Color(0xFFB0CAC1), outlineVariant = Color(0xFF34564D)
)

private val Type = Typography(
    headlineLarge = TextStyle(fontWeight = FontWeight.Bold, fontSize = 31.sp, lineHeight = 41.sp),
    titleLarge = TextStyle(fontWeight = FontWeight.Bold, fontSize = 20.sp, lineHeight = 28.sp),
    titleMedium = TextStyle(fontWeight = FontWeight.SemiBold, fontSize = 17.sp, lineHeight = 25.sp),
    bodyLarge = TextStyle(fontSize = 17.sp, lineHeight = 28.sp),
    labelLarge = TextStyle(fontWeight = FontWeight.Medium, fontSize = 14.sp, lineHeight = 21.sp)
)

@Composable
internal fun WalkTheme(window: Window, variant: String?, content: @Composable (Boolean) -> Unit) {
    val dark = when (variant) {
        "light" -> false
        "dark" -> true
        else -> isSystemInDarkTheme()
    }
    val colors = if (dark) Night else Day
    val system = LocalDensity.current
    val density = if (variant == "large") Density(system.density, 1.5f) else system
    SideEffect {
        window.statusBarColor = colors.surface.toArgb()
        window.navigationBarColor = colors.surface.toArgb()
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.isAppearanceLightStatusBars = !dark
        bars.isAppearanceLightNavigationBars = !dark
    }
    CompositionLocalProvider(LocalDensity provides density) {
        MaterialTheme(colorScheme = colors, typography = Type) { content(dark) }
    }
}
