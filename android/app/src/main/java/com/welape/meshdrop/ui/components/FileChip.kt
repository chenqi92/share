package com.welape.meshdrop.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme

private fun extColor(ext: String): Color = when (ext.lowercase()) {
    "pdf" -> Color(0xFFE11D48)
    "zip", "tar", "gz", "7z" -> Color(0xFFD97706)
    "fig" -> Color(0xFF7C3AED)
    "heic", "jpg", "jpeg", "png", "webp", "raw", "svg" -> Color(0xFF059669)
    "mp4", "mov", "mkv", "webm" -> Color(0xFF0284C7)
    "mp3", "m4a", "wav", "flac", "aac" -> Color(0xFF6366F1)
    "md", "txt", "json", "csv" -> Color(0xFF0F766E)
    "sh", "py", "kt", "swift", "rs", "ts" -> Color(0xFF2563EB)
    else -> Color(0xFF475569)
}

@Composable
fun FileGlyph(ext: String, sizeDp: Dp = 38.dp) {
    val mesh = MeshTheme.colors
    val tint = extColor(ext)
    Box(
        modifier = Modifier
            .size(sizeDp, sizeDp * 1.2f)
            .clip(RoundedCornerShape(9.dp))
            .background(
                Brush.verticalGradient(
                    if (mesh.isDark) listOf(Color(0xFF1A2A44), Color(0xFF111D30))
                    else listOf(Color.White, Color(0xFFEFF6FF)),
                ),
            )
            .border(1.dp, tint.copy(alpha = 0.32f), RoundedCornerShape(9.dp)),
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val foldSize = size.width * 0.30f
            val foldPath = Path().apply {
                moveTo(size.width - foldSize, 0f)
                lineTo(size.width, foldSize)
                lineTo(size.width - foldSize, foldSize)
                close()
            }
            drawPath(foldPath, color = tint.copy(alpha = 0.18f))
        }
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(start = 5.dp, end = 5.dp, top = 7.dp),
            verticalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            repeat(3) { i ->
                Box(
                    Modifier
                        .height(2.dp)
                        .fillMaxWidth(fraction = listOf(0.72f, 0.55f, 0.40f)[i])
                        .background(tint.copy(alpha = 0.22f)),
                )
            }
        }
        Text(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = 5.dp),
            text = ext.uppercase().take(4),
            style = TextStyle(
                fontFamily = GeistMono,
                fontWeight = FontWeight.W700,
                fontSize = 8.5.sp,
                letterSpacing = 0.3.sp,
                color = tint,
            ),
        )
    }
}

@Composable
fun FileChip(
    name: String,
    size: String,
    ext: String,
    progress: Int? = null,
    modifier: Modifier = Modifier,
    onSurface: Color = MeshTheme.colors.textPrimary,
    onSurfaceSecondary: Color = MeshTheme.colors.textSecondary,
) {
    val mesh = MeshTheme.colors
    Column(modifier = modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            FileGlyph(ext = ext, sizeDp = 36.dp)
            Box(Modifier.width(10.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = name,
                    style = TextStyle(
                        fontFamily = Geist,
                        fontWeight = FontWeight.W600,
                        fontSize = 13.sp,
                        color = onSurface,
                    ),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Box(Modifier.size(2.dp))
                Text(
                    text = size,
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W500,
                        fontSize = 11.sp,
                        color = onSurfaceSecondary,
                    ),
                )
            }
        }
        if (progress != null) {
            Box(
                Modifier
                    .padding(top = 8.dp)
                    .height(4.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(2.dp))
                    .background(onSurface.copy(alpha = 0.20f)),
            ) {
                Box(
                    Modifier
                        .fillMaxWidth((progress / 100f).coerceIn(0f, 1f))
                        .fillMaxSize()
                        .background(if (onSurface == Color.White) Color.White else mesh.accent),
                )
            }
        }
    }
}
