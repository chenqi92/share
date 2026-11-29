package com.welape.meshdrop.ui.components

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
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.automirrored.outlined.OpenInNew
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.ExpandLess
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.MockMessage
import com.welape.meshdrop.mock.MsgKind
import com.welape.meshdrop.mock.MsgSide
import com.welape.meshdrop.mock.MsgState
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import kotlinx.coroutines.launch

@Composable
fun MsgBubble(
    msg: MockMessage,
    modifier: Modifier = Modifier,
    onCancel: (() -> Unit)? = null,
    onRetry: (() -> Unit)? = null,
    onDelete: (() -> Unit)? = null,
) {
    val mesh = MeshTheme.colors
    val context = LocalContext.current
    val clipboard = LocalClipboard.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()
    val isOut = msg.side == MsgSide.OUT

    val rawText = msg.text.orEmpty()
    val isRichFrostedCard = remember(msg.kind, rawText) {
        msg.kind == MsgKind.TEXT && shouldRenderAsRichCard(rawText)
    }
    val isIntrinsicallyLong = remember(msg.kind, rawText) {
        msg.kind == MsgKind.TEXT && isLongMessageText(rawText)
    }

    var expanded by remember(msg.id) { mutableStateOf(false) }
    var showReaderDialog by remember(msg.id) { mutableStateOf(false) }
    var measuredContentHeightPx by remember(msg.id) { mutableIntStateOf(0) }

    val collapseCapPx = with(density) { 210.dp.roundToPx() }
    val needsCollapse = isRichFrostedCard && (isIntrinsicallyLong || measuredContentHeightPx > collapseCapPx)

    val fg = when {
        isRichFrostedCard -> mesh.textPrimary
        isOut -> mesh.outgoingText
        else -> mesh.incomingText
    }
    val secondaryFg = when {
        isRichFrostedCard -> mesh.textSecondary
        isOut -> mesh.outgoingText.copy(alpha = 0.8f)
        else -> mesh.textSecondary
    }

    val shape = if (isOut) {
        RoundedCornerShape(topStart = 20.dp, topEnd = 6.dp, bottomEnd = 20.dp, bottomStart = 20.dp)
    } else {
        RoundedCornerShape(topStart = 6.dp, topEnd = 20.dp, bottomEnd = 20.dp, bottomStart = 20.dp)
    }

    val contentPad = when (msg.kind) {
        MsgKind.TEXT -> PaddingValues(horizontal = 14.dp, vertical = 10.dp)
        MsgKind.FILE -> PaddingValues(horizontal = 12.dp, vertical = 11.dp)
        MsgKind.IMAGE -> PaddingValues(horizontal = 6.dp, vertical = 6.dp)
    }

    val frostedBg = if (mesh.isDark) Color(0xEB111E32) else Color(0xF5FFFFFF)
    val frostedBorder = if (isOut) mesh.accent.copy(alpha = 0.45f) else mesh.outline

    val bubbleModifier = when {
        isRichFrostedCard -> Modifier
            .widthIn(max = 332.dp)
            .clip(shape)
            .background(frostedBg)
            .border(1.dp, frostedBorder, shape)
            .padding(contentPad)
        isOut -> Modifier
            .widthIn(max = 296.dp)
            .clip(shape)
            .background(
                Brush.linearGradient(
                    listOf(mesh.outgoingBubble, Color(0xFF0369A1)),
                ),
            )
            .border(1.dp, Color.White.copy(alpha = 0.28f), shape)
            .padding(contentPad)
        else -> Modifier
            .widthIn(max = 296.dp)
            .clip(shape)
            .background(mesh.incomingBubble)
            .border(1.dp, mesh.outline, shape)
            .padding(contentPad)
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = if (isOut) Alignment.End else Alignment.Start,
    ) {
        Box(modifier = bubbleModifier) {
            when (msg.kind) {
                MsgKind.TEXT -> {
                    Column {
                        Box(
                            modifier = if (needsCollapse && !expanded) {
                                Modifier.heightIn(max = 210.dp).clipToBounds()
                            } else {
                                Modifier
                            },
                        ) {
                            Box(
                                modifier = Modifier.onSizeChanged { size ->
                                    if (!expanded || size.height > measuredContentHeightPx) {
                                        measuredContentHeightPx = size.height
                                    }
                                },
                            ) {
                                SelectionContainer {
                                    RichMarkdownView(
                                        markdown = rawText,
                                        textColor = fg,
                                        secondaryColor = secondaryFg,
                                    )
                                }
                            }
                            if (needsCollapse && !expanded) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.BottomCenter)
                                        .fillMaxWidth()
                                        .height(52.dp)
                                        .background(
                                            Brush.verticalGradient(
                                                listOf(Color.Transparent, frostedBg),
                                            ),
                                        ),
                                )
                            }
                        }

                        if (isRichFrostedCard) {
                            Spacer(Modifier.height(8.dp))
                            HorizontalDivider(thickness = 0.7.dp, color = mesh.divider)
                            Spacer(Modifier.height(6.dp))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                if (needsCollapse) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(8.dp))
                                            .clickable { expanded = !expanded }
                                            .padding(horizontal = 4.dp, vertical = 2.dp),
                                    ) {
                                        Icon(
                                            imageVector = if (expanded) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore,
                                            contentDescription = null,
                                            tint = mesh.accent,
                                            modifier = Modifier.size(15.dp),
                                        )
                                        Spacer(Modifier.width(3.dp))
                                        Text(
                                            text = stringResource(if (expanded) R.string.chat_msg_collapse else R.string.chat_msg_expand),
                                            style = TextStyle(
                                                fontFamily = Geist,
                                                fontWeight = FontWeight.W600,
                                                fontSize = 11.5.sp,
                                                color = mesh.accent,
                                            ),
                                        )
                                    }
                                } else {
                                    Spacer(Modifier.width(2.dp))
                                }

                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(8.dp))
                                        .clickable { showReaderDialog = true }
                                        .padding(horizontal = 4.dp, vertical = 2.dp),
                                ) {
                                    Icon(
                                        imageVector = Icons.AutoMirrored.Outlined.MenuBook,
                                        contentDescription = null,
                                        tint = mesh.textSecondary,
                                        modifier = Modifier.size(13.5.dp),
                                    )
                                    Spacer(Modifier.width(4.dp))
                                    Text(
                                        text = stringResource(R.string.chat_msg_reader_view),
                                        style = TextStyle(
                                            fontFamily = Geist,
                                            fontWeight = FontWeight.W600,
                                            fontSize = 11.5.sp,
                                            color = mesh.textSecondary,
                                        ),
                                    )
                                }
                            }
                        }
                    }
                }
                MsgKind.FILE -> {
                    RichFileBubbleContent(
                        fileName = msg.fileName ?: "",
                        fileSize = msg.fileSize ?: "",
                        fileExt = msg.fileExt ?: "bin",
                        fileUri = msg.fileUri,
                        progress = msg.progress,
                        isOutgoing = isOut,
                    )
                }
                MsgKind.IMAGE -> {
                    Photo(sizeDp = 220.dp, hueDeg = 198, corner = 14.dp)
                }
            }
        }

        // Compact metadata + 1-tap quick actions
        Row(
            modifier = Modifier.padding(top = 4.dp, start = 4.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = msg.time,
                style = TextStyle(
                    fontFamily = GeistMono,
                    fontWeight = FontWeight.W500,
                    fontSize = 10.sp,
                    color = mesh.textTertiary,
                ),
            )
            if (isOut) {
                val (label, color) = when (msg.state) {
                    MsgState.DELIVERED -> stringResource(R.string.chat_msg_delivered) to mesh.online
                    MsgState.SENT -> stringResource(R.string.chat_msg_sent) to mesh.accent
                    MsgState.FAILED -> stringResource(R.string.chat_msg_failed) to mesh.danger
                }
                Text(
                    text = label,
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W500,
                        fontSize = 10.sp,
                        color = color,
                    ),
                )
            }

            if (msg.kind == MsgKind.TEXT && !msg.text.isNullOrEmpty()) {
                BubbleMiniAction(
                    icon = Icons.Outlined.ContentCopy,
                    contentDescription = stringResource(R.string.common_copy),
                    onClick = {
                        scope.launch {
                            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("meshdrop", msg.text)))
                        }
                    },
                )
            }
            if (msg.kind == MsgKind.FILE && msg.fileUri != null && msg.progress == null) {
                BubbleMiniAction(
                    icon = Icons.AutoMirrored.Outlined.OpenInNew,
                    contentDescription = stringResource(R.string.common_open),
                    onClick = { openFileExternally(context, msg.fileUri, msg.fileExt ?: "bin") },
                )
                BubbleMiniAction(
                    icon = Icons.Outlined.Share,
                    contentDescription = stringResource(R.string.common_send),
                    onClick = { shareFileExternally(context, msg.fileUri, msg.fileExt ?: "bin", msg.fileName ?: "file") },
                )
            }
            if (msg.progress != null && onCancel != null) {
                BubbleMiniAction(
                    icon = Icons.Outlined.Close,
                    contentDescription = stringResource(R.string.transfer_cancel_cd),
                    tint = mesh.danger,
                    onClick = onCancel,
                )
            }
            if (msg.state == MsgState.FAILED && isOut && onRetry != null) {
                BubbleMiniAction(
                    icon = Icons.Outlined.Refresh,
                    contentDescription = stringResource(R.string.common_retry),
                    tint = mesh.accent,
                    onClick = onRetry,
                )
            }
            if (onDelete != null && msg.progress == null) {
                BubbleMiniAction(
                    icon = Icons.Outlined.DeleteOutline,
                    contentDescription = stringResource(R.string.common_close),
                    onClick = onDelete,
                )
            }
        }
    }

    if (showReaderDialog && msg.kind == MsgKind.TEXT) {
        MarkdownReaderDialog(
            title = stringResource(R.string.chat_msg_reader_view),
            markdown = rawText,
            onDismiss = { showReaderDialog = false },
        )
    }
}

@Composable
private fun BubbleMiniAction(
    icon: ImageVector,
    contentDescription: String?,
    tint: Color = MeshTheme.colors.textTertiary,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .size(20.dp)
            .clip(RoundedCornerShape(6.dp))
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = tint,
            modifier = Modifier.size(13.dp),
        )
    }
}
