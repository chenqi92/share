package com.welape.meshdrop.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

data class MeshColors(
    val textPrimary: Color,
    val textSecondary: Color,
    val textTertiary: Color,
    val textDisabled: Color,
    val canvas: Color,
    val surface: Color,
    val card: Color,
    val cardElevated: Color,
    val divider: Color,
    val outline: Color,
    val glass: Color,
    // Primary glacier cyan & emerald tokens (plus legacy aliases)
    val accent: Color,
    val onAccent: Color,
    val online: Color,
    val lime: Color,
    val limeDeep: Color,
    val limeFill: Color,
    val flame: Color,
    val flameDeep: Color,
    val sky: Color,
    val danger: Color,
    val outgoingBubble: Color,
    val outgoingText: Color,
    val incomingBubble: Color,
    val incomingText: Color,
    val isDark: Boolean,
)

private val Light = MeshColors(
    textPrimary = Ink,
    textSecondary = Color(0xFF475569),
    textTertiary = Color(0xFF64748B),
    textDisabled = Color(0xFF94A3B8),
    canvas = Paper,
    surface = Color(0xB8F8FBFF),
    card = CardLt,
    cardElevated = Color(0xEBFFFFFF),
    divider = Color(0x140F172A),
    outline = Color(0x280284C7),
    glass = GlassLt,
    accent = GlacierCyan,
    onAccent = Color.White,
    online = GlacierEmerald,
    lime = GlacierCyan,
    limeDeep = Color(0xFF0369A1),
    limeFill = LimeFillLt,
    flame = GlacierIndigo,
    flameDeep = FlameDeep,
    sky = Sky,
    danger = ErrorRed,
    outgoingBubble = GlacierCyan,
    outgoingText = Color.White,
    incomingBubble = Color(0xDCFFFFFF),
    incomingText = Ink,
    isDark = false,
)

private val Dark = MeshColors(
    textPrimary = Dpaper,
    textSecondary = Color(0xFF94A3B8),
    textTertiary = Color(0xFF64748B),
    textDisabled = Color(0xFF475569),
    canvas = Dink,
    surface = Color(0xB30D1626),
    card = Color(0xAD111D30),
    cardElevated = Color(0xCC17263E),
    divider = Color(0x1F94A3B8),
    outline = Color(0x3838BDF8),
    glass = GlassDk,
    accent = GlacierCyanBright,
    onAccent = Color(0xFF051322),
    online = GlacierEmeraldBright,
    lime = GlacierCyanBright,
    limeDeep = Sky,
    limeFill = LimeFillDk,
    flame = GlacierIndigoBright,
    flameDeep = GlacierIndigo,
    sky = GlacierCyanBright,
    danger = Color(0xFFF87171),
    outgoingBubble = Color(0xFF0284C7),
    outgoingText = Color.White,
    incomingBubble = DincomingBubble,
    incomingText = Dpaper,
    isDark = true,
)

val LocalMeshColors = staticCompositionLocalOf { Light }

@Composable
fun MeshDropTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit,
) {
    val mesh = if (darkTheme) Dark else Light

    val materialScheme = if (darkTheme) {
        darkColorScheme(
            primary = mesh.accent, onPrimary = mesh.onAccent,
            secondary = mesh.flame, onSecondary = Color.White,
            tertiary = mesh.online, onTertiary = Color(0xFF051322),
            background = mesh.canvas, onBackground = mesh.textPrimary,
            surface = Dink2, onSurface = mesh.textPrimary,
            surfaceVariant = Dink3, onSurfaceVariant = mesh.textSecondary,
            outline = mesh.outline, outlineVariant = mesh.divider,
            error = mesh.danger, onError = Color.White,
        )
    } else {
        lightColorScheme(
            primary = mesh.accent, onPrimary = mesh.onAccent,
            secondary = mesh.flame, onSecondary = Color.White,
            tertiary = mesh.online, onTertiary = Color.White,
            background = mesh.canvas, onBackground = mesh.textPrimary,
            surface = Color.White, onSurface = mesh.textPrimary,
            surfaceVariant = Paper2, onSurfaceVariant = mesh.textSecondary,
            outline = mesh.outline, outlineVariant = mesh.divider,
            error = mesh.danger, onError = Color.White,
        )
    }

    CompositionLocalProvider(LocalMeshColors provides mesh) {
        MaterialTheme(
            colorScheme = materialScheme,
            typography = MeshTypography,
            content = content,
        )
    }
}

object MeshTheme {
    val colors: MeshColors
        @Composable get() = LocalMeshColors.current
}
