package com.welape.meshdrop.ui

import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.ChatBubbleOutline
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Radar
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.SwapVert
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.MockChatPreview
import com.welape.meshdrop.mock.MockChatPreviews
import com.welape.meshdrop.mock.MockDevice
import com.welape.meshdrop.mock.MockDeviceById
import com.welape.meshdrop.mock.MockDevices
import com.welape.meshdrop.mock.MockHistory
import com.welape.meshdrop.mock.MockMeData
import com.welape.meshdrop.transport.ShareEngine
import com.welape.meshdrop.ui.components.AsciiDivider
import com.welape.meshdrop.ui.components.MeshAvatar
import com.welape.meshdrop.ui.components.MeshDropLockup
import com.welape.meshdrop.ui.components.MeshDropMark
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.components.OnlineDot
import com.welape.meshdrop.ui.sheets.DevicePickerSheet
import com.welape.meshdrop.ui.sheets.FileOfferSheet
import com.welape.meshdrop.ui.sheets.OnboardingSheet
import com.welape.meshdrop.ui.sheets.PairingSheet
import com.welape.meshdrop.ui.sheets.SendBottomSheet
import com.welape.meshdrop.ui.tabs.ChatDetailScreen
import com.welape.meshdrop.ui.tabs.ClipboardScreen
import com.welape.meshdrop.ui.tabs.DiscoverScreen
import com.welape.meshdrop.ui.tabs.HistoryScreen
import com.welape.meshdrop.ui.tabs.MeScreen
import com.welape.meshdrop.ui.tabs.TransferScreen
import com.welape.meshdrop.ui.theme.AvatarMint
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.GlacierBackdrop
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.waterDroplet

@Composable
fun TabletRoot(state: MeshAppState, engine: ShareEngine? = null) {
    val mesh = MeshTheme.colors
    val context = LocalContext.current

    val realDevicesRaw = engine?.devices?.collectAsState()?.value
    val realHistoryRaw = engine?.history?.collectAsState()?.value
    val pendingPairings = engine?.pendingPairings?.collectAsState()?.value ?: emptyList()
    val pendingFileOffers = engine?.pendingFileOffers?.collectAsState()?.value ?: emptyList()
    val isStarting = engine?.isStarting?.collectAsState()?.value ?: false
    val lastError = engine?.lastError?.collectAsState()?.value
    val vpnAddresses = engine?.vpnAddresses?.collectAsState()?.value ?: emptyList()
    val vpnPeers = engine?.vpnPeers?.collectAsState()?.value ?: emptyList()
    val listenPort = engine?.listenPort?.collectAsState()?.value ?: 9580

    val unnamedFallback = stringResource(R.string.common_unnamed)
    val devicesUi = realDevicesRaw?.mapIndexed { i, d -> d.toUiDevice(i, unnamedFallback) }
        ?: if (engine == null) MockDevices else emptyList()
    val chatPreviewsUi: List<MockChatPreview> = realHistoryRaw?.toChatPreviews()
        ?: if (engine == null) MockChatPreviews else emptyList()
    val historyUi = realHistoryRaw?.map { it.toUiHistoryItem() }
        ?: if (engine == null) MockHistory else emptyList()

    fun uiDeviceFor(id: String) = devicesUi.firstOrNull { it.fingerprint == id || it.id == id }
        ?: realHistoryRaw?.firstOrNull { it.peer.fingerprint == id }?.peer?.toUiDevice(fallbackName = unnamedFallback)

    var pendingDraft by remember { mutableStateOf("") }
    var pendingUris by remember { mutableStateOf<List<Uri>>(emptyList()) }
    var promptedPairingId by remember { mutableStateOf<String?>(null) }
    var promptedOfferId by remember { mutableStateOf<String?>(null) }
    var inHistory by remember { mutableStateOf(false) }

    LaunchedEffect(state.tab) { if (state.tab != MeshTab.ME) inHistory = false }

    LaunchedEffect(
        pendingPairings.firstOrNull()?.id,
        pendingFileOffers.firstOrNull()?.id,
        state.sheet,
    ) {
        if (state.sheet != MeshSheet.NONE) return@LaunchedEffect
        val pairing = pendingPairings.firstOrNull()
        val offer = pendingFileOffers.firstOrNull()
        when {
            pairing != null && pairing.id.toString() != promptedPairingId -> {
                promptedPairingId = pairing.id.toString()
                state.sheet = MeshSheet.PAIRING
            }
            offer != null && offer.id.toString() != promptedOfferId -> {
                promptedOfferId = offer.id.toString()
                state.sheet = MeshSheet.FILE_OFFER
            }
        }
    }

    GlacierBackdrop {
        Row(
            modifier = Modifier
                .fillMaxSize()
                .systemBarsPadding()
                .padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            NavRail(state = state)

            Column(
                modifier = Modifier
                    .width(308.dp)
                    .fillMaxHeight()
                    .waterDroplet(corner = 24.dp)
                    .padding(top = 16.dp, bottom = 12.dp),
            ) {
                MiddlePanel(
                    state = state,
                    previews = chatPreviewsUi,
                    devices = devicesUi,
                    selfName = engine?.displayName ?: MockMeData.name,
                    selfSubtitle = engine?.let { "${it.identity.id.take(8)} · LAN" }
                        ?: "${MockMeData.os} · ${MockMeData.ip}",
                    onSelectPeer = { key ->
                        state.openChatDeviceId = key
                        state.tab = MeshTab.CHAT
                        engine?.markRead(key)
                    },
                )
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .waterDroplet(corner = 24.dp),
            ) {
                when (state.tab) {
                    MeshTab.DISCOVER -> DiscoverScreen(
                        selectedId = state.selectedDeviceId,
                        onSelect = { id ->
                            state.selectedDeviceId = id
                            state.openChatDeviceId = id
                            state.tab = MeshTab.CHAT
                            engine?.markRead(id)
                        },
                        onTapDevice = { id ->
                            state.openChatDeviceId = id
                            state.tab = MeshTab.CHAT
                            engine?.markRead(id)
                        },
                        allDevices = devicesUi,
                        isStarting = isStarting,
                        lastError = lastError,
                        onDismissError = { engine?.clearLastError() },
                        onOpenMore = { state.tab = MeshTab.ME },
                        vpnAddresses = vpnAddresses,
                        vpnPeers = vpnPeers,
                        listenPort = listenPort,
                        onAddVpnPeer = { engine?.addVpnPeer(it) },
                        onRemoveVpnPeer = { engine?.removeVpnPeer(it) },
                        onRefreshDiscovery = { engine?.refreshDiscovery() },
                    )
                    MeshTab.CHAT -> {
                        val activeId = state.openChatDeviceId
                            ?: devicesUi.firstOrNull()?.let { it.fingerprint.ifBlank { it.id } }
                            ?: chatPreviewsUi.firstOrNull()?.deviceId
                        if (activeId != null) {
                            ChatDetailScreen(
                                engine = engine,
                                deviceId = activeId,
                                onBack = null,
                                showDropOverlay = state.showDropOverlay,
                                device = uiDeviceFor(activeId),
                                messages = realHistoryRaw?.toChatMessages(activeId),
                                useMockFallback = engine == null,
                                onSendText = { text ->
                                    realDevicesRaw?.firstOrNull { it.fingerprint == activeId || it.id == activeId }?.let { engine.sendText(it, text) }
                                },
                                onAttachFile = { state.sheet = MeshSheet.SEND },
                            )
                        }
                    }
                    MeshTab.TRANSFER -> TransferScreen(engine = engine)
                    MeshTab.CLIPBOARD -> ClipboardScreen(engine = engine)
                    MeshTab.ME -> if (inHistory) {
                        HistoryScreen(
                            items = historyUi,
                            onBack = { inHistory = false },
                        )
                    } else {
                        MeScreen(
                            onOpenPairing = { state.sheet = MeshSheet.PAIRING },
                            onOpenOnboarding = { state.sheet = MeshSheet.ONBOARDING },
                            onOpenHistory = { inHistory = true },
                            onOpenClipboard = { state.tab = MeshTab.CLIPBOARD },
                            engine = engine,
                        )
                    }
                }
            }
        }

        when (state.sheet) {
            MeshSheet.SEND -> SendBottomSheet(
                onDismiss = { state.sheet = MeshSheet.NONE },
                onPickDevices = { state.sheet = MeshSheet.PICKER },
                onSendTextDraft = { pendingDraft = it },
                onPickFiles = { uris ->
                    pendingUris = uris
                    state.sheet = MeshSheet.PICKER
                },
            )
            MeshSheet.PICKER -> DevicePickerSheet(
                state = state,
                onClose = { state.sheet = MeshSheet.NONE },
                devices = devicesUi,
                onSendToSelected = { picked ->
                    if (engine != null) {
                        val byId = (realDevicesRaw ?: emptyList()).associateBy { it.id }
                        val draft = pendingDraft
                        val uris = pendingUris
                        picked.forEach { ui ->
                            val target = byId[ui.id] ?: realDevicesRaw?.firstOrNull { it.fingerprint == ui.fingerprint }
                            if (target != null) {
                                if (draft.isNotBlank()) engine.sendText(target, draft)
                                uris.forEach { uri ->
                                    val (name, size) = queryUriMeta(context, uri)
                                    engine.sendFile(target, uri, name, size)
                                }
                            }
                        }
                        pendingDraft = ""
                        pendingUris = emptyList()
                    }
                },
            )
            MeshSheet.PAIRING -> {
                val pairing = pendingPairings.firstOrNull()
                PairingSheet(
                    pairing = pairing,
                    useMockFallback = engine == null,
                    onDecision = { decision -> pairing?.id?.let { engine?.respondToPairing(it, decision) } },
                    onClose = { state.sheet = MeshSheet.NONE },
                )
            }
            MeshSheet.FILE_OFFER -> {
                val offer = pendingFileOffers.firstOrNull()
                FileOfferSheet(
                    offer = offer,
                    pendingCount = pendingFileOffers.size,
                    useMockFallback = engine == null,
                    onRespond = { accept ->
                        if (accept && pendingFileOffers.size > 1) {
                            pendingFileOffers.forEach { engine?.respondToFileOffer(it.id, true) }
                        } else {
                            offer?.id?.let { engine?.respondToFileOffer(it, accept) }
                        }
                    },
                    onClose = { state.sheet = MeshSheet.NONE },
                )
            }
            MeshSheet.ONBOARDING -> OnboardingSheet(onClose = { state.sheet = MeshSheet.NONE })
            MeshSheet.NONE -> Unit
        }
    }
}

@Composable
private fun NavRail(state: MeshAppState) {
    Column(
        modifier = Modifier
            .width(78.dp)
            .fillMaxHeight()
            .waterDroplet(corner = 24.dp)
            .padding(vertical = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        MeshDropMark(size = 28.dp)
        Spacer(Modifier.height(18.dp))
        val items = listOf(
            Triple(MeshTab.DISCOVER, Icons.Outlined.Radar, stringResource(R.string.nav_discovery_short)),
            Triple(MeshTab.CHAT, Icons.Outlined.ChatBubbleOutline, stringResource(R.string.nav_chat_short)),
            Triple(MeshTab.CLIPBOARD, Icons.Outlined.ContentPaste, stringResource(R.string.clipboard_title)),
            Triple(MeshTab.TRANSFER, Icons.Outlined.SwapVert, stringResource(R.string.nav_transfer_short)),
            Triple(MeshTab.ME, Icons.Outlined.Person, stringResource(R.string.nav_me_short)),
        )
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            items.forEach { (tab, icon, label) ->
                RailItem(
                    icon = icon,
                    label = label,
                    selected = state.tab == tab,
                    onClick = { state.tab = tab },
                )
            }
        }
        Spacer(Modifier.weight(1f))
        MeshIconBtn(
            icon = Icons.Outlined.Add,
            contentDescription = stringResource(R.string.common_send),
            sizeDp = 48.dp,
            accent = true,
            onClick = { state.sheet = MeshSheet.SEND },
        )
    }
}

@Composable
private fun RailItem(icon: ImageVector, label: String, selected: Boolean, onClick: () -> Unit) {
    val mesh = MeshTheme.colors
    val bg = if (selected) mesh.limeFill else Color.Transparent
    val fg = if (selected) mesh.accent else mesh.textSecondary
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier
            .width(64.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(bg)
            .clickable(onClick = onClick)
            .padding(PaddingValues(vertical = 9.dp, horizontal = 4.dp)),
    ) {
        Icon(imageVector = icon, contentDescription = label, tint = fg, modifier = Modifier.size(20.dp))
        Spacer(Modifier.height(3.dp))
        Text(
            text = label,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            style = TextStyle(
                fontFamily = Geist,
                fontWeight = if (selected) FontWeight.W700 else FontWeight.W500,
                fontSize = 10.sp,
                color = fg,
            ),
        )
    }
}

@Composable
private fun MiddlePanel(
    state: MeshAppState,
    previews: List<MockChatPreview> = MockChatPreviews,
    devices: List<MockDevice> = MockDevices,
    selfName: String = MockMeData.name,
    selfSubtitle: String = "${MockMeData.os} · ${MockMeData.ip}",
    onSelectPeer: (String) -> Unit = {},
) {
    val mesh = MeshTheme.colors
    val byId = devices.associateBy { it.fingerprint.ifBlank { it.id } }
    val previewByPeer = previews.associateBy { it.deviceId }

    Column(modifier = Modifier.padding(horizontal = 14.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MeshDropLockup(markSize = 22.dp, fontSize = 18.sp)
            Spacer(Modifier.weight(1f))
            Icon(
                Icons.Outlined.Settings,
                contentDescription = stringResource(R.string.common_settings),
                tint = mesh.textTertiary,
                modifier = Modifier.size(20.dp).clickable { state.tab = MeshTab.ME },
            )
        }
        Spacer(Modifier.height(10.dp))

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 16.dp)
                .padding(PaddingValues(horizontal = 12.dp, vertical = 10.dp)),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(contentAlignment = Alignment.BottomEnd) {
                MeshAvatar(
                    initials = stringResource(R.string.me_self_initials),
                    color = AvatarMint,
                    sizeDp = 34,
                    ringColor = mesh.accent,
                )
                Box(Modifier.size(10.dp)) { OnlineDot(sizeDp = 9) }
            }
            Spacer(Modifier.width(10.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    selfName,
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W700, fontSize = 13.sp, color = mesh.textPrimary),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    selfSubtitle,
                    style = TextStyle(fontFamily = GeistMono, fontSize = 10.sp, color = mesh.textTertiary),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        // Unified Online Devices + Recent Conversations list
        val mergedKeys = remember(devices, previews) {
            val onlineKeys = devices.map { it.fingerprint.ifBlank { it.id } }
            val recentKeys = previews.map { it.deviceId }
            (onlineKeys + recentKeys).distinct()
        }

        AsciiDivider(label = stringResource(R.string.tablet_section_conversations, mergedKeys.size))

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            mergedKeys.forEach { key ->
                val device = byId[key] ?: MockDeviceById(key)
                val chat = previewByPeer[key]
                if (device == null && chat == null) return@forEach
                val displayName = device?.who ?: chat?.peerName ?: key.take(8)
                val initials = device?.initials ?: displayName.take(2).uppercase()
                val avatarColor = device?.color ?: AvatarMint
                val online = device?.online == true
                val snippet = chat?.lastSnippet ?: device?.os ?: ""
                val time = chat?.lastTime ?: ""
                val unread = chat?.unread ?: 0
                val isSelected = state.openChatDeviceId == key

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .waterDroplet(corner = 16.dp, selected = isSelected)
                        .clickable { onSelectPeer(key) }
                        .padding(PaddingValues(horizontal = 11.dp, vertical = 10.dp)),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(contentAlignment = Alignment.BottomEnd) {
                        MeshAvatar(initials = initials, color = avatarColor, sizeDp = 36)
                        if (online) Box(Modifier.size(11.dp)) { OnlineDot(sizeDp = 9) }
                    }
                    Spacer(Modifier.width(10.dp))
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            displayName,
                            style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 13.5.sp, color = mesh.textPrimary),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (snippet.isNotBlank()) {
                            Text(
                                snippet,
                                style = TextStyle(fontFamily = Geist, fontSize = 11.5.sp, color = mesh.textSecondary),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        if (time.isNotBlank()) {
                            Text(time, style = TextStyle(fontFamily = GeistMono, fontSize = 9.5.sp, color = mesh.textTertiary))
                        }
                        if (unread > 0) {
                            Spacer(Modifier.height(4.dp))
                            Box(
                                Modifier.size(18.dp).clip(CircleShape).background(mesh.accent),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    unread.toString(),
                                    style = TextStyle(fontFamily = GeistMono, fontSize = 9.sp, fontWeight = FontWeight.W700, color = mesh.onAccent),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
