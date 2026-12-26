package com.welape.meshdrop.ui.tabs

import android.content.ClipData
import android.widget.Toast
import com.welape.meshdrop.BuildConfig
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
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Bolt
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.Devices
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Key
import androidx.compose.material.icons.outlined.Lan
import androidx.compose.material.icons.outlined.PersonAddAlt
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.data.IdentityStore
import com.welape.meshdrop.mock.MockMeData
import com.welape.meshdrop.mock.MockTrustList
import com.welape.meshdrop.transport.DEFAULT_TCP_PORT
import com.welape.meshdrop.transport.ShareEngine
import com.welape.meshdrop.ui.components.AsciiDivider
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.MeshAvatar
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.components.MeshDropMark
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.components.MonoLabel
import com.welape.meshdrop.ui.theme.AvatarMint
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlinx.coroutines.launch

@Composable
fun MeScreen(
    onOpenPairing: () -> Unit = {},
    onOpenOnboarding: () -> Unit = {},
    onOpenHistory: () -> Unit = {},
    onOpenClipboard: (() -> Unit)? = null,
    engine: ShareEngine? = null,
) {
    val mesh = MeshTheme.colors
    val context = LocalContext.current
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    var showResetDialog by remember { mutableStateOf(false) }
    var showVpnDialog by remember { mutableStateOf(false) }

    val trusted = engine?.trusted?.collectAsState()?.value
    val trustCount = trusted?.size ?: MockTrustList.size
    val vpnAddresses = engine?.vpnAddresses?.collectAsState()?.value ?: emptyList()
    val vpnPeers = engine?.vpnPeers?.collectAsState()?.value ?: emptyList()
    val listenPort = engine?.listenPort?.collectAsState()?.value ?: DEFAULT_TCP_PORT

    val fingerprintGroups = engine?.identity?.fingerprint?.let { groupFingerprint(it) }
        ?: MockMeData.fingerprintGroups
    val selfName = engine?.displayName ?: MockMeData.name
    val selfSubtitle = engine?.let { "${it.identity.id.take(8)} · :${if (listenPort > 0) listenPort else DEFAULT_TCP_PORT}" }
        ?: "${MockMeData.os} · ${MockMeData.ip}"

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(PaddingValues(horizontal = 20.dp)),
    ) {
        Spacer(Modifier.height(16.dp))

        // Native Material 3 + Glacier Top Bar
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                text = stringResource(R.string.nav_me),
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 26.sp,
                    color = mesh.textPrimary,
                    letterSpacing = (-0.5).sp,
                ),
            )
            Spacer(Modifier.weight(1f))
            MeshIconBtn(
                icon = Icons.Outlined.Info,
                contentDescription = stringResource(R.string.me_section_about),
                bordered = true,
                sizeDp = 36.dp,
                onClick = onOpenOnboarding,
            )
        }

        Spacer(Modifier.height(14.dp))

        // Identity Glass Card
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 22.dp)
                .padding(PaddingValues(horizontal = 18.dp, vertical = 18.dp)),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                MeshAvatar(
                    initials = stringResource(R.string.me_self_initials),
                    color = AvatarMint,
                    sizeDp = 52,
                    ringColor = mesh.accent,
                )
                Spacer(Modifier.width(14.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        selfName,
                        style = TextStyle(
                            fontFamily = SpaceGrotesk,
                            fontWeight = FontWeight.W700,
                            fontSize = 20.sp,
                            color = mesh.textPrimary,
                        ),
                    )
                    Text(
                        selfSubtitle,
                        style = TextStyle(
                            fontFamily = GeistMono,
                            fontWeight = FontWeight.W500,
                            fontSize = 11.sp,
                            color = mesh.textTertiary,
                        ),
                    )
                }
                MeshChip(text = stringResource(R.string.me_visibility_chip), tone = ChipTone.LIME, mono = true)
            }
            Spacer(Modifier.height(14.dp))
            FingerprintRow(
                groups = fingerprintGroups,
                onCopy = {
                    val fullFp = fingerprintGroups.joinToString(" ")
                    scope.launch {
                        clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("fingerprint", fullFp)))
                        Toast.makeText(context, context.getString(R.string.me_copied_fp), Toast.LENGTH_SHORT).show()
                    }
                },
            )
        }

        // VPN & Direct Connect Card
        AsciiDivider(label = stringResource(R.string.vpn_section_title))
        SettingsCard {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { showVpnDialog = true }
                    .padding(PaddingValues(horizontal = 16.dp, vertical = 13.dp)),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(
                    imageVector = Icons.Outlined.Lan,
                    contentDescription = null,
                    tint = mesh.accent,
                    modifier = Modifier.size(20.dp),
                )
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = if (vpnAddresses.isNotEmpty()) vpnAddresses.joinToString(" · ") else stringResource(R.string.vpn_no_tunnel),
                        style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 13.5.sp, color = mesh.textPrimary),
                    )
                    Text(
                        text = stringResource(R.string.vpn_ports_info, if (listenPort > 0) listenPort else DEFAULT_TCP_PORT),
                        style = TextStyle(fontFamily = GeistMono, fontSize = 10.5.sp, color = mesh.textTertiary),
                    )
                }
                if (engine != null) {
                    MeshIconBtn(
                        icon = Icons.Outlined.Refresh,
                        contentDescription = stringResource(R.string.vpn_probe_now),
                        bordered = true,
                        sizeDp = 30.dp,
                        onClick = { engine.refreshDiscovery() },
                    )
                    Spacer(Modifier.width(8.dp))
                }
                MeshChip(
                    text = stringResource(R.string.vpn_quick_btn),
                    tone = ChipTone.LIME,
                    mono = true,
                    modifier = Modifier.clickable { showVpnDialog = true },
                )
            }

            if (vpnPeers.isNotEmpty()) {
                vpnPeers.forEach { peer ->
                    DividerThin()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(PaddingValues(horizontal = 16.dp, vertical = 10.dp)),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = peer,
                            style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W600, fontSize = 12.5.sp, color = mesh.textPrimary),
                            modifier = Modifier.weight(1f),
                        )
                        Icon(
                            imageVector = Icons.Outlined.Close,
                            contentDescription = stringResource(R.string.common_close),
                            tint = mesh.danger,
                            modifier = Modifier
                                .size(17.dp)
                                .clickable { engine?.removeVpnPeer(peer) },
                        )
                    }
                }
            }
        }

        AsciiDivider(label = stringResource(R.string.me_section_library))
        SettingsCard {
            ChevronRow(
                icon = Icons.Outlined.History,
                title = stringResource(R.string.me_history_title),
                badge = null,
                onClick = onOpenHistory,
            )
            if (onOpenClipboard != null) {
                DividerThin()
                ChevronRow(
                    icon = Icons.Outlined.ContentPaste,
                    title = stringResource(R.string.me_clipboard_title),
                    badge = null,
                    onClick = onOpenClipboard,
                )
            }
            if (engine != null) {
                DividerThin()
                val autoAccept = engine.autoAcceptFromTrusted.collectAsState().value
                SwitchRow(
                    icon = Icons.Outlined.Bolt,
                    title = stringResource(R.string.me_auto_accept),
                    checked = autoAccept,
                    onChange = { engine.setAutoAcceptFromTrusted(it) },
                )
            }
        }

        AsciiDivider(label = stringResource(R.string.me_section_security))
        SettingsCard {
            ChevronRow(
                icon = Icons.Outlined.Devices,
                title = stringResource(R.string.me_paired_devices),
                badge = stringResource(R.string.me_paired_devices_sub, trustCount),
            )
            DividerThin()
            ChevronRow(
                icon = Icons.Outlined.PersonAddAlt,
                title = stringResource(R.string.me_scan_pair),
                badge = null,
                onClick = onOpenPairing,
            )
            DividerThin()
            ChevronRow(
                icon = Icons.Outlined.Key,
                title = stringResource(R.string.me_reset_identity),
                badge = null,
                onClick = { showResetDialog = true },
            )
        }

        if (showResetDialog) {
            AlertDialog(
                onDismissRequest = { showResetDialog = false },
                title = { Text(stringResource(R.string.me_reset_dialog_title)) },
                text = { Text(stringResource(R.string.me_reset_dialog_body)) },
                confirmButton = {
                    TextButton(onClick = {
                        IdentityStore.reset(context)
                        Toast.makeText(context, context.getString(R.string.me_reset_toast), Toast.LENGTH_LONG).show()
                        showResetDialog = false
                    }) { Text(stringResource(R.string.me_reset_confirm)) }
                },
                dismissButton = {
                    TextButton(onClick = { showResetDialog = false }) { Text(stringResource(R.string.common_cancel)) }
                },
            )
        }

        if (showVpnDialog) {
            VpnQuickConnectDialog(
                vpnAddresses = vpnAddresses,
                vpnPeers = vpnPeers,
                listenPort = listenPort,
                onAddPeer = { engine?.addVpnPeer(it) },
                onRemovePeer = { engine?.removeVpnPeer(it) },
                onProbeNow = { engine?.refreshDiscovery() },
                onDismiss = { showVpnDialog = false },
            )
        }

        AsciiDivider(label = stringResource(R.string.me_section_trust))
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 20.dp),
        ) {
            if (trusted != null) {
                if (trusted.isEmpty()) {
                    Text(
                        text = stringResource(R.string.pairing_empty),
                        style = TextStyle(fontFamily = Geist, fontSize = 13.sp, color = mesh.textTertiary),
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
                    )
                } else {
                    trusted.forEachIndexed { idx, rec ->
                        TrustRow(
                            deviceName = rec.name,
                            fingerprintGroups = groupFingerprint(rec.fingerprint),
                            onRevoke = { engine.revokeTrust(rec.fingerprint) },
                        )
                        if (idx != trusted.lastIndex) DividerThin()
                    }
                }
            } else {
                MockTrustList.forEachIndexed { idx, rec ->
                    TrustRow(
                        deviceName = rec.deviceName,
                        fingerprintGroups = rec.fingerprintGroups,
                        onRevoke = {},
                    )
                    if (idx != MockTrustList.lastIndex) DividerThin()
                }
            }
        }

        AsciiDivider(label = stringResource(R.string.me_section_about))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 20.dp)
                .clickable { onOpenOnboarding() }
                .padding(PaddingValues(horizontal = 18.dp, vertical = 16.dp)),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            MeshDropMark(size = 26.dp)
            Column {
                Text(
                    stringResource(R.string.me_about_version, BuildConfig.VERSION_NAME),
                    style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 15.sp, color = mesh.textPrimary),
                )
                Text(
                    stringResource(R.string.me_about_tagline),
                    style = TextStyle(fontFamily = Geist, fontSize = 12.sp, color = mesh.textSecondary),
                )
            }
        }

        Spacer(Modifier.height(80.dp))
    }
}

private fun groupFingerprint(fp: String): List<String> = fp.uppercase().chunked(4)

@Composable
private fun FingerprintRow(groups: List<String>, onCopy: () -> Unit) {
    val mesh = MeshTheme.colors
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .clickable(onClick = onCopy)
            .padding(vertical = 2.dp),
    ) {
        MonoLabel("FP")
        Spacer(Modifier.width(8.dp))
        Text(
            text = groups.take(6).joinToString(" · "),
            style = TextStyle(
                fontFamily = GeistMono,
                fontWeight = FontWeight.W600,
                fontSize = 12.sp,
                color = mesh.textSecondary,
                letterSpacing = 0.8.sp,
            ),
            modifier = Modifier.weight(1f),
        )
        Icon(
            imageVector = Icons.Outlined.ContentCopy,
            contentDescription = stringResource(R.string.common_copy),
            tint = mesh.textTertiary,
            modifier = Modifier.size(14.dp),
        )
    }
}

@Composable
private fun SettingsCard(content: @Composable () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .waterDroplet(corner = 20.dp),
    ) {
        content()
    }
}

@Composable
private fun SwitchRow(
    icon: ImageVector,
    title: String,
    checked: Boolean,
    onChange: (Boolean) -> Unit,
) {
    val mesh = MeshTheme.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(PaddingValues(horizontal = 16.dp, vertical = 9.dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(imageVector = icon, contentDescription = null, tint = mesh.accent, modifier = Modifier.size(19.dp))
        Spacer(Modifier.width(12.dp))
        Text(
            title,
            style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = mesh.textPrimary),
            modifier = Modifier.weight(1f),
        )
        Switch(
            checked = checked,
            onCheckedChange = onChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = mesh.onAccent,
                checkedTrackColor = mesh.accent,
                checkedBorderColor = mesh.accent,
                uncheckedThumbColor = mesh.textTertiary,
                uncheckedTrackColor = mesh.surface,
                uncheckedBorderColor = mesh.outline,
            ),
        )
    }
}

@Composable
private fun ChevronRow(
    icon: ImageVector,
    title: String,
    badge: String?,
    onClick: () -> Unit = {},
) {
    val mesh = MeshTheme.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(PaddingValues(horizontal = 16.dp, vertical = 13.dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(imageVector = icon, contentDescription = null, tint = mesh.accent, modifier = Modifier.size(19.dp))
        Spacer(Modifier.width(12.dp))
        Text(
            title,
            style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = mesh.textPrimary),
            modifier = Modifier.weight(1f),
        )
        if (!badge.isNullOrBlank()) {
            MeshChip(text = badge, tone = ChipTone.MUTE, mono = true)
            Spacer(Modifier.width(8.dp))
        }
        Text(
            "›",
            style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W400, fontSize = 20.sp, color = mesh.textTertiary),
        )
    }
}

@Composable
private fun TrustRow(
    deviceName: String,
    fingerprintGroups: List<String>,
    onRevoke: () -> Unit,
) {
    val mesh = MeshTheme.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(PaddingValues(horizontal = 16.dp, vertical = 12.dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                deviceName,
                style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 13.5.sp, color = mesh.textPrimary),
            )
            Text(
                text = fingerprintGroups.take(4).joinToString(" · "),
                style = TextStyle(fontFamily = GeistMono, fontSize = 10.5.sp, color = mesh.textTertiary),
            )
        }
        Box(
            Modifier
                .clip(RoundedCornerShape(999.dp))
                .background(Color.Transparent)
                .border(1.dp, mesh.outline, RoundedCornerShape(999.dp))
                .clickable { onRevoke() }
                .padding(PaddingValues(horizontal = 12.dp, vertical = 5.dp)),
        ) {
            Text(
                stringResource(R.string.me_trust_revoke),
                style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 11.5.sp, color = mesh.danger),
            )
        }
    }
}

@Composable
private fun DividerThin() {
    val mesh = MeshTheme.colors
    Box(
        Modifier
            .fillMaxWidth()
            .height(0.8.dp)
            .background(mesh.divider),
    )
}
