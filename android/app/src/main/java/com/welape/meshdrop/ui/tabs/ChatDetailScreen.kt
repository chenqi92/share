package com.welape.meshdrop.ui.tabs

import android.Manifest
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.widget.Toast
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.AttachFile
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.EmojiEmotions
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material.icons.outlined.Videocam
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.welape.meshdrop.R
import com.welape.meshdrop.mock.MockChatWithMengxi
import com.welape.meshdrop.mock.MockDevice
import com.welape.meshdrop.mock.MockDeviceById
import com.welape.meshdrop.mock.MockMessage
import com.welape.meshdrop.transport.ShareEngine
import com.welape.meshdrop.ui.components.ChipTone
import com.welape.meshdrop.ui.components.MeshAvatar
import com.welape.meshdrop.ui.components.MeshChip
import com.welape.meshdrop.ui.components.MeshIconBtn
import com.welape.meshdrop.ui.components.MsgBubble
import com.welape.meshdrop.ui.queryUriMeta
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.dropletCapsule
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File
import java.util.Locale
import java.util.UUID

private val QUICK_EMOJIS = listOf(
    "👍", "👏", "🙌", "❤️", "🔥", "🎉", "✨", "😂",
    "😊", "🤝", "👀", "🚀", "✅", "🙏", "💡", "📎",
    "⚡", "🎯", "🤔", "🥳", "💯", "🫡", "📄", "🔗",
)

@Composable
fun ChatDetailScreen(
    deviceId: String,
    onBack: (() -> Unit)?,
    showDropOverlay: Boolean = false,
    device: MockDevice? = null,
    messages: List<MockMessage>? = null,
    useMockFallback: Boolean = true,
    onSendText: (String) -> Unit = {},
    onAttachFile: () -> Unit = {},
    engine: ShareEngine? = null,
) {
    val mesh = MeshTheme.colors
    val context = LocalContext.current
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()

    val displayDevice = device ?: if (useMockFallback) MockDeviceById(deviceId) else null
    val displayMessages = messages ?: if (useMockFallback) MockChatWithMengxi else emptyList()
    var draft by remember(deviceId) { mutableStateOf("") }
    var showEmojiBar by remember(deviceId) { mutableStateOf(false) }
    var showAttachBar by remember(deviceId) { mutableStateOf(false) }

    // Voice recorder state
    var isRecording by remember(deviceId) { mutableStateOf(false) }
    var recordingStartMs by remember(deviceId) { mutableLongStateOf(0L) }
    var recordingElapsedMs by remember(deviceId) { mutableLongStateOf(0L) }
    val recorderRef = remember { mutableStateOf<MediaRecorder?>(null) }
    val recordFileRef = remember { mutableStateOf<File?>(null) }
    val pendingVideoFileRef = remember { mutableStateOf<File?>(null) }

    val onlinePeer = if (engine != null) {
        val liveDevices by engine.devices.collectAsState()
        liveDevices.firstOrNull { it.fingerprint == deviceId || it.id == deviceId }
    } else null

    DisposableEffect(deviceId) {
        onDispose {
            runCatching {
                recorderRef.value?.stop()
                recorderRef.value?.release()
            }
            recorderRef.value = null
            recordFileRef.value?.delete()
            recordFileRef.value = null
        }
    }

    LaunchedEffect(isRecording) {
        while (isRecording) {
            recordingElapsedMs = (System.currentTimeMillis() - recordingStartMs).coerceAtLeast(0L)
            delay(200L)
        }
    }

    fun beginMediaRecorder() {
        runCatching {
            recorderRef.value?.stop()
            recorderRef.value?.release()
        }
        val outFile = File(context.cacheDir, "voice_${System.currentTimeMillis()}.m4a")
        val rec = runCatching {
            val instance = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(context)
            } else {
                @Suppress("DEPRECATION")
                MediaRecorder()
            }
            instance.apply {
                setAudioSource(MediaRecorder.AudioSource.MIC)
                setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                setAudioEncodingBitRate(128_000)
                setAudioSamplingRate(44_100)
                setOutputFile(outFile.absolutePath)
                prepare()
                start()
            }
        }.getOrNull()

        if (rec != null) {
            recorderRef.value = rec
            recordFileRef.value = outFile
            recordingStartMs = System.currentTimeMillis()
            recordingElapsedMs = 0L
            showEmojiBar = false
            showAttachBar = false
            isRecording = true
        } else {
            outFile.delete()
        }
    }

    fun cancelVoiceRecording() {
        isRecording = false
        runCatching {
            recorderRef.value?.stop()
        }
        runCatching {
            recorderRef.value?.release()
        }
        recorderRef.value = null
        recordFileRef.value?.delete()
        recordFileRef.value = null
        recordingElapsedMs = 0L
    }

    fun sendVoiceRecording() {
        isRecording = false
        runCatching {
            recorderRef.value?.stop()
        }
        runCatching {
            recorderRef.value?.release()
        }
        recorderRef.value = null
        val file = recordFileRef.value
        recordFileRef.value = null
        recordingElapsedMs = 0L

        val peer = onlinePeer
        if (file != null && file.exists() && file.length() > 0L && engine != null && peer != null) {
            engine.sendFile(peer, Uri.fromFile(file), file.name, file.length())
        } else {
            file?.delete()
        }
    }

    // Guard ALL rememberLauncherForActivityResult calls so Paparazzi unit tests never throw IllegalStateException!
    val hasRegistry = LocalActivityResultRegistryOwner.current != null
    val multiFilePicker = if (hasRegistry) {
        rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
            val peer = onlinePeer
            if (engine != null && peer != null && uris.isNotEmpty()) {
                uris.forEach { uri ->
                    val (name, size) = queryUriMeta(context, uri)
                    engine.sendFile(peer, uri, name, size)
                }
            }
        }
    } else null

    val videoCaptureLauncher = if (hasRegistry) {
        rememberLauncherForActivityResult(ActivityResultContracts.CaptureVideo()) { ok ->
            val file = pendingVideoFileRef.value
            pendingVideoFileRef.value = null
            val peer = onlinePeer
            if (ok && file != null && file.exists() && file.length() > 0L && engine != null && peer != null) {
                engine.sendFile(peer, Uri.fromFile(file), file.name, file.length())
            } else {
                file?.delete()
            }
        }
    } else null

    val audioPermissionLauncher = if (hasRegistry) {
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) {
                beginMediaRecorder()
            } else {
                Toast.makeText(context, context.getString(R.string.chat_voice_perm_denied), Toast.LENGTH_SHORT).show()
            }
        }
    } else null

    fun handleMicTap() {
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            beginMediaRecorder()
        } else {
            audioPermissionLauncher?.launch(Manifest.permission.RECORD_AUDIO)
        }
    }

    fun sendDraft() {
        val text = draft.trim()
        if (text.isEmpty()) return
        onSendText(text)
        draft = ""
        showEmojiBar = false
    }

    fun handleAttachTap() {
        if (engine != null && onlinePeer != null && multiFilePicker != null) {
            showEmojiBar = false
            showAttachBar = !showAttachBar
        } else {
            onAttachFile()
        }
    }

    fun handleRecordVideoTap() {
        showAttachBar = false
        val launcher = videoCaptureLauncher ?: return
        val out = File(context.cacheDir, "video_${System.currentTimeMillis()}.mp4")
        val uri = runCatching {
            FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", out)
        }.getOrNull() ?: return
        pendingVideoFileRef.value = out
        runCatching { launcher.launch(uri) }.onFailure {
            pendingVideoFileRef.value = null
            out.delete()
        }
    }

    fun handlePasteAndSend() {
        showAttachBar = false
        scope.launch {
            val clipData = clipboard.getClipEntry()?.clipData ?: return@launch
            if (clipData.itemCount <= 0) return@launch
            val item = clipData.getItemAt(0)
            val uri = item.uri
            if (uri != null && engine != null && onlinePeer != null) {
                val (name, size) = queryUriMeta(context, uri)
                engine.sendFile(onlinePeer, uri, name, size)
                return@launch
            }
            val pasted = item.text?.toString()?.trim()
            if (!pasted.isNullOrEmpty()) {
                onSendText(pasted)
            }
        }
    }

    if (displayDevice == null) return

    Column(modifier = Modifier.fillMaxSize()) {
        // Frosted Glacier Top Bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp)
                .waterDroplet(corner = 20.dp)
                .padding(PaddingValues(horizontal = 14.dp, vertical = 10.dp)),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (onBack != null) {
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.ArrowBack,
                    contentDescription = stringResource(R.string.common_back),
                    bordered = true,
                    sizeDp = 34.dp,
                    onClick = onBack,
                )
            }
            MeshAvatar(initials = displayDevice.initials, color = displayDevice.color, sizeDp = 36)
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    displayDevice.who,
                    style = TextStyle(
                        fontFamily = SpaceGrotesk,
                        fontWeight = FontWeight.W700,
                        fontSize = 16.sp,
                        color = mesh.textPrimary,
                    ),
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Box(
                        Modifier
                            .size(6.dp)
                            .clip(RoundedCornerShape(3.dp))
                            .background(if (displayDevice.online) mesh.online else mesh.textTertiary),
                    )
                    Text(
                        text = listOfNotNull(
                            displayDevice.os.takeIf { it.isNotBlank() },
                            displayDevice.ip.takeIf { it.isNotBlank() && it != "—" },
                        ).joinToString(" · "),
                        style = TextStyle(
                            fontFamily = GeistMono,
                            fontWeight = FontWeight.W500,
                            fontSize = 10.sp,
                            color = mesh.textTertiary,
                        ),
                    )
                }
            }
            if (displayDevice.isVpn) {
                MeshChip(text = stringResource(R.string.vpn_badge), tone = ChipTone.FLAME, mono = true)
            }
            if (engine == null) {
                MeshChip(text = "LAN", tone = ChipTone.LIME, mono = true)
            } else {
                val trusted by engine.trusted.collectAsState()
                val pending by engine.pairingTargets.collectAsState()
                if (trusted.any { it.fingerprint == deviceId }) {
                    MeshChip(text = stringResource(R.string.pairing_paired), tone = ChipTone.LIME)
                } else if (onlinePeer != null) {
                    TextButton(onClick = { engine.requestPairing(onlinePeer) }, enabled = deviceId !in pending) {
                        Text(stringResource(if (deviceId in pending) R.string.pairing_waiting else R.string.pairing_request))
                    }
                }
            }
        }

        Box(modifier = Modifier.weight(1f)) {
            LazyColumn(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 16.dp),
                contentPadding = PaddingValues(top = 6.dp, bottom = 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                items(displayMessages, key = { it.id }) { msg ->
                    val uuid = remember(msg.id) { runCatching { UUID.fromString(msg.id) }.getOrNull() }
                    MsgBubble(
                        msg = msg,
                        onCancel = if (engine != null && uuid != null) ({ engine.cancelTransfer(uuid) }) else null,
                        onRetry = if (engine != null && uuid != null) ({ engine.retryTransfer(uuid) }) else null,
                        onDelete = if (engine != null && uuid != null) ({ engine.removeHistoryItem(uuid) }) else null,
                    )
                }
            }
            if (showDropOverlay) DropOverlay(peerName = displayDevice.who)
        }

        // Quick Media / Video Attachment Popover Strip
        AnimatedVisibility(visible = showAttachBar && !isRecording) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp)
                    .waterDroplet(corner = 18.dp, elevated = true)
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                ComposerMediaPill(
                    icon = Icons.Outlined.Image,
                    label = stringResource(R.string.chat_media_photo),
                    onClick = {
                        showAttachBar = false
                        multiFilePicker?.launch(arrayOf("image/*"))
                    },
                )
                ComposerMediaPill(
                    icon = Icons.Outlined.VideoLibrary,
                    label = stringResource(R.string.chat_media_video),
                    onClick = {
                        showAttachBar = false
                        multiFilePicker?.launch(arrayOf("video/*"))
                    },
                )
                ComposerMediaPill(
                    icon = Icons.Outlined.Videocam,
                    label = stringResource(R.string.chat_media_record_video),
                    onClick = ::handleRecordVideoTap,
                )
                ComposerMediaPill(
                    icon = Icons.Outlined.AttachFile,
                    label = stringResource(R.string.chat_media_file),
                    onClick = {
                        showAttachBar = false
                        multiFilePicker?.launch(arrayOf("*/*"))
                    },
                )
                ComposerMediaPill(
                    icon = Icons.Outlined.ContentPaste,
                    label = stringResource(R.string.chat_media_paste),
                    onClick = ::handlePasteAndSend,
                )
            }
        }

        // 1-Tap Emoji Picker Popover Bar
        AnimatedVisibility(visible = showEmojiBar && !isRecording) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp)
                    .waterDroplet(corner = 18.dp, elevated = true)
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 10.dp, vertical = 7.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                QUICK_EMOJIS.forEach { emoji ->
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(CircleShape)
                            .clickable { draft += emoji },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(text = emoji, fontSize = 19.sp)
                    }
                }
            }
        }

        // Liquid Glass Capsule Composer (with active Voice Recording mode)
        if (isRecording) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 10.dp)
                    .dropletCapsule(active = true)
                    .padding(PaddingValues(horizontal = 10.dp, vertical = 6.dp)),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                MeshIconBtn(
                    icon = Icons.Outlined.Close,
                    contentDescription = stringResource(R.string.chat_voice_cancel),
                    bordered = true,
                    tint = mesh.danger,
                    sizeDp = 36.dp,
                    onClick = ::cancelVoiceRecording,
                )
                Box(
                    modifier = Modifier
                        .size(9.dp)
                        .clip(CircleShape)
                        .background(mesh.danger),
                )
                Text(
                    text = "${stringResource(R.string.chat_voice_recording)} · ${formatVoiceTimer(recordingElapsedMs)}",
                    style = TextStyle(
                        fontFamily = GeistMono,
                        fontWeight = FontWeight.W700,
                        fontSize = 13.sp,
                        color = mesh.textPrimary,
                    ),
                    modifier = Modifier.weight(1f),
                )
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.Send,
                    contentDescription = stringResource(R.string.chat_voice_send),
                    accent = true,
                    sizeDp = 38.dp,
                    onClick = ::sendVoiceRecording,
                )
            }
        } else {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 10.dp)
                    .dropletCapsule()
                    .padding(PaddingValues(horizontal = 8.dp, vertical = 6.dp)),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                MeshIconBtn(
                    icon = Icons.Outlined.Add,
                    contentDescription = stringResource(R.string.common_attach),
                    bordered = true,
                    sizeDp = 36.dp,
                    onClick = ::handleAttachTap,
                )
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(38.dp)
                        .padding(horizontal = 4.dp),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    BasicTextField(
                        value = draft,
                        onValueChange = { draft = it },
                        maxLines = 4,
                        textStyle = TextStyle(
                            fontFamily = Geist,
                            fontWeight = FontWeight.W400,
                            fontSize = 14.sp,
                            color = mesh.textPrimary,
                        ),
                        cursorBrush = SolidColor(mesh.accent),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
                        keyboardActions = KeyboardActions(onSend = { sendDraft() }),
                        modifier = Modifier.fillMaxWidth(),
                        decorationBox = { innerTextField ->
                            if (draft.isBlank()) {
                                Text(
                                    text = stringResource(R.string.chat_composer_placeholder, displayDevice.who),
                                    maxLines = 1,
                                    style = TextStyle(
                                        fontFamily = Geist,
                                        fontWeight = FontWeight.W400,
                                        fontSize = 13.5.sp,
                                        color = mesh.textTertiary,
                                    ),
                                )
                            }
                            innerTextField()
                        },
                    )
                }
                MeshIconBtn(
                    icon = Icons.Outlined.EmojiEmotions,
                    contentDescription = stringResource(R.string.chat_emoji_cd),
                    bordered = showEmojiBar,
                    tint = if (showEmojiBar) mesh.accent else mesh.textSecondary,
                    sizeDp = 34.dp,
                    onClick = {
                        showAttachBar = false
                        showEmojiBar = !showEmojiBar
                    },
                )
                MeshIconBtn(
                    icon = Icons.Outlined.Mic,
                    contentDescription = stringResource(R.string.chat_voice_record_cd),
                    bordered = true,
                    sizeDp = 34.dp,
                    onClick = ::handleMicTap,
                )
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.Send,
                    contentDescription = stringResource(R.string.common_send),
                    accent = true,
                    sizeDp = 36.dp,
                    onClick = { sendDraft() },
                )
            }
        }
    }
}

private fun formatVoiceTimer(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    return String.format(Locale.US, "%02d:%02d", totalSec / 60L, totalSec % 60L)
}

@Composable
private fun ComposerMediaPill(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
) {
    val mesh = MeshTheme.colors
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(999.dp))
            .background(mesh.surface)
            .border(1.dp, mesh.outline, RoundedCornerShape(999.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 11.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Icon(imageVector = icon, contentDescription = label, tint = mesh.accent, modifier = Modifier.size(15.dp))
        Text(
            text = label,
            style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 12.sp, color = mesh.textPrimary),
        )
    }
}

@Composable
private fun DropOverlay(peerName: String) {
    val mesh = MeshTheme.colors
    Box(
        Modifier
            .fillMaxSize()
            .padding(20.dp)
            .waterDroplet(corner = 24.dp, selected = true, elevated = true)
            .border(width = 1.5.dp, color = mesh.accent, shape = RoundedCornerShape(24.dp)),
        contentAlignment = Alignment.Center,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = "→ $peerName",
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 26.sp,
                    color = mesh.accent,
                    letterSpacing = (-0.4).sp,
                ),
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = stringResource(R.string.chat_drop_summary),
                style = TextStyle(
                    fontFamily = Geist,
                    fontWeight = FontWeight.W500,
                    fontSize = 14.sp,
                    color = mesh.textSecondary,
                ),
            )
        }
    }
}
