package dev.tide.todo

import android.view.Window
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.core.view.WindowCompat

private val Day = lightColorScheme(
    primary = Color(0xFF494EB7), onPrimary = Color.White,
    primaryContainer = Color(0xFFE1E6FF), onPrimaryContainer = Color(0xFF232962),
    secondary = Color(0xFF076B68), secondaryContainer = Color(0xFFD5F4F0),
    onSecondaryContainer = Color(0xFF094D4D),
    background = Color(0xFFF7F8FD), onBackground = Color(0xFF181E3B),
    surface = Color.White, onSurface = Color(0xFF181E3B),
    surfaceVariant = Color(0xFFEDEFF8), onSurfaceVariant = Color(0xFF555D79),
    outline = Color(0xFF767E9E), outlineVariant = Color(0xFFDDE0EF),
    error = Color(0xFFAC303B), errorContainer = Color(0xFFFFE3E3)
)
private val Night = darkColorScheme(
    primary = Color(0xFFBFC2FF), onPrimary = Color(0xFF1F2777),
    primaryContainer = Color(0xFF293867), onPrimaryContainer = Color(0xFFEDF0FF),
    secondary = Color(0xFF86E1D7), secondaryContainer = Color(0xFF113F45),
    onSecondaryContainer = Color(0xFFAEEAE5),
    background = Color(0xFF101427), onBackground = Color(0xFFE7EBFF),
    surface = Color(0xFF1A2038), onSurface = Color(0xFFE7EBFF),
    surfaceVariant = Color(0xFF262E4C), onSurfaceVariant = Color(0xFFBBC3DD),
    outline = Color(0xFF99A5C6), outlineVariant = Color(0xFF35415F),
    error = Color(0xFFFFB0B6), errorContainer = Color(0xFF582929)
)

@Composable
internal fun TodoTheme(window: Window, variant: String?, content: @Composable () -> Unit) {
    val dark = when (variant) {
        "light" -> false
        "dark" -> true
        else -> isSystemInDarkTheme()
    }
    val scheme = if (dark) Night else Day
    val system = LocalDensity.current
    val density = if (variant == "large") Density(system.density, 1.5f) else system
    SideEffect {
        window.statusBarColor = scheme.background.toArgb()
        window.navigationBarColor = scheme.background.toArgb()
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.isAppearanceLightStatusBars = !dark
        bars.isAppearanceLightNavigationBars = !dark
    }
    CompositionLocalProvider(LocalDensity provides density) {
        MaterialTheme(colorScheme = scheme, content = content)
    }
}
