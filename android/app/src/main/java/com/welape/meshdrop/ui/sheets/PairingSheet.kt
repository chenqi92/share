package com.welape.meshdrop.ui.sheets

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.data.PairingDecision
import com.welape.meshdrop.data.PendingPairing
import com.welape.meshdrop.mock.MockPendingPairingItem
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.MeshAvatar
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.theme.AvatarPeach
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlin.math.max

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PairingSheet(
    pairing: PendingPairing? = null,
    useMockFallback: Boolean = true,
    onDecision: (PairingDecision) -> Unit = {},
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
        PairingSheetContent(
            pairing = pairing,
            useMockFallback = useMockFallback,
            onDecision = onDecision,
            onClose = onClose,
        )
    }
}

@Composable
fun PairingSheetContent(
    pairing: PendingPairing? = null,
    useMockFallback: Boolean = true,
    onDecision: (PairingDecision) -> Unit = {},
    onClose: () -> Unit = {},
) {
    val mesh = MeshTheme.colors
    val model = pairing?.toPairingSheetModel()
        ?: if (useMockFallback) MockPendingPairingItem.toPairingSheetModel() else null

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(PaddingValues(horizontal = 22.dp, vertical = 20.dp)),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        if (model == null) {
            Text(
                stringResource(R.string.pairing_empty),
                style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = mesh.textPrimary),
            )
            DropletActionBtn(
                label = stringResource(R.string.pairing_close),
                primary = false,
                onClick = onClose,
            )
            return@Column
        }

        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                stringResource(R.string.pairing_title),
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 22.sp,
                    color = mesh.textPrimary,
                    letterSpacing = (-0.4).sp,
                ),
            )
            Spacer(Modifier.weight(1f))
            MeshChip(text = model.receivedAt, tone = ChipTone.LIME, mono = true)
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 18.dp)
                .padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MeshAvatar(
                initials = model.peer.take(2).uppercase(),
                color = AvatarPeach,
                sizeDp = 44,
                ringColor = mesh.accent,
            )
            Spacer(Modifier.width(12.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = model.peer,
                    style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 16.sp, color = mesh.textPrimary),
                )
                Text(
                    text = model.deviceName,
                    style = TextStyle(fontFamily = GeistMono, fontSize = 11.sp, color = mesh.textSecondary),
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    text = model.fingerprintGroups.take(4).joinToString(" · "),
                    style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W600, fontSize = 11.sp, color = mesh.textTertiary, letterSpacing = 0.8.sp),
                )
            }
        }

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
            DropletActionBtn(
                label = stringResource(R.string.pairing_deny),
                primary = false,
                modifier = Modifier.weight(1f),
                onClick = {
                    onDecision(PairingDecision.REJECT)
                    onClose()
                },
            )
            DropletActionBtn(
                label = stringResource(R.string.pairing_trust),
                primary = true,
                modifier = Modifier.weight(1.6f),
                onClick = {
                    onDecision(PairingDecision.TRUST)
                    onClose()
                },
            )
        }
        Spacer(Modifier.height(12.dp))
    }
}

@Composable
internal fun DropletActionBtn(
    label: String,
    primary: Boolean,
    modifier: Modifier = Modifier,
    danger: Boolean = false,
    onClick: () -> Unit,
) {
    val mesh = MeshTheme.colors
    val shape = RoundedCornerShape(999.dp)
    Box(
        modifier = modifier
            .height(48.dp)
            .clip(shape)
            .let { base ->
                if (primary) {
                    base
                        .background(Brush.linearGradient(listOf(mesh.accent, mesh.limeDeep)))
                        .border(1.dp, Color.White.copy(alpha = 0.35f), shape)
                } else {
                    base
                        .background(mesh.card)
                        .border(1.dp, mesh.outline, shape)
                }
            }
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = TextStyle(
                fontFamily = Geist,
                fontWeight = FontWeight.W700,
                fontSize = 14.sp,
                color = when {
                    primary -> mesh.onAccent
                    danger -> mesh.danger
                    else -> mesh.textPrimary
                },
            ),
        )
    }
}

private data class PairingSheetModel(
    val peer: String,
    val deviceName: String,
    val fingerprintGroups: List<String>,
    val receivedAt: String,
)

private fun PendingPairing.toPairingSheetModel(): PairingSheetModel {
    val groups = peer.humanFingerprint.split(" ").filter { it.isNotBlank() }
    return PairingSheetModel(
        peer = peer.name.ifBlank { peer.id.take(8) },
        deviceName = peer.model ?: peer.os.raw,
        fingerprintGroups = groups,
        receivedAt = relativeAge(receivedAt),
    )
}

private fun com.welape.meshdrop.mock.MockPendingPairing.toPairingSheetModel(): PairingSheetModel =
    PairingSheetModel(
        peer = peer,
        deviceName = deviceName,
        fingerprintGroups = fingerprintGroups,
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
