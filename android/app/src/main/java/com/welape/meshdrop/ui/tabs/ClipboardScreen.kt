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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.ArrowDropDown
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.data.ClipboardEntry
import com.welape.meshdrop.data.Device
import com.welape.meshdrop.mock.ClipKind
import com.welape.meshdrop.mock.MockClips
import com.welape.meshdrop.transport.ShareEngine
import com.welape.meshdrop.ui.components.AsciiDivider
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

@Composable
fun ClipboardScreen(
    engine: ShareEngine? = null,
    onBack: (() -> Unit)? = null,
) {
    val mesh = MeshTheme.colors
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()

    val devices by remember(engine) { engine?.devices ?: MutableStateFlow(emptyList()) }.collectAsState()
    val rawInbox by remember(engine) { engine?.clipboardInbox ?: MutableStateFlow(emptyList()) }.collectAsState()
    val inbox = remember(engine, rawInbox) {
        if (engine != null) rawInbox
        else MockClips.map { c ->
            ClipboardEntry(
                peerName = c.who,
                content = c.body,
                kind = when (c.kind) {
                    ClipKind.LINK -> "link"
                    ClipKind.CODE -> "code"
                    ClipKind.TEXT -> "text"
                },
            )
        }
    }

    var selectedId by remember { mutableStateOf<String?>(null) }
    var draft by remember { mutableStateOf("") }
    var menuOpen by remember { mutableStateOf(false) }

    val target: Device? = devices.firstOrNull { it.id == selectedId } ?: devices.firstOrNull()
    val canPush = engine != null && target != null && draft.isNotBlank()

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(PaddingValues(horizontal = 20.dp)),
    ) {
        Spacer(Modifier.height(16.dp))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (onBack != null) {
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.ArrowBack,
                    contentDescription = stringResource(R.string.common_back),
                    bordered = true,
                    sizeDp = 34.dp,
                    onClick = onBack,
                )
            }
            Text(
                text = stringResource(R.string.clipboard_title),
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 26.sp,
                    color = mesh.textPrimary,
                    letterSpacing = (-0.5).sp,
                ),
            )
            Spacer(Modifier.weight(1f))
            MeshChip(text = "${inbox.size}", tone = ChipTone.LIME, mono = true)
        }

        Spacer(Modifier.height(14.dp))

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 22.dp)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = stringResource(R.string.clipboard_push_to),
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 12.5.sp, color = mesh.textTertiary),
                )
                Spacer(Modifier.width(8.dp))
                Box {
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(mesh.surface)
                            .border(1.dp, mesh.outline, RoundedCornerShape(999.dp))
                            .clickable(enabled = devices.isNotEmpty()) { menuOpen = true }
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = target?.name ?: stringResource(R.string.clipboard_no_device),
                            style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 12.5.sp, color = mesh.textPrimary),
                        )
                        Icon(Icons.Outlined.ArrowDropDown, contentDescription = null, tint = mesh.textSecondary, modifier = Modifier.size(18.dp))
                    }
                    DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                        devices.forEach { d ->
                            DropdownMenuItem(
                                text = { Text(d.name) },
                                onClick = { selectedId = d.id; menuOpen = false },
                            )
                        }
                    }
                }
                Spacer(Modifier.weight(1f))
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(mesh.limeFill)
                        .clickable {
                            scope.launch {
                                val pasted = clipboard.getClipEntry()?.clipData
                                    ?.takeIf { it.itemCount > 0 }
                                    ?.getItemAt(0)?.text?.toString()
                                if (!pasted.isNullOrEmpty()) draft = pasted
                            }
                        }
                        .padding(horizontal = 11.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Icon(Icons.Outlined.ContentPaste, contentDescription = stringResource(R.string.clipboard_read_clipboard), tint = mesh.accent, modifier = Modifier.size(14.dp))
                    Text(
                        text = stringResource(R.string.clipboard_read_clipboard),
                        style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 12.sp, color = mesh.accent),
                    )
                }
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 96.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(mesh.surface)
                    .border(1.dp, mesh.outline, RoundedCornerShape(14.dp))
                    .padding(horizontal = 14.dp, vertical = 12.dp),
            ) {
                BasicTextField(
                    value = draft,
                    onValueChange = { draft = it },
                    textStyle = TextStyle(fontFamily = Geist, fontSize = 13.5.sp, lineHeight = 19.sp, color = mesh.textPrimary),
                    cursorBrush = SolidColor(mesh.accent),
                    maxLines = 6,
                    modifier = Modifier.fillMaxWidth(),
                    decorationBox = { inner ->
                        if (draft.isEmpty()) {
                            Text(
                                text = stringResource(R.string.clipboard_input_placeholder),
                                style = TextStyle(fontFamily = Geist, fontSize = 13.sp, color = mesh.textTertiary),
                            )
                        }
                        inner()
                    },
                )
            }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(if (canPush) mesh.accent else mesh.surface)
                        .border(1.dp, if (canPush) mesh.accent else mesh.outline, RoundedCornerShape(999.dp))
                        .clickable(enabled = canPush) {
                            val dev = target ?: return@clickable
                            val content = draft.trim()
                            if (content.isNotEmpty()) {
                                engine?.pushClipboard(dev, content, ShareEngine.clipKind(content))
                                draft = ""
                            }
                        }
                        .padding(horizontal = 22.dp, vertical = 9.dp),
                ) {
                    Text(
                        text = stringResource(R.string.clipboard_push),
                        style = TextStyle(
                            fontFamily = Geist,
                            fontWeight = FontWeight.W700,
                            fontSize = 13.sp,
                            color = if (canPush) mesh.onAccent else mesh.textTertiary,
                        ),
                    )
                }
            }
        }

        if (inbox.isEmpty()) {
            Spacer(Modifier.height(16.dp))
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .waterDroplet(corner = 18.dp)
                    .padding(horizontal = 18.dp, vertical = 22.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stringResource(R.string.clipboard_empty),
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W500, fontSize = 13.5.sp, color = mesh.textTertiary),
                )
            }
        } else {
            AsciiDivider(label = stringResource(R.string.clipboard_section_received, inbox.size))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                inbox.forEach { entry ->
                    ClipboardCard(
                        entry = entry,
                        onCopy = { scope.launch { clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("meshdrop", entry.content))) } },
                    )
                }
            }
        }

        Spacer(Modifier.height(80.dp))
    }
}

@Composable
private fun ClipboardCard(entry: ClipboardEntry, onCopy: () -> Unit) {
    val mesh = MeshTheme.colors
    val tone = when (entry.kind) {
        "link" -> ChipTone.LIME
        "code" -> ChipTone.FLAME
        else -> ChipTone.OUTLINE
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .waterDroplet(corner = 18.dp)
            .padding(14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                text = "↓ ${entry.peerName}",
                style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W600, fontSize = 11.sp, color = mesh.accent),
            )
            Spacer(Modifier.weight(1f))
            MeshChip(text = entry.kind.uppercase(), tone = tone, mono = true)
        }
        Spacer(Modifier.height(8.dp))
        Text(
            text = entry.content,
            style = TextStyle(
                fontFamily = if (entry.kind == "code") GeistMono else Geist,
                fontSize = 13.sp,
                color = mesh.textPrimary,
            ),
        )
        Spacer(Modifier.height(6.dp))
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            TextButton(onClick = onCopy) {
                Icon(Icons.Outlined.ContentCopy, contentDescription = stringResource(R.string.common_copy), tint = mesh.accent, modifier = Modifier.height(15.dp))
                Spacer(Modifier.width(4.dp))
                Text(text = stringResource(R.string.common_copy), style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 12.sp, color = mesh.accent))
            }
        }
    }
}
