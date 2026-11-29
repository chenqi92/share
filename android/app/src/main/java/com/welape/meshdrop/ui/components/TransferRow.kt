package com.welape.meshdrop.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.MockTransfer
import com.welape.meshdrop.mock.TransferState
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.waterDroplet

@Composable
fun TransferRow(
    item: MockTransfer,
    modifier: Modifier = Modifier,
    onCancel: (() -> Unit)? = null,
    onRetry: (() -> Unit)? = null,
    onOpen: (() -> Unit)? = null,
) {
    val mesh = MeshTheme.colors
    val (stateLabel, stateColor, stateGlyph) = when (item.state) {
        TransferState.SENDING -> Triple(stringResource(R.string.transfer_state_sending), mesh.accent, "↑")
        TransferState.RECEIVING -> Triple(stringResource(R.string.transfer_state_receiving), mesh.online, "↓")
        TransferState.DONE -> Triple(stringResource(R.string.transfer_state_done), mesh.online, "✓")
        TransferState.QUEUED -> Triple(stringResource(R.string.transfer_state_queued), mesh.textTertiary, "·")
        TransferState.FAILED -> Triple(
            item.failReason?.let { stringResource(R.string.transfer_state_failed_reason, it) }
                ?: stringResource(R.string.transfer_state_failed),
            mesh.danger,
            "×",
        )
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .waterDroplet(corner = 18.dp)
            .let { if (onOpen != null && item.state == TransferState.DONE) it.clickable { onOpen() } else it }
            .padding(PaddingValues(horizontal = 14.dp, vertical = 14.dp)),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            FileGlyph(ext = item.ext, sizeDp = 38.dp)
            Box(Modifier.width(12.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = item.name,
                    style = TextStyle(
                        fontFamily = Geist,
                        fontWeight = FontWeight.W600,
                        fontSize = 14.sp,
                        color = mesh.textPrimary,
                    ),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Box(Modifier.size(2.dp))
                Text(
                    text = "${item.size} · ${item.from} → ${item.to}",
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W500,
                        fontSize = 11.sp,
                        color = mesh.textTertiary,
                    ),
                )
            }
            Box(
                Modifier
                    .size(28.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(stateColor.copy(alpha = 0.14f)),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stateGlyph,
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W700,
                        fontSize = 13.sp,
                        color = stateColor,
                    ),
                )
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                text = stateLabel,
                style = TextStyle(
                    fontFamily = GeistMono,
                    fontWeight = FontWeight.W600,
                    fontSize = 10.5.sp,
                    letterSpacing = 0.5.sp,
                    color = stateColor,
                ),
            )
            Box(Modifier.weight(1f))
            if (item.speed != null || item.eta != null) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    item.speed?.let {
                        Text(
                            text = it,
                            style = TextStyle(
                                fontFamily = GeistMono,
                                fontWeight = FontWeight.W600,
                                fontSize = 11.sp,
                                color = mesh.textPrimary,
                            ),
                        )
                    }
                    item.eta?.let {
                        Text(
                            text = stringResource(R.string.transfer_eta, it),
                            style = TextStyle(
                                fontFamily = GeistMono,
                                fontWeight = FontWeight.W500,
                                fontSize = 11.sp,
                                color = mesh.textTertiary,
                            ),
                        )
                    }
                }
            }
            if (onCancel != null && (item.state == TransferState.SENDING || item.state == TransferState.RECEIVING)) {
                Box(Modifier.width(8.dp))
                Icon(
                    imageVector = Icons.Filled.Cancel,
                    contentDescription = stringResource(R.string.transfer_cancel_cd),
                    tint = mesh.danger,
                    modifier = Modifier.size(20.dp).clickable { onCancel() },
                )
            }
            if (onRetry != null && item.state == TransferState.FAILED) {
                Box(Modifier.width(8.dp))
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .border(1.dp, mesh.accent.copy(alpha = 0.45f), RoundedCornerShape(999.dp))
                        .background(mesh.limeFill)
                        .clickable { onRetry() }
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = Icons.Filled.Refresh,
                        contentDescription = null,
                        tint = mesh.accent,
                        modifier = Modifier.size(11.dp),
                    )
                    Text(
                        text = stringResource(R.string.common_retry),
                        style = TextStyle(
                            fontFamily = GeistMono,
                            fontWeight = FontWeight.W700,
                            fontSize = 10.sp,
                            color = mesh.accent,
                        ),
                    )
                }
            }
            if (onOpen != null && item.state == TransferState.DONE) {
                Box(Modifier.width(8.dp))
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .border(1.dp, mesh.accent.copy(alpha = 0.45f), RoundedCornerShape(999.dp))
                        .background(mesh.limeFill)
                        .clickable { onOpen() }
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Filled.OpenInNew,
                        contentDescription = null,
                        tint = mesh.accent,
                        modifier = Modifier.size(11.dp),
                    )
                    Text(
                        text = stringResource(R.string.common_open),
                        style = TextStyle(
                            fontFamily = GeistMono,
                            fontWeight = FontWeight.W700,
                            fontSize = 10.sp,
                            color = mesh.accent,
                        ),
                    )
                }
            }
        }
        if (item.state == TransferState.SENDING || item.state == TransferState.RECEIVING || item.state == TransferState.DONE) {
            Box(
                Modifier
                    .height(4.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(2.dp))
                    .background(mesh.divider),
            ) {
                Box(
                    Modifier
                        .fillMaxWidth((item.progress / 100f).coerceIn(0f, 1f))
                        .fillMaxSize()
                        .background(stateColor),
                )
            }
        }
    }
}

@Composable
fun StateDotChip(label: String, glyph: String, color: Color) {
    val mesh = MeshTheme.colors
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(
            Modifier
                .size(16.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(color.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center,
        ) {
            Text(glyph, style = TextStyle(fontFamily = GeistMono, fontSize = 10.sp, fontWeight = FontWeight.W700, color = color))
        }
        Text(label, style = TextStyle(fontFamily = GeistMono, fontSize = 10.sp, color = mesh.textSecondary, fontWeight = FontWeight.W600))
    }
}
