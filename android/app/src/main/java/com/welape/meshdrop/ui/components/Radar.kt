package com.welape.meshdrop.ui.components

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset as layoutOffset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.mock.MockDevice
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlin.math.cos
import kotlin.math.sin

enum class RadarVariant { SWEEP, PULSE }

@Composable
fun Radar(
    devices: List<MockDevice>,
    selectedId: String? = null,
    variant: RadarVariant = RadarVariant.SWEEP,
    sizeDp: Dp = 280.dp,
    myIp: String = "192.168.1.42",
    onSelect: (String) -> Unit = {},
) {
    val mesh = MeshTheme.colors
    val ringColor = mesh.accent.copy(alpha = if (mesh.isDark) 0.20f else 0.16f)
    val sweepColor = mesh.accent

    val transition = rememberInfiniteTransition(label = "radar")
    val sweepAngle by transition.animateFloat(
        initialValue = 0f,
        targetValue = 360f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 5200, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "sweep",
    )
    val pulsePhase by transition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 2600, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "pulse",
    )

    Box(modifier = Modifier.size(sizeDp), contentAlignment = Alignment.Center) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val r = size.minDimension / 2f
            val cx = size.width / 2f
            val cy = size.height / 2f

            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(sweepColor.copy(alpha = 0.10f), Color.Transparent),
                    center = Offset(cx, cy),
                    radius = r,
                ),
                radius = r,
                center = Offset(cx, cy),
            )

            listOf(0.34f, 0.67f, 1.0f).forEach { f ->
                drawCircle(color = ringColor, radius = r * f, center = Offset(cx, cy), style = Stroke(width = 1.2f))
            }

            rotate(degrees = sweepAngle, pivot = Offset(cx, cy)) {
                drawLine(
                    brush = Brush.horizontalGradient(
                        0.0f to sweepColor.copy(alpha = 0f),
                        0.6f to sweepColor.copy(alpha = 0.45f),
                        1.0f to sweepColor,
                        startX = cx,
                        endX = cx + r,
                    ),
                    start = Offset(cx, cy),
                    end = Offset(cx + r, cy),
                    strokeWidth = 1.6f,
                )
                rotate(degrees = -32f, pivot = Offset(cx, cy)) {
                    drawArcSlice(cx, cy, r, sweepDeg = 32f, color = sweepColor)
                }
            }

            devices.forEach { d ->
                val rad = Math.toRadians((d.angleDeg - 90).toDouble()).toFloat()
                val px = cx + cos(rad) * r * d.dist
                val py = cy + sin(rad) * r * d.dist
                val isSel = d.id == selectedId || d.fingerprint == selectedId
                val pointColor = if (isSel) mesh.accent else mesh.online

                if (variant == RadarVariant.PULSE) {
                    val pulseR = (20f + pulsePhase * 26f) * (1f + d.dist * 0.15f)
                    drawCircle(
                        color = pointColor.copy(alpha = 0.26f * (1 - pulsePhase)),
                        radius = pulseR,
                        center = Offset(px, py),
                    )
                } else {
                    drawCircle(color = pointColor.copy(alpha = 0.18f), radius = 20f, center = Offset(px, py))
                }
                if (isSel) {
                    drawLine(
                        color = mesh.accent.copy(alpha = 0.65f),
                        start = Offset(cx, cy),
                        end = Offset(px, py),
                        strokeWidth = 1.5f,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(5f, 5f)),
                    )
                }
                drawCircle(color = Color.White, radius = 8.5f, center = Offset(px, py))
                drawCircle(color = pointColor, radius = 6.5f, center = Offset(px, py))
            }
        }

        // Frosted Glacier center orb
        Box(
            Modifier
                .size(64.dp)
                .waterDroplet(corner = 999.dp, elevated = true),
            contentAlignment = Alignment.Center,
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                MeshDropMark(size = 22.dp)
                Text(
                    myIp.takeLastWhile { it != '.' }.let { "·$it" },
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W600,
                        fontSize = 9.sp,
                        color = mesh.textTertiary,
                    ),
                )
            }
        }

        devices.forEach { d ->
            DeviceLabel(
                device = d,
                radarSizeDp = sizeDp,
                isSelected = d.id == selectedId || d.fingerprint == selectedId,
                onClick = { onSelect(d.fingerprint.ifBlank { d.id }) },
            )
        }
    }
}

@Composable
private fun DeviceLabel(
    device: MockDevice,
    radarSizeDp: Dp,
    isSelected: Boolean,
    onClick: () -> Unit,
) {
    val mesh = MeshTheme.colors
    val density = androidx.compose.ui.platform.LocalDensity.current
    val radarPx = with(density) { radarSizeDp.toPx() }
    val r = radarPx / 2f
    val rad = Math.toRadians((device.angleDeg - 90).toDouble()).toFloat()
    val px = (cos(rad) * r * device.dist).toInt()
    val py = (sin(rad) * r * device.dist).toInt()

    Column(
        modifier = Modifier
            .placeAt(px, py)
            .padding(top = 22.dp)
            .clickable(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = device.who,
            style = TextStyle(
                fontFamily = Geist,
                fontWeight = FontWeight.W600,
                fontSize = 11.5.sp,
                color = if (isSelected) mesh.accent else mesh.textPrimary,
            ),
        )
        Text(
            text = device.os,
            style = TextStyle(
                fontFamily = GeistMono,
                fontWeight = FontWeight.W500,
                fontSize = 9.sp,
                color = mesh.textTertiary,
            ),
        )
    }
}

private fun androidx.compose.ui.graphics.drawscope.DrawScope.drawArcSlice(
    cx: Float,
    cy: Float,
    r: Float,
    sweepDeg: Float,
    color: Color,
) {
    val brush = Brush.sweepGradient(
        0f to color.copy(alpha = 0f),
        (sweepDeg / 360f) to color.copy(alpha = 0.16f),
        ((sweepDeg + 0.001f) / 360f) to color.copy(alpha = 0f),
        1f to color.copy(alpha = 0f),
    )
    translate(left = cx - r, top = cy - r) {
        drawCircle(brush = brush, radius = r, center = Offset(r, r))
    }
}

private fun Modifier.placeAt(xPx: Int, yPx: Int): Modifier =
    this.layoutOffset { IntOffset(xPx, yPx) }
