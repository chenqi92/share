package com.welape.meshdrop.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.MockDevice
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.waterDroplet

@Composable
fun DeviceRow(
    device: MockDevice,
    selected: Boolean = false,
    pickerSelected: Boolean = false,
    showOnlineDot: Boolean = true,
    modifier: Modifier = Modifier,
    onClick: () -> Unit = {},
    onLongClick: (() -> Unit)? = null,
) {
    val mesh = MeshTheme.colors
    val isActive = selected || pickerSelected

    Row(
        modifier = modifier
            .fillMaxWidth()
            .waterDroplet(corner = 18.dp, selected = isActive)
            .clickable(onClick = onClick)
            .padding(PaddingValues(horizontal = 14.dp, vertical = 12.dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(contentAlignment = Alignment.BottomEnd) {
            MeshAvatar(initials = device.initials, color = device.color, sizeDp = 40)
            if (showOnlineDot && device.online) {
                Box(Modifier.size(12.dp), contentAlignment = Alignment.Center) {
                    OnlineDot(sizeDp = 10)
                }
            }
        }
        Box(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = device.name,
                style = TextStyle(
                    fontFamily = Geist,
                    fontWeight = FontWeight.W600,
                    fontSize = 14.5.sp,
                    color = mesh.textPrimary,
                ),
            )
            Row(
                modifier = Modifier.padding(top = 3.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                KindGlyph(kind = device.kind, sizeDp = 11.dp, color = mesh.textTertiary)
                val subText = when {
                    device.isVpn && device.ip.isNotBlank() && device.ip != "—" -> "${device.os} · ${device.ip}"
                    device.rttMs > 0 -> "${device.os} · ${device.rttMs} ms"
                    else -> device.os
                }
                Text(
                    text = subText,
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W500,
                        fontSize = 11.sp,
                        color = mesh.textTertiary,
                    ),
                )
            }
        }
        if (device.isVpn && !pickerSelected) {
            MeshChip(text = stringResource(R.string.vpn_badge), tone = ChipTone.FLAME, mono = true)
        }
        if (pickerSelected) {
            Box(
                Modifier
                    .size(24.dp)
                    .clip(CircleShape)
                    .background(mesh.accent),
                contentAlignment = Alignment.Center,
            ) {
                Text("✓", style = TextStyle(color = mesh.onAccent, fontSize = 13.sp, fontWeight = FontWeight.W700))
            }
        }
    }
}
