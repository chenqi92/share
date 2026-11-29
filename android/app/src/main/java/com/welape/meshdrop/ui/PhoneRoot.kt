package com.welape.meshdrop.ui

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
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
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.ChatBubbleOutline
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.Radar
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.data.TransferStatus
import com.welape.meshdrop.mock.MockChatPreviews
import com.welape.meshdrop.mock.MockDevices
import com.welape.meshdrop.mock.MockHistory
import com.welape.meshdrop.transport.ShareEngine
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.sheets.DevicePickerSheet
import com.welape.meshdrop.ui.sheets.FileOfferSheet
import com.welape.meshdrop.ui.sheets.OnboardingSheet
import com.welape.meshdrop.ui.sheets.PairingSheet
import com.welape.meshdrop.ui.sheets.SendBottomSheet
import com.welape.meshdrop.ui.tabs.ChatDetailScreen
import com.welape.meshdrop.ui.tabs.ChatListScreen
import com.welape.meshdrop.ui.tabs.ClipboardScreen
import com.welape.meshdrop.ui.tabs.DiscoverScreen
import com.welape.meshdrop.ui.tabs.HistoryScreen
import com.welape.meshdrop.ui.tabs.MeScreen
import com.welape.meshdrop.ui.tabs.TransferScreen
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.GlacierBackdrop
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.dropletCapsule

@Composable
fun PhoneRoot(state: MeshAppState, engine: ShareEngine? = null) {
    val context = LocalContext.current
    var inChatDetail by remember { mutableStateOf(false) }
    var inHistory by remember { mutableStateOf(false) }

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
    val historyUi = realHistoryRaw?.map { it.toUiHistoryItem() }
        ?: if (engine == null) MockHistory else emptyList()
    val chatPreviewsUi = realHistoryRaw?.toChatPreviews()
        ?: if (engine == null) MockChatPreviews else emptyList()

    fun uiDeviceFor(id: String) = devicesUi.firstOrNull { it.fingerprint == id || it.id == id }
        ?: realHistoryRaw?.firstOrNull { it.peer.fingerprint == id }?.peer?.toUiDevice(fallbackName = unnamedFallback)

    val chatUnread = (engine?.unreadByPeer?.collectAsState()?.value ?: emptyMap()).values.sum()
    val activeTransfers = realHistoryRaw?.count { it.status is TransferStatus.Transferring } ?: 0
    var promptedPairingId by remember { mutableStateOf<String?>(null) }
    var promptedOfferId by remember { mutableStateOf<String?>(null) }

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
        Column(modifier = Modifier.fillMaxSize().systemBarsPadding()) {
            Box(modifier = Modifier.weight(1f)) {
                when (state.tab) {
                    MeshTab.DISCOVER -> if (inChatDetail && state.openChatDeviceId != null) {
                        val chatId = state.openChatDeviceId!!
                        ChatDetailScreen(
                            engine = engine,
                            deviceId = chatId,
                            onBack = { inChatDetail = false },
                            showDropOverlay = state.showDropOverlay,
                            device = uiDeviceFor(chatId),
                            messages = realHistoryRaw?.toChatMessages(chatId),
                            useMockFallback = engine == null,
                            onSendText = { text ->
                                realDevicesRaw?.firstOrNull { it.fingerprint == chatId || it.id == chatId }?.let { engine.sendText(it, text) }
                            },
                            onAttachFile = { state.sheet = MeshSheet.SEND },
                        )
                    } else {
                        DiscoverScreen(
                            selectedId = state.selectedDeviceId,
                            onSelect = { id ->
                                state.selectedDeviceId = id
                                state.openChatDeviceId = id
                                inChatDetail = true
                                engine?.markRead(id)
                            },
                            onTapDevice = { id ->
                                state.openChatDeviceId = id
                                inChatDetail = true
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
                    }
                    MeshTab.CHAT -> if (inChatDetail && state.openChatDeviceId != null) {
                        val chatId = state.openChatDeviceId!!
                        ChatDetailScreen(
                            engine = engine,
                            deviceId = chatId,
                            onBack = { inChatDetail = false },
                            showDropOverlay = state.showDropOverlay,
                            device = uiDeviceFor(chatId),
                            messages = realHistoryRaw?.toChatMessages(chatId),
                            useMockFallback = engine == null,
                            onSendText = { text ->
                                realDevicesRaw?.firstOrNull { it.fingerprint == chatId || it.id == chatId }?.let { engine.sendText(it, text) }
                            },
                            onAttachFile = { state.sheet = MeshSheet.SEND },
                        )
                    } else {
                        ChatListScreen(
                            onOpenChat = {
                                state.openChatDeviceId = it
                                inChatDetail = true
                                engine?.markRead(it)
                            },
                            allPreviews = chatPreviewsUi,
                            devices = devicesUi,
                        )
                    }
                    MeshTab.TRANSFER -> TransferScreen(engine = engine)
                    MeshTab.CLIPBOARD -> ClipboardScreen(
                        engine = engine,
                        onBack = { state.tab = MeshTab.ME },
                    )
                    MeshTab.ME -> if (inHistory) {
                        HistoryScreen(
                            items = historyUi,
                            onBack = { inHistory = false },
                            onOpen = { key ->
                                if (key.isNotBlank()) {
                                    state.openChatDeviceId = key
                                    inHistory = false
                                    inChatDetail = true
                                    state.tab = MeshTab.CHAT
                                    engine?.markRead(key)
                                }
                            },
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

                if (!inChatDetail && state.tab == MeshTab.DISCOVER) {
                    Box(
                        Modifier
                            .align(Alignment.BottomEnd)
                            .padding(end = 20.dp, bottom = 18.dp),
                    ) {
                        MeshIconBtn(
                            icon = Icons.Outlined.Add,
                            contentDescription = stringResource(R.string.common_send),
                            sizeDp = 58.dp,
                            accent = true,
                            onClick = { state.sheet = MeshSheet.SEND },
                        )
                    }
                }
            }

            if (!inChatDetail) {
                BottomNavBar(
                    state = state,
                    chatUnread = chatUnread,
                    activeTransfers = activeTransfers,
                    onPickTab = {
                        state.tab = it
                        inChatDetail = false
                        inHistory = false
                    },
                )
            }
        }

        var pendingDraft by remember { mutableStateOf("") }
        var pendingUris by remember { mutableStateOf<List<Uri>>(emptyList()) }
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

internal fun queryUriMeta(ctx: Context, uri: Uri): Pair<String, Long> {
    var name = uri.lastPathSegment?.substringAfterLast('/') ?: "file"
    var size = 0L
    runCatching {
        ctx.contentResolver.query(uri, null, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
                if (nameIdx >= 0) name = c.getString(nameIdx) ?: name
                if (sizeIdx >= 0) size = c.getLong(sizeIdx)
            }
        }
    }
    return name to size
}

@Composable
fun BottomNavBar(
    state: MeshAppState,
    chatUnread: Int = 0,
    activeTransfers: Int = 0,
    onPickTab: (MeshTab) -> Unit,
) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 10.dp),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .dropletCapsule()
                .padding(PaddingValues(horizontal = 6.dp, vertical = 5.dp)),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            val tabs = listOf(
                Triple(MeshTab.DISCOVER, Icons.Outlined.Radar, stringResource(R.string.nav_discovery_short)),
                Triple(MeshTab.CHAT, Icons.Outlined.ChatBubbleOutline, stringResource(R.string.nav_chat_short)),
                Triple(MeshTab.TRANSFER, Icons.Outlined.SwapVert, stringResource(R.string.nav_transfer_short)),
                Triple(MeshTab.ME, Icons.Outlined.Person, stringResource(R.string.nav_me_short)),
            )
            tabs.forEach { (tab, icon, label) ->
                NavTabItem(
                    icon = icon,
                    label = label,
                    badge = when (tab) {
                        MeshTab.CHAT -> chatUnread
                        MeshTab.TRANSFER -> activeTransfers
                        else -> 0
                    },
                    selected = state.tab == tab,
                    onClick = { onPickTab(tab) },
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

@Composable
private fun NavTabItem(
    icon: ImageVector,
    label: String,
    badge: Int,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val mesh = MeshTheme.colors
    val bg = if (selected) mesh.limeFill else Color.Transparent
    val fg = if (selected) mesh.accent else mesh.textSecondary
    Box(
        modifier = modifier
            .height(52.dp)
            .padding(horizontal = 3.dp, vertical = 2.dp)
            .clip(RoundedCornerShape(999.dp))
            .clickable(onClick = onClick)
            .background(bg),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Box(contentAlignment = Alignment.TopEnd) {
                Icon(imageVector = icon, contentDescription = label, tint = fg, modifier = Modifier.size(20.dp))
                if (badge > 0) {
                    Box(
                        Modifier
                            .size(13.dp)
                            .clip(CircleShape)
                            .background(mesh.accent),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = badge.toString(),
                            style = TextStyle(
                                fontFamily = GeistMono,
                                fontWeight = FontWeight.W700,
                                fontSize = 8.sp,
                                color = mesh.onAccent,
                            ),
                        )
                    }
                }
            }
            Spacer(Modifier.height(2.dp))
            Text(
                text = label,
                style = TextStyle(
                    fontFamily = Geist,
                    fontWeight = if (selected) FontWeight.W700 else FontWeight.W500,
                    fontSize = 10.5.sp,
                    color = fg,
                ),
            )
        }
    }
}
