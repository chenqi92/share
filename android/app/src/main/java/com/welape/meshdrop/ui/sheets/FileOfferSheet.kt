package com.welape.meshdrop.ui.sheets

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.data.PendingFileOffer
import com.welape.meshdrop.mock.MockPendingOfferItem
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.FileGlyph
import com.welape.meshdrop.ui.components.MeshAvatar
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.theme.AvatarLilac
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlin.math.max

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FileOfferSheet(
    offer: PendingFileOffer? = null,
    pendingCount: Int = 1,
    useMockFallback: Boolean = true,
    onRespond: (Boolean) -> Unit = {},
    onClose: () -> Unit,
) {
    val mesh = MeshTheme.colors
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(
        onDismissRequest = onClose,
        sheetState = sheetState,
        containerColor = if (mesh.isDark) Color(0xFF0E1829) else Color(0xFFF6FAFF),
        contentColor = mesh.textPrimary,
    ) {
        FileOfferSheetContent(
            offer = offer,
            pendingCount = pendingCount,
            useMockFallback = useMockFallback,
            onRespond = onRespond,
            onClose = onClose,
        )
    }
}

@Composable
fun FileOfferSheetContent(
    offer: PendingFileOffer? = null,
    pendingCount: Int = 1,
    useMockFallback: Boolean = true,
    onRespond: (Boolean) -> Unit = {},
    onClose: () -> Unit = {},
) {
    val mesh = MeshTheme.colors
    val model = offer?.toFileOfferSheetModel()
        ?: if (useMockFallback) MockPendingOfferItem.toFileOfferSheetModel() else null

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(PaddingValues(horizontal = 22.dp, vertical = 20.dp)),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        if (model == null) {
            Text(
                stringResource(R.string.offer_empty),
                style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = mesh.textPrimary),
            )
            DropletActionBtn(
                label = stringResource(R.string.offer_close),
                primary = false,
                onClick = onClose,
            )
            return@Column
        }

        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                stringResource(R.string.offer_title),
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 22.sp,
                    color = mesh.textPrimary,
                    letterSpacing = (-0.4).sp,
                ),
            )
            Spacer(Modifier.weight(1f))
            MeshChip(
                text = if (pendingCount > 1) "$pendingCount · ${model.receivedAt}" else model.receivedAt,
                tone = ChipTone.LIME,
                mono = true,
            )
        }

        Column(
            Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 18.dp)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                MeshAvatar(initials = model.initials, color = AvatarLilac, sizeDp = 38)
                Spacer(Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        model.peer,
                        style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 15.sp, color = mesh.textPrimary),
                    )
                    Text(
                        model.deviceName,
                        style = TextStyle(fontFamily = GeistMono, fontSize = 10.5.sp, color = mesh.textTertiary),
                    )
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                FileGlyph(ext = model.fileExt, sizeDp = 42.dp)
                Spacer(Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        model.fileName,
                        style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = mesh.textPrimary),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        model.fileSize,
                        style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W500, fontSize = 11.5.sp, color = mesh.textSecondary),
                    )
                }
            }
        }

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
            DropletActionBtn(
                label = stringResource(R.string.offer_deny),
                primary = false,
                danger = true,
                modifier = Modifier.weight(1f),
                onClick = {
                    onRespond(false)
                    onClose()
                },
            )
            DropletActionBtn(
                label = stringResource(R.string.offer_accept),
                primary = true,
                modifier = Modifier.weight(1.6f),
                onClick = {
                    onRespond(true)
                    onClose()
                },
            )
        }
        Spacer(Modifier.height(12.dp))
    }
}

private data class FileOfferSheetModel(
    val peer: String,
    val deviceName: String,
    val fileName: String,
    val fileSize: String,
    val fileExt: String,
    val initials: String,
    val receivedAt: String,
)

private fun PendingFileOffer.toFileOfferSheetModel(): FileOfferSheetModel {
    val peerName = peer.name.ifBlank { peer.id.take(8) }
    return FileOfferSheetModel(
        peer = peerName,
        deviceName = peer.model ?: peer.os.raw,
        fileName = fileName,
        fileSize = formattedSize,
        fileExt = fileName.substringAfterLast('.', "bin").lowercase(),
        initials = peerName.take(2).uppercase(),
        receivedAt = relativeAge(receivedAt),
    )
}

private fun com.welape.meshdrop.mock.MockPendingOffer.toFileOfferSheetModel(): FileOfferSheetModel =
    FileOfferSheetModel(
        peer = peer,
        deviceName = deviceName,
        fileName = fileName,
        fileSize = fileSize,
        fileExt = fileName.substringAfterLast('.', "bin").lowercase(),
        initials = peer.take(2).uppercase(),
        receivedAt = receivedAt,
    )

private fun relativeAge(ts: Long): String {
    val seconds = max(0L, (System.currentTimeMillis() - ts) / 1000)
    return when {
        seconds < 60 -> "${seconds}s"
        seconds < 3600 -> "${seconds / 60}m"
        else -> "${seconds / 3600}h"
    }
}
