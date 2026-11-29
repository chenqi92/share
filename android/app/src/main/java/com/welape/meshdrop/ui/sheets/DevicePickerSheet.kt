package com.welape.meshdrop.ui.sheets

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.outlined.Close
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.MockDevice
import com.welape.meshdrop.mock.MockDevices
import com.welape.meshdrop.ui.MeshAppState
import com.welape.meshdrop.ui.components.AsciiDivider
import com.welape.meshdrop.ui.components.MeshAvatar
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.GlacierBackdrop
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.dropletCapsule
import com.welape.meshdrop.ui.theme.waterDroplet

@Composable
fun DevicePickerSheet(
    state: MeshAppState,
    onClose: () -> Unit,
    devices: List<MockDevice> = MockDevices,
    onSendToSelected: (List<MockDevice>) -> Unit = {},
) {
    val mesh = MeshTheme.colors
    val selected = state.pickerSelection.filterValues { it }.keys.toList()
    val selectedDevices = devices.filter { it.id in selected }

    GlacierBackdrop {
        Column(modifier = Modifier.fillMaxSize().padding(bottom = 96.dp)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(PaddingValues(horizontal = 16.dp, vertical = 14.dp)),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                MeshIconBtn(icon = Icons.Outlined.Close, contentDescription = stringResource(R.string.picker_cancel), bordered = true, sizeDp = 36.dp, onClick = onClose)
                Spacer(Modifier.weight(1f))
                Text(
                    stringResource(R.string.picker_selected_count, selectedDevices.size),
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W700,
                        fontSize = 11.5.sp,
                        color = mesh.accent,
                    ),
                )
            }

            Column(modifier = Modifier.padding(horizontal = 20.dp)) {
                Text(
                    stringResource(R.string.picker_title),
                    style = TextStyle(
                        fontFamily = SpaceGrotesk,
                        fontWeight = FontWeight.W700,
                        fontSize = 26.sp,
                        color = mesh.textPrimary,
                        letterSpacing = (-0.5).sp,
                    ),
                )
                AsciiDivider(label = stringResource(R.string.discovery_section_nearby, devices.size))

                val rows = devices.chunked(3)
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    rows.forEach { row ->
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            row.forEach { dev ->
                                PickerCell(
                                    initials = dev.initials,
                                    color = dev.color,
                                    name = dev.who,
                                    os = dev.os,
                                    selected = state.pickerSelection[dev.id] == true,
                                    modifier = Modifier.weight(1f),
                                    onClick = { state.togglePicker(dev.id) },
                                )
                            }
                            repeat(3 - row.size) {
                                Box(modifier = Modifier.weight(1f))
                            }
                        }
                    }
                }
            }
        }

        Row(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(horizontal = 16.dp, vertical = 14.dp)
                .fillMaxWidth()
                .waterDroplet(corner = 24.dp, elevated = true)
                .padding(PaddingValues(horizontal = 18.dp, vertical = 14.dp)),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    stringResource(R.string.picker_send_to_count, selectedDevices.size),
                    style = TextStyle(
                        fontFamily = SpaceGrotesk,
                        fontWeight = FontWeight.W700,
                        fontSize = 16.sp,
                        color = mesh.textPrimary,
                    ),
                )
                Text(
                    selectedDevices.joinToString(" · ") { it.who }.ifEmpty { stringResource(R.string.picker_none_selected) },
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W500,
                        fontSize = 11.sp,
                        color = mesh.textSecondary,
                    ),
                )
            }
            Box(
                Modifier
                    .dropletCapsule(active = true)
                    .background(mesh.accent)
                    .clickable {
                        if (selectedDevices.isNotEmpty()) onSendToSelected(selectedDevices)
                        onClose()
                    }
                    .padding(PaddingValues(horizontal = 18.dp, vertical = 11.dp)),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        stringResource(R.string.common_send),
                        style = TextStyle(
                            fontFamily = Geist,
                            fontWeight = FontWeight.W700,
                            fontSize = 14.sp,
                            color = mesh.onAccent,
                        ),
                    )
                    Icon(Icons.AutoMirrored.Outlined.ArrowForward, contentDescription = null, tint = mesh.onAccent, modifier = Modifier.size(16.dp))
                }
            }
        }
    }
}

@Composable
private fun PickerCell(
    initials: String,
    color: Color,
    name: String,
    os: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val mesh = MeshTheme.colors
    Box(
        modifier = modifier
            .waterDroplet(corner = 18.dp, selected = selected)
            .clickable(onClick = onClick)
            .padding(PaddingValues(vertical = 14.dp, horizontal = 10.dp)),
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.fillMaxWidth()) {
            MeshAvatar(initials = initials, color = color, sizeDp = 44)
            Spacer(Modifier.height(8.dp))
            Text(
                name,
                style = TextStyle(
                    fontFamily = Geist,
                    fontWeight = FontWeight.W700,
                    fontSize = 14.sp,
                    color = mesh.textPrimary,
                ),
            )
            Text(
                os,
                style = TextStyle(
                    fontFamily = GeistMono,
                    fontWeight = FontWeight.W500,
                    fontSize = 9.5.sp,
                    color = mesh.textTertiary,
                ),
            )
        }
        if (selected) {
            Box(
                Modifier
                    .align(Alignment.TopEnd)
                    .size(22.dp)
                    .clip(CircleShape)
                    .background(mesh.accent),
                contentAlignment = Alignment.Center,
            ) {
                Text("✓", style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 13.sp, color = mesh.onAccent))
            }
        }
    }
}
