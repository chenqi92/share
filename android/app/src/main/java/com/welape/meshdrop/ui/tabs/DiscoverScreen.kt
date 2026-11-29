package com.welape.meshdrop.ui.tabs

import android.content.ClipData
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Lan
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.MockDevice
import com.welape.meshdrop.mock.MockDevices
import com.welape.meshdrop.mock.MockMeData
import com.welape.meshdrop.ui.components.AsciiDivider
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.DeviceRow
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.components.MeshDropLockup
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.components.Radar
import com.welape.meshdrop.ui.components.RadarVariant
import com.welape.meshdrop.ui.theme.ErrorRed
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.dropletCapsule
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlinx.coroutines.launch

@Composable
fun DiscoverScreen(
    selectedId: String?,
    onSelect: (String) -> Unit,
    onTapDevice: (String) -> Unit = {},
    allDevices: List<MockDevice> = MockDevices,
    isStarting: Boolean = false,
    lastError: String? = null,
    onDismissError: () -> Unit = {},
    onOpenMore: () -> Unit = {},
    vpnAddresses: List<String> = emptyList(),
    vpnPeers: List<String> = emptyList(),
    listenPort: Int = 9580,
    onAddVpnPeer: (String) -> Unit = {},
    onRemoveVpnPeer: (String) -> Unit = {},
    onRefreshDiscovery: () -> Unit = {},
) {
    val mesh = MeshTheme.colors
    var searchOpen by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    var showVpnDialog by remember { mutableStateOf(false) }

    val devices = remember(allDevices, query) {
        if (query.isBlank()) allDevices
        else allDevices.filter {
            it.who.contains(query, true) ||
                it.name.contains(query, true) ||
                it.os.contains(query, true) ||
                it.ip.contains(query, true)
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(PaddingValues(horizontal = 20.dp)),
    ) {
        Spacer(Modifier.height(14.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            MeshDropLockup(markSize = 24.dp, fontSize = 21.sp)
            Spacer(Modifier.weight(1f))
            MeshChip(
                text = if (isStarting) stringResource(R.string.discovery_scanning) else "${devices.size}",
                tone = ChipTone.LIME,
                mono = true,
            )
            Spacer(Modifier.width(6.dp))
            MeshChip(
                text = stringResource(R.string.vpn_quick_btn),
                tone = if (vpnAddresses.isNotEmpty() || vpnPeers.isNotEmpty()) ChipTone.FLAME else ChipTone.OUTLINE,
                mono = true,
                modifier = Modifier.clickable { showVpnDialog = true },
            )
            Spacer(Modifier.width(6.dp))
            MeshIconBtn(
                icon = Icons.Outlined.Search,
                contentDescription = stringResource(R.string.common_search),
                bordered = true,
                sizeDp = 34.dp,
                onClick = { searchOpen = !searchOpen; if (!searchOpen) query = "" },
            )
            Spacer(Modifier.width(6.dp))
            MeshIconBtn(
                icon = Icons.Outlined.Settings,
                contentDescription = stringResource(R.string.common_settings),
                bordered = true,
                sizeDp = 34.dp,
                onClick = onOpenMore,
            )
        }

        if (vpnAddresses.isNotEmpty() || vpnPeers.isNotEmpty()) {
            Spacer(Modifier.height(10.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .waterDroplet(corner = 14.dp)
                    .clickable { showVpnDialog = true }
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(Icons.Outlined.Lan, contentDescription = null, tint = mesh.flame, modifier = Modifier.size(16.dp))
                Text(
                    text = vpnAddresses.firstOrNull()?.let { "VPN · $it" }
                        ?: stringResource(R.string.vpn_saved_peers, vpnPeers.size),
                    style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W600, fontSize = 11.5.sp, color = mesh.textPrimary),
                    modifier = Modifier.weight(1f),
                )
                Icon(
                    imageVector = Icons.Outlined.Refresh,
                    contentDescription = stringResource(R.string.vpn_probe_now),
                    tint = mesh.accent,
                    modifier = Modifier.size(16.dp).clickable { onRefreshDiscovery() },
                )
            }
        }

        if (searchOpen) {
            Spacer(Modifier.height(10.dp))
            Box(
                Modifier
                    .fillMaxWidth()
                    .dropletCapsule()
                    .padding(PaddingValues(horizontal = 16.dp, vertical = 10.dp)),
            ) {
                BasicTextField(
                    value = query,
                    onValueChange = { query = it },
                    singleLine = true,
                    textStyle = TextStyle(fontFamily = Geist, fontSize = 13.5.sp, color = mesh.textPrimary),
                    cursorBrush = SolidColor(mesh.accent),
                    modifier = Modifier.fillMaxWidth(),
                    decorationBox = { inner ->
                        if (query.isEmpty()) {
                            Text(
                                stringResource(R.string.common_search),
                                style = TextStyle(fontFamily = Geist, fontSize = 13.sp, color = mesh.textTertiary),
                            )
                        }
                        inner()
                    },
                )
            }
        }

        if (lastError != null) {
            Spacer(Modifier.height(12.dp))
            ErrorSnack(lastError, onDismissError)
        }

        Spacer(Modifier.height(16.dp))

        val gradient = Brush.horizontalGradient(listOf(mesh.accent, mesh.online))
        Text(
            text = stringResource(R.string.discovery_device_count, devices.size),
            style = TextStyle(
                fontFamily = SpaceGrotesk,
                fontWeight = FontWeight.W700,
                fontSize = 32.sp,
                letterSpacing = (-0.6).sp,
                brush = gradient,
            ),
        )

        Spacer(Modifier.height(12.dp))

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 26.dp)
                .padding(vertical = 18.dp),
            contentAlignment = Alignment.Center,
        ) {
            Radar(
                devices = devices,
                selectedId = selectedId,
                variant = if (selectedId != null) RadarVariant.SWEEP else RadarVariant.PULSE,
                sizeDp = 268.dp,
                myIp = vpnAddresses.firstOrNull() ?: MockMeData.ip,
                onSelect = onSelect,
            )
        }

        AsciiDivider(label = stringResource(R.string.discovery_section_nearby, devices.size))

        if (devices.isEmpty() && !isStarting) {
            EmptyNearbyCard(onOpenVpn = { showVpnDialog = true })
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                devices.forEach { dev ->
                    DeviceRow(
                        device = dev,
                        selected = dev.id == selectedId || dev.fingerprint == selectedId,
                        onClick = { onTapDevice(dev.fingerprint.ifBlank { dev.id }) },
                    )
                }
            }
        }

        Spacer(Modifier.height(84.dp))
    }

    if (showVpnDialog) {
        VpnQuickConnectDialog(
            vpnAddresses = vpnAddresses,
            vpnPeers = vpnPeers,
            listenPort = listenPort,
            onAddPeer = { hostPort ->
                onAddVpnPeer(hostPort)
            },
            onRemovePeer = onRemoveVpnPeer,
            onProbeNow = onRefreshDiscovery,
            onDismiss = { showVpnDialog = false },
        )
    }
}

@Composable
internal fun VpnQuickConnectDialog(
    vpnAddresses: List<String>,
    vpnPeers: List<String>,
    listenPort: Int,
    onAddPeer: (String) -> Unit,
    onRemovePeer: (String) -> Unit,
    onProbeNow: () -> Unit,
    onDismiss: () -> Unit,
) {
    val mesh = MeshTheme.colors
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    var input by remember { mutableStateOf("") }

    fun submitInput() {
        val trimmed = input.trim()
        if (trimmed.isNotEmpty()) {
            onAddPeer(trimmed)
            input = ""
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = stringResource(R.string.vpn_dialog_title),
                    style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 18.sp, color = mesh.textPrimary),
                    modifier = Modifier.weight(1f),
                )
                MeshChip(
                    text = stringResource(R.string.vpn_ports_info, if (listenPort > 0) listenPort else 9580),
                    tone = ChipTone.LIME,
                    mono = true,
                )
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                // Active local VPN interface IPs
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(mesh.surface)
                        .border(1.dp, mesh.outline, RoundedCornerShape(12.dp))
                        .padding(horizontal = 12.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = stringResource(R.string.vpn_local_tunnel),
                            style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 11.5.sp, color = mesh.textSecondary),
                        )
                        Text(
                            text = if (vpnAddresses.isEmpty()) stringResource(R.string.vpn_no_tunnel) else vpnAddresses.joinToString(", "),
                            style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W600, fontSize = 12.5.sp, color = mesh.textPrimary),
                        )
                    }
                    if (vpnAddresses.isNotEmpty()) {
                        Icon(
                            imageVector = Icons.Outlined.ContentCopy,
                            contentDescription = stringResource(R.string.common_copy),
                            tint = mesh.accent,
                            modifier = Modifier
                                .size(16.dp)
                                .clickable {
                                    scope.launch {
                                        clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("vpn_ip", vpnAddresses.first())))
                                    }
                                },
                        )
                    }
                }

                // Input field for host or host:9581
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(mesh.surface)
                        .border(1.dp, mesh.accent.copy(alpha = 0.45f), RoundedCornerShape(12.dp))
                        .padding(horizontal = 12.dp, vertical = 11.dp),
                ) {
                    BasicTextField(
                        value = input,
                        onValueChange = { input = it },
                        singleLine = true,
                        textStyle = TextStyle(fontFamily = GeistMono, fontSize = 13.sp, color = mesh.textPrimary),
                        cursorBrush = SolidColor(mesh.accent),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { submitInput() }),
                        modifier = Modifier.fillMaxWidth(),
                        decorationBox = { inner ->
                            if (input.isEmpty()) {
                                Text(
                                    text = stringResource(R.string.vpn_input_hint),
                                    style = TextStyle(fontFamily = Geist, fontSize = 12.sp, color = mesh.textTertiary),
                                )
                            }
                            inner()
                        },
                    )
                }

                if (vpnPeers.isNotEmpty()) {
                    Text(
                        text = stringResource(R.string.vpn_saved_peers, vpnPeers.size),
                        style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 11.5.sp, color = mesh.textTertiary),
                    )
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        vpnPeers.forEach { peer ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(mesh.surface)
                                    .padding(horizontal = 10.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = peer,
                                    style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W600, fontSize = 12.sp, color = mesh.textPrimary),
                                    modifier = Modifier.weight(1f),
                                )
                                Icon(
                                    imageVector = Icons.Outlined.Close,
                                    contentDescription = stringResource(R.string.common_close),
                                    tint = mesh.danger,
                                    modifier = Modifier.size(16.dp).clickable { onRemovePeer(peer) },
                                )
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                if (input.isNotBlank()) submitInput() else onProbeNow()
                onDismiss()
            }) {
                Text(stringResource(if (input.isNotBlank()) R.string.vpn_add_connect else R.string.vpn_probe_now))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.common_close))
            }
        },
    )
}

@Composable
private fun ErrorSnack(message: String, onDismiss: () -> Unit) {
    val mesh = MeshTheme.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .border(1.dp, ErrorRed.copy(alpha = 0.5f), RoundedCornerShape(14.dp))
            .background(ErrorRed.copy(alpha = 0.08f))
            .padding(PaddingValues(horizontal = 14.dp, vertical = 10.dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = stringResource(R.string.discovery_error_title),
                style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W700, fontSize = 12.sp, color = ErrorRed),
            )
            Text(
                text = message,
                style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W500, fontSize = 11.sp, color = mesh.textSecondary),
            )
        }
        MeshIconBtn(icon = Icons.Outlined.Close, contentDescription = stringResource(R.string.common_close), sizeDp = 28.dp, onClick = onDismiss)
    }
}

@Composable
private fun EmptyNearbyCard(onOpenVpn: () -> Unit = {}) {
    val mesh = MeshTheme.colors
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .waterDroplet(corner = 18.dp)
            .padding(PaddingValues(horizontal = 18.dp, vertical = 22.dp)),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = stringResource(R.string.discovery_empty_title),
            style = TextStyle(
                fontFamily = Geist,
                fontWeight = FontWeight.W600,
                fontSize = 14.5.sp,
                color = mesh.textSecondary,
            ),
            textAlign = TextAlign.Center,
        )
        MeshChip(
            text = stringResource(R.string.vpn_quick_btn),
            tone = ChipTone.LIME,
            mono = true,
            modifier = Modifier.clickable { onOpenVpn() },
        )
    }
}
