package com.welape.meshdrop.ui.tabs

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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.data.HistoryItem
import com.welape.meshdrop.data.HistoryKind
import com.welape.meshdrop.data.TransferDirection
import com.welape.meshdrop.data.TransferMetrics
import com.welape.meshdrop.data.TransferStatus
import com.welape.meshdrop.mock.MockDownloadBars
import com.welape.meshdrop.mock.MockTransfer
import com.welape.meshdrop.mock.MockTransfers
import com.welape.meshdrop.mock.MockUploadBars
import com.welape.meshdrop.mock.TransferState
import com.welape.meshdrop.transport.ShareEngine
import com.welape.meshdrop.ui.components.AsciiDivider
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.components.MonoLabel
import com.welape.meshdrop.ui.components.SpeedChart
import com.welape.meshdrop.ui.components.TransferRow
import com.welape.meshdrop.ui.components.openFileExternally
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import java.util.Locale
import java.util.UUID
import kotlin.math.roundToInt

@Composable
fun TransferScreen(engine: ShareEngine? = null) {
    if (engine == null) {
        TransferScreenContent(
            transfers = MockTransfers,
            onCancel = {},
            onRetry = {},
            sessionTotalBytes = 0L,
            currentUploadBps = 0.0,
            currentDownloadBps = 0.0,
        )
        return
    }
    val history by engine.history.collectAsState()
    val metrics by engine.transferMetrics.collectAsState()
    val throughput by engine.sessionThroughput.collectAsState()
    val meLabel = stringResource(R.string.transfer_me)
    val canceledLabel = stringResource(R.string.transfer_canceled)
    val transfers = history.mapNotNull { it.toDisplayTransfer(metrics[it.id], meLabel, canceledLabel) }

    val sessionTotal = history.sumOf { (it.kind as? HistoryKind.File)?.size ?: 0L }
    val (up, down) = history.fold(0.0 to 0.0) { acc, h ->
        if (h.status is TransferStatus.Transferring) {
            val m = metrics[h.id]?.bytesPerSec ?: 0.0
            if (h.direction == TransferDirection.OUTGOING) acc.first + m to acc.second
            else acc.first to acc.second + m
        } else acc
    }

    TransferScreenContent(
        transfers = transfers,
        onCancel = { t ->
            runCatching { UUID.fromString(t.id) }.getOrNull()?.let { engine.cancelTransfer(it) }
        },
        onRetry = { t ->
            runCatching { UUID.fromString(t.id) }.getOrNull()?.let { engine.retryTransfer(it) }
        },
        sessionTotalBytes = sessionTotal,
        currentUploadBps = up,
        currentDownloadBps = down,
        upBars = throughput.up.map { it.roundToInt() },
        downBars = throughput.down.map { it.roundToInt() },
    )
}

@Composable
private fun TransferScreenContent(
    transfers: List<MockTransfer>,
    onCancel: (MockTransfer) -> Unit,
    onRetry: (MockTransfer) -> Unit,
    sessionTotalBytes: Long,
    currentUploadBps: Double,
    currentDownloadBps: Double,
    upBars: List<Int> = emptyList(),
    downBars: List<Int> = emptyList(),
) {
    val mesh = MeshTheme.colors
    val meLabel = stringResource(R.string.transfer_me)
    val inProgress = transfers.filter { it.state == TransferState.SENDING || it.state == TransferState.RECEIVING }
    val completed = transfers.filter { it.state == TransferState.DONE }
    val queued = transfers.filter { it.state == TransferState.QUEUED }
    val failed = transfers.filter { it.state == TransferState.FAILED && it.from == meLabel }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(PaddingValues(horizontal = 20.dp)),
    ) {
        Spacer(Modifier.height(16.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                text = stringResource(R.string.transfer_title),
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 26.sp,
                    color = mesh.textPrimary,
                    letterSpacing = (-0.5).sp,
                ),
            )
            Spacer(Modifier.weight(1f))
            MeshChip(
                text = "${transfers.size}",
                tone = if (inProgress.isNotEmpty()) ChipTone.LIME else ChipTone.MUTE,
                mono = true,
            )
        }

        Spacer(Modifier.height(14.dp))

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .waterDroplet(corner = 22.dp)
                .padding(PaddingValues(horizontal = 18.dp, vertical = 18.dp)),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                MonoLabel(stringResource(R.string.transfer_session_label))
                Spacer(Modifier.weight(1f))
                MeshChip(text = "LIVE", tone = ChipTone.LIME, mono = true)
            }

            Spacer(Modifier.height(8.dp))

            val (sessionNum, sessionUnit) = formatSessionTotal(sessionTotalBytes)
            Row(verticalAlignment = Alignment.Bottom) {
                Text(
                    text = sessionNum,
                    style = TextStyle(
                        fontFamily = SpaceGrotesk,
                        fontWeight = FontWeight.W700,
                        fontSize = 40.sp,
                        color = mesh.accent,
                        letterSpacing = (-1).sp,
                    ),
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = stringResource(R.string.transfer_session_transferred, sessionUnit),
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W500,
                        fontSize = 13.sp,
                        color = mesh.textTertiary,
                    ),
                    modifier = Modifier.padding(bottom = 6.dp),
                )
            }

            Spacer(Modifier.height(6.dp))

            SpeedChart(
                upBars = upBars.ifEmpty { MockUploadBars },
                downBars = downBars.ifEmpty { MockDownloadBars },
                height = 84.dp,
            )

            Spacer(Modifier.height(10.dp))

            Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                MetricStat(label = stringResource(R.string.transfer_metric_up), value = formatBps(currentUploadBps), color = mesh.accent)
                MetricStat(label = stringResource(R.string.transfer_metric_down), value = formatBps(currentDownloadBps), color = mesh.online)
                MetricStat(label = stringResource(R.string.transfer_metric_active), value = "${inProgress.size}", color = mesh.flame)
            }
        }

        if (inProgress.isNotEmpty()) {
            AsciiDivider(label = stringResource(R.string.transfer_section_in_progress, inProgress.size))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                inProgress.forEach { TransferRow(item = it, onCancel = { onCancel(it) }) }
            }
        }

        val context = LocalContext.current
        if (completed.isNotEmpty()) {
            AsciiDivider(label = stringResource(R.string.transfer_section_completed, completed.size))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                completed.forEach { item ->
                    val onOpen = item.savedFileUri?.let { uriStr ->
                        { openFileExternally(context, uriStr, item.ext) }
                    }
                    TransferRow(item = item, onOpen = onOpen)
                }
            }
        }

        if (queued.isNotEmpty()) {
            AsciiDivider(label = stringResource(R.string.transfer_section_queued, queued.size))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                queued.forEach { TransferRow(item = it) }
            }
        }

        if (failed.isNotEmpty()) {
            AsciiDivider(label = stringResource(R.string.transfer_section_failed, failed.size))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                failed.forEach { TransferRow(item = it, onRetry = { onRetry(it) }) }
            }
        }

        if (transfers.isEmpty()) {
            Spacer(Modifier.height(16.dp))
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .waterDroplet(corner = 18.dp)
                    .padding(horizontal = 18.dp, vertical = 22.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = stringResource(R.string.transfer_empty_title),
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W500, fontSize = 13.5.sp, color = mesh.textTertiary),
                )
            }
        }

        Spacer(Modifier.height(80.dp))
    }
}

private fun HistoryItem.toDisplayTransfer(
    metrics: TransferMetrics? = null,
    meLabel: String,
    canceledLabel: String,
): MockTransfer? {
    val file = kind as? HistoryKind.File ?: return null
    val sizeLabel = humanSize(file.size)
    val ext = file.name.substringAfterLast('.', "bin").lowercase()
    val (progress, state) = when (val s = status) {
        is TransferStatus.Transferring -> {
            val pct = if (s.bytesTotal > 0) ((s.bytesDone * 100) / s.bytesTotal).toInt() else 0
            pct to if (direction == TransferDirection.OUTGOING) TransferState.SENDING else TransferState.RECEIVING
        }
        TransferStatus.Completed -> 100 to TransferState.DONE
        is TransferStatus.Pending, TransferStatus.WaitingApproval -> 0 to TransferState.QUEUED
        is TransferStatus.Failed, TransferStatus.Canceled -> 0 to TransferState.FAILED
    }
    val peerLabel = peer.name.ifBlank { peer.model ?: peer.id.take(8) }
    val from = if (direction == TransferDirection.OUTGOING) meLabel else peerLabel
    val to = if (direction == TransferDirection.OUTGOING) peerLabel else meLabel
    val active = state == TransferState.SENDING || state == TransferState.RECEIVING
    val speed = if (active && metrics != null && metrics.bytesPerSec > 1.0) formatSpeed(metrics.bytesPerSec) else null
    val eta = if (active) metrics?.etaSeconds?.let(::formatEta) else null
    val savedUri = if (state == TransferState.DONE) file.uri?.toString() else null
    val failReason = when (val s = status) {
        is TransferStatus.Failed -> s.reason
        TransferStatus.Canceled -> canceledLabel
        else -> null
    }
    return MockTransfer(
        id = id.toString(),
        name = file.name,
        size = sizeLabel,
        ext = ext,
        from = from,
        to = to,
        progress = progress,
        state = state,
        speed = speed,
        eta = eta,
        savedFileUri = savedUri,
        failReason = failReason,
    )
}

private fun formatSpeed(bps: Double): String {
    if (bps < 1024) return String.format(Locale.US, "%.0f B/s", bps)
    if (bps < 1024 * 1024) return String.format(Locale.US, "%.1f KB/s", bps / 1024.0)
    return String.format(Locale.US, "%.1f MB/s", bps / 1024.0 / 1024.0)
}

private fun formatBps(bps: Double): String = if (bps > 1.0) formatSpeed(bps) else "—"

private fun formatSessionTotal(bytes: Long): Pair<String, String> {
    if (bytes <= 0) return "0" to "B"
    val kb = bytes / 1024.0
    if (kb < 1024) return String.format(Locale.US, "%.1f", kb) to "KB"
    val mb = kb / 1024.0
    if (mb < 1024) return String.format(Locale.US, "%.1f", mb) to "MB"
    val gb = mb / 1024.0
    return String.format(Locale.US, "%.2f", gb) to "GB"
}

private fun formatEta(secs: Double): String {
    if (!secs.isFinite() || secs < 0) return "—"
    if (secs < 1) return "<1s"
    if (secs >= 3600) return ">1h"
    val s = secs.toInt()
    return String.format(Locale.US, "%02d:%02d", s / 60, s % 60)
}

private fun humanSize(bytes: Long): String {
    if (bytes < 1024) return "$bytes B"
    val kb = bytes / 1024.0
    if (kb < 1024) return String.format(Locale.US, "%.1f KB", kb)
    val mb = kb / 1024.0
    if (mb < 1024) return String.format(Locale.US, "%.1f MB", mb)
    val gb = mb / 1024.0
    return String.format(Locale.US, "%.1f GB", gb)
}

@Composable
private fun MetricStat(label: String, value: String, color: Color) {
    val mesh = MeshTheme.colors
    Column {
        Text(
            label,
            style = TextStyle(
                fontFamily = GeistMono,
                fontWeight = FontWeight.W600,
                fontSize = 10.sp,
                color = mesh.textTertiary,
            ),
        )
        Spacer(Modifier.height(2.dp))
        Text(
            value,
            style = TextStyle(
                fontFamily = SpaceGrotesk,
                fontWeight = FontWeight.W700,
                fontSize = 18.sp,
                color = color,
                letterSpacing = (-0.3).sp,
            ),
        )
    }
}
