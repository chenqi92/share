package com.welape.meshdrop.ui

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.PendingShare
import com.welape.meshdrop.R
import com.welape.meshdrop.ShareApplication
import com.welape.meshdrop.transport.ShareEngine
import com.welape.meshdrop.ui.components.MeshAvatar
import com.welape.meshdrop.ui.components.OnlineDot
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet

@Composable
fun PendingShareOverlay(engine: ShareEngine) {
    val mesh = MeshTheme.colors
    val ctx = LocalContext.current
    val app = remember(ctx) { ctx.applicationContext as? ShareApplication } ?: return
    val pending by app.pendingShare.collectAsState()
    val devices by engine.devices.collectAsState()

    val current = pending ?: return

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0x99050B14))
            .clickable { app.consumePendingShare() },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .padding(24.dp)
                .fillMaxWidth()
                .waterDroplet(corner = 24.dp, elevated = true)
                .clickable(enabled = false) {}
                .padding(20.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = when (current) {
                        is PendingShare.Text -> stringResource(R.string.share_send_text_to)
                        is PendingShare.Files -> stringResource(R.string.share_send_files_to, current.uris.size)
                    },
                    style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 18.sp, color = mesh.textPrimary),
                )
                Text(
                    text = when (current) {
                        is PendingShare.Text -> current.content.take(140)
                        is PendingShare.Files -> current.uris.joinToString { it.lastPathSegment ?: "file" }
                    },
                    style = TextStyle(fontFamily = GeistMono, fontSize = 11.5.sp, color = mesh.textSecondary),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                LazyColumn(
                    contentPadding = PaddingValues(vertical = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    itemsIndexed(devices) { idx, device ->
                        val uiDev = device.toUiDevice(idx)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .waterDroplet(corner = 16.dp)
                                .clickable {
                                    val share = app.consumePendingShare() ?: return@clickable
                                    when (share) {
                                        is PendingShare.Text -> engine.sendText(device, share.content)
                                        is PendingShare.Files -> {
                                            share.uris.forEach { uri ->
                                                val (name, size) = queryUriMeta(ctx, uri)
                                                engine.sendFile(device, uri, name, size)
                                            }
                                        }
                                    }
                                }
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            MeshAvatar(initials = uiDev.initials, color = uiDev.color, sizeDp = 36)
                            Spacer(Modifier.width(12.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text(text = device.name, style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = mesh.textPrimary))
                                Text(text = uiDev.os, style = TextStyle(fontFamily = GeistMono, fontSize = 10.5.sp, color = mesh.textTertiary))
                            }
                            OnlineDot(sizeDp = 9)
                        }
                    }
                }
            }
        }
    }
}
