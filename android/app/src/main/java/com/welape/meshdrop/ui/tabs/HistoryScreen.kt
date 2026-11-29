package com.welape.meshdrop.ui.tabs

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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.HistoryDir
import com.welape.meshdrop.mock.HistoryKindMock
import com.welape.meshdrop.mock.HistoryStatus
import com.welape.meshdrop.mock.MockHistory
import com.welape.meshdrop.mock.MockHistoryItem
import com.welape.meshdrop.ui.components.AsciiDivider
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.FileRenderCategory
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.components.Photo
import com.welape.meshdrop.ui.components.RichFileBubbleContent
import com.welape.meshdrop.ui.components.RichMarkdownView
import com.welape.meshdrop.ui.components.classifyFileExt
import com.welape.meshdrop.ui.components.openFileExternally
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet

private enum class HistoryFilter { ALL, IMAGE, FILE, TEXT }

@Composable
fun HistoryScreen(
    items: List<MockHistoryItem> = MockHistory,
    onOpen: (String) -> Unit = {},
    onBack: (() -> Unit)? = null,
) {
    val mesh = MeshTheme.colors
    var filter by remember { mutableStateOf(HistoryFilter.ALL) }
    val filtered = remember(items, filter) {
        when (filter) {
            HistoryFilter.ALL -> items
            HistoryFilter.IMAGE -> items.filter {
                it.kind is HistoryKindMock.Image ||
                    (it.kind is HistoryKindMock.File && classifyFileExt(it.kind.ext) == FileRenderCategory.IMAGE)
            }
            HistoryFilter.FILE -> items.filter { it.kind is HistoryKindMock.File }
            HistoryFilter.TEXT -> items.filter { it.kind is HistoryKindMock.Text }
        }
    }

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
                text = stringResource(R.string.history_title),
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 26.sp,
                    color = mesh.textPrimary,
                    letterSpacing = (-0.5).sp,
                ),
            )
            Spacer(Modifier.weight(1f))
            MeshChip(text = "${filtered.size}", tone = ChipTone.LIME, mono = true)
        }

        Spacer(Modifier.height(12.dp))

        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MeshChip(
                text = stringResource(R.string.history_filter_all),
                tone = if (filter == HistoryFilter.ALL) ChipTone.INK else ChipTone.OUTLINE,
                modifier = Modifier.clickable { filter = HistoryFilter.ALL },
            )
            MeshChip(
                text = stringResource(R.string.history_filter_image),
                tone = if (filter == HistoryFilter.IMAGE) ChipTone.INK else ChipTone.OUTLINE,
                modifier = Modifier.clickable { filter = HistoryFilter.IMAGE },
            )
            MeshChip(
                text = stringResource(R.string.history_filter_file),
                tone = if (filter == HistoryFilter.FILE) ChipTone.INK else ChipTone.OUTLINE,
                modifier = Modifier.clickable { filter = HistoryFilter.FILE },
            )
            MeshChip(
                text = stringResource(R.string.history_filter_text),
                tone = if (filter == HistoryFilter.TEXT) ChipTone.INK else ChipTone.OUTLINE,
                modifier = Modifier.clickable { filter = HistoryFilter.TEXT },
            )
        }

        AsciiDivider(label = stringResource(R.string.history_section_today, filtered.size))

        if (filtered.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .waterDroplet(corner = 18.dp)
                    .padding(horizontal = 18.dp, vertical = 22.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stringResource(R.string.history_empty_title),
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W500, fontSize = 13.5.sp, color = mesh.textTertiary),
                )
            }
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                filtered.forEach { item -> HistoryRow(item, onOpen) }
            }
        }

        Spacer(Modifier.height(80.dp))
    }
}

@Composable
private fun HistoryRow(item: MockHistoryItem, onOpen: (String) -> Unit = {}) {
    val mesh = MeshTheme.colors
    val context = LocalContext.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .waterDroplet(corner = 18.dp)
            .clickable {
                if (item.peerKey.isNotBlank()) {
                    onOpen(item.peerKey)
                } else if (item.kind is HistoryKindMock.File && item.kind.fileUri != null) {
                    openFileExternally(context, item.kind.fileUri, item.kind.ext)
                }
            }
            .padding(PaddingValues(horizontal = 14.dp, vertical = 12.dp)),
        verticalAlignment = Alignment.Top,
    ) {
        Column(modifier = Modifier.width(42.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            val arrowColor = if (item.dir == HistoryDir.OUTGOING) mesh.accent else mesh.online
            val arrow = if (item.dir == HistoryDir.OUTGOING) "↑" else "↓"
            Box(
                Modifier
                    .size(28.dp)
                    .clip(RoundedCornerShape(14.dp))
                    .background(arrowColor.copy(alpha = 0.16f)),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    arrow,
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W700,
                        fontSize = 13.sp,
                        color = arrowColor,
                    ),
                )
            }
            Spacer(Modifier.height(4.dp))
            Text(
                item.time,
                style = TextStyle(
                    fontFamily = GeistMono,
                    fontWeight = FontWeight.W500,
                    fontSize = 10.sp,
                    color = mesh.textTertiary,
                ),
            )
        }
        Spacer(Modifier.width(10.dp))
        Column(modifier = Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = item.peer,
                    style = TextStyle(
                        fontFamily = Geist,
                        fontWeight = FontWeight.W600,
                        fontSize = 13.5.sp,
                        color = mesh.textPrimary,
                    ),
                )
                Spacer(Modifier.width(6.dp))
                StatusBadge(item.status)
            }
            Spacer(Modifier.height(8.dp))
            when (val k = item.kind) {
                is HistoryKindMock.Text -> RichMarkdownView(
                    markdown = k.content,
                    textColor = mesh.textSecondary,
                    secondaryColor = mesh.textTertiary,
                )
                is HistoryKindMock.Image -> Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Photo(sizeDp = 64.dp, hueDeg = 198, corner = 12.dp)
                    Photo(sizeDp = 64.dp, hueDeg = 220, corner = 12.dp)
                }
                is HistoryKindMock.File -> RichFileBubbleContent(
                    fileName = k.name,
                    fileSize = k.size,
                    fileExt = k.ext,
                    fileUri = k.fileUri,
                    progress = k.progress,
                    isOutgoing = false,
                )
            }
        }
    }
}

@Composable
private fun StatusBadge(status: HistoryStatus) {
    val (label, tone) = when (status) {
        HistoryStatus.DONE -> "✓" to ChipTone.LIME
        HistoryStatus.TRANSFERRING -> "···" to ChipTone.FLAME
        HistoryStatus.QUEUED -> "·" to ChipTone.OUTLINE
        HistoryStatus.FAILED -> "×" to ChipTone.FLAME
    }
    MeshChip(text = label, tone = tone, mono = true)
}
