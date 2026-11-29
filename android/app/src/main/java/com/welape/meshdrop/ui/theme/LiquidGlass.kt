package com.welape.meshdrop.ui.theme

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Glacier Liquid Glass fluid ambient backdrop (Light & Dark adaptive).
 */
@Composable
fun GlacierBackdrop(
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit,
) {
    val mesh = MeshTheme.colors
    Box(modifier = modifier.fillMaxSize().background(mesh.canvas)) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = size.width
            val h = size.height
            val maxDim = maxOf(w, h).coerceAtLeast(1f)

            val cyanAlpha = if (mesh.isDark) 0.16f else 0.18f
            val indigoAlpha = if (mesh.isDark) 0.12f else 0.10f
            val emeraldAlpha = if (mesh.isDark) 0.09f else 0.10f

            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(Color(0xFF38BDF8).copy(alpha = cyanAlpha), Color.Transparent),
                    center = Offset(w * 0.15f, h * 0.08f),
                    radius = maxDim * 0.65f,
                ),
                radius = maxDim * 0.65f,
                center = Offset(w * 0.15f, h * 0.08f),
            )
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(Color(0xFF6366F1).copy(alpha = indigoAlpha), Color.Transparent),
                    center = Offset(w * 0.88f, h * 0.16f),
                    radius = maxDim * 0.55f,
                ),
                radius = maxDim * 0.55f,
                center = Offset(w * 0.88f, h * 0.16f),
            )
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(Color(0xFF14B8A6).copy(alpha = emeraldAlpha), Color.Transparent),
                    center = Offset(w * 0.78f, h * 0.88f),
                    radius = maxDim * 0.60f,
                ),
                radius = maxDim * 0.60f,
                center = Offset(w * 0.78f, h * 0.88f),
            )
        }
        content()
    }
}

/**
 * Optical water-droplet surface modifier:
 * translucent glass fill + diagonal top-left specular rim highlight + subtle caustic sheen.
 */
fun Modifier.waterDroplet(
    corner: Dp = 20.dp,
    selected: Boolean = false,
    elevated: Boolean = false,
): Modifier = composed {
    val mesh = MeshTheme.colors
    val shape = RoundedCornerShape(corner)
    val fillBrush = when {
        selected -> Brush.linearGradient(
            colors = if (mesh.isDark) {
                listOf(Color(0x4038BDF8), Color(0x220284C7))
            } else {
                listOf(Color(0xEBFFFFFF), Color(0x3338BDF8))
            },
        )
        elevated -> Brush.verticalGradient(
            colors = if (mesh.isDark) {
                listOf(Color(0xD9192A44), Color(0xBF101C2E))
            } else {
                listOf(Color(0xF5FFFFFF), Color(0xDBEFF7FF))
            },
        )
        else -> Brush.verticalGradient(
            colors = if (mesh.isDark) {
                listOf(Color(0xBA152338), Color(0x9E0E1828))
            } else {
                listOf(Color(0xE0FFFFFF), Color(0xBDFFFFFF))
            },
        )
    }
    val rimBrush = if (selected) {
        Brush.linearGradient(
            colors = listOf(mesh.accent, mesh.accent.copy(alpha = 0.45f)),
        )
    } else if (mesh.isDark) {
        Brush.linearGradient(
            colors = listOf(
                Color.White.copy(alpha = 0.28f),
                Color(0xFF38BDF8).copy(alpha = 0.24f),
                Color.White.copy(alpha = 0.06f),
            ),
        )
    } else {
        Brush.linearGradient(
            colors = listOf(
                Color.White.copy(alpha = 0.96f),
                Color(0xFF0EA5E9).copy(alpha = 0.22f),
                Color.White.copy(alpha = 0.42f),
            ),
        )
    }
    val elevation = if (elevated) 8.dp else 2.dp
    this
        .shadow(
            elevation = elevation,
            shape = shape,
            ambientColor = Color(0x1A0284C7),
            spotColor = Color(0x220F172A),
        )
        .clip(shape)
        .background(fillBrush, shape)
        .border(if (selected) 1.5.dp else 1.dp, rimBrush, shape)
}

fun Modifier.dropletCapsule(active: Boolean = false): Modifier =
    waterDroplet(corner = 999.dp, selected = active, elevated = active)
