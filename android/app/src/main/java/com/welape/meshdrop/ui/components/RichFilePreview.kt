package com.welape.meshdrop.ui.components

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.webkit.MimeTypeMap
import android.widget.MediaController
import android.widget.VideoView
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.NavigateBefore
import androidx.compose.material.icons.automirrored.outlined.NavigateNext
import androidx.compose.material.icons.automirrored.outlined.OpenInNew
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Fullscreen
import androidx.compose.material.icons.outlined.Pause
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.FileProvider
import com.welape.meshdrop.R
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale

enum class FileRenderCategory {
    IMAGE, VIDEO, AUDIO, PDF, MARKDOWN, CODE_TEXT, OTHER
}

fun classifyFileExt(ext: String): FileRenderCategory = when (ext.lowercase(Locale.US)) {
    "png", "jpg", "jpeg", "webp", "gif", "bmp", "heic", "heif" -> FileRenderCategory.IMAGE
    "mp4", "mov", "m4v", "webm", "mkv", "3gp" -> FileRenderCategory.VIDEO
    "mp3", "m4a", "wav", "ogg", "flac", "aac", "opus" -> FileRenderCategory.AUDIO
    "pdf" -> FileRenderCategory.PDF
    "md", "markdown" -> FileRenderCategory.MARKDOWN
    "txt", "json", "csv", "yaml", "yml", "xml", "log", "kt", "kts", "java",
    "swift", "rs", "ts", "tsx", "js", "jsx", "py", "sh", "toml", "ini", "html", "css", "sql", "c", "cpp", "h", "go" -> FileRenderCategory.CODE_TEXT
    else -> FileRenderCategory.OTHER
}

fun resolveShareableUri(context: Context, rawUriStr: String): Uri? {
    val raw = runCatching { Uri.parse(rawUriStr) }.getOrNull() ?: return null
    if (raw.scheme == "content") return raw
    val path = raw.path ?: return null
    val file = File(path)
    if (!file.exists()) return null
    val authority = "${context.packageName}.fileprovider"
    return runCatching { FileProvider.getUriForFile(context, authority, file) }.getOrElse { raw }
}

fun guessMimeFromExt(ext: String): String {
    val clean = ext.lowercase(Locale.US)
    return MimeTypeMap.getSingleton().getMimeTypeFromExtension(clean) ?: when (clean) {
        "md", "markdown" -> "text/markdown"
        "json" -> "application/json"
        "kt", "kts", "swift", "rs", "ts", "tsx", "py", "sh", "yaml", "yml", "toml", "log" -> "text/plain"
        else -> "*/*"
    }
}

fun openFileExternally(context: Context, uriStr: String, ext: String) {
    val shareUri = resolveShareableUri(context, uriStr) ?: return
    val intent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(shareUri, guessMimeFromExt(ext))
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    runCatching { context.startActivity(intent) }
}

fun shareFileExternally(context: Context, uriStr: String, ext: String, title: String) {
    val shareUri = resolveShareableUri(context, uriStr) ?: return
    val send = Intent(Intent.ACTION_SEND).apply {
        type = guessMimeFromExt(ext)
        putExtra(Intent.EXTRA_STREAM, shareUri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    val chooser = Intent.createChooser(send, title).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    runCatching { context.startActivity(chooser) }
}

@Composable
fun RichFileBubbleContent(
    fileName: String,
    fileSize: String,
    fileExt: String,
    fileUri: String?,
    progress: Int?,
    isOutgoing: Boolean,
) {
    val mesh = MeshTheme.colors
    val context = LocalContext.current
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    val category = remember(fileExt) { classifyFileExt(fileExt) }

    val primaryFg = if (isOutgoing) mesh.outgoingText else mesh.incomingText
    val secondaryFg = if (isOutgoing) mesh.outgoingText.copy(alpha = 0.78f) else mesh.textSecondary

    var showImageModal by remember { mutableStateOf(false) }
    var showVideoModal by remember { mutableStateOf(false) }
    var showPdfModal by remember { mutableStateOf(false) }
    var showTextModal by remember { mutableStateOf(false) }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        when {
            progress != null -> {
                FileChip(
                    name = fileName,
                    size = "$fileSize · $progress%",
                    ext = fileExt,
                    progress = progress,
                    onSurface = primaryFg,
                    onSurfaceSecondary = secondaryFg,
                )
            }
            category == FileRenderCategory.IMAGE && fileUri != null -> {
                val bitmap by produceState<Bitmap?>(initialValue = null, fileUri) {
                    value = loadScaledBitmap(context, fileUri, 900)
                }
                if (bitmap != null) {
                    Image(
                        bitmap = bitmap!!.asImageBitmap(),
                        contentDescription = fileName,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 120.dp, max = 220.dp)
                            .clip(RoundedCornerShape(14.dp))
                            .clickable { showImageModal = true },
                    )
                } else {
                    Photo(
                        sizeDp = 200.dp,
                        hueDeg = 198,
                        corner = 14.dp,
                        modifier = Modifier.clickable { openFileExternally(context, fileUri, fileExt) },
                    )
                }
                CompactFileMetaRow(fileName, fileSize, primaryFg, secondaryFg)
            }
            category == FileRenderCategory.VIDEO && fileUri != null -> {
                val videoMeta by produceState<VideoThumbMeta?>(initialValue = null, fileUri) {
                    value = loadVideoThumb(context, fileUri)
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(168.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(Color(0xFF07111F))
                        .clickable { showVideoModal = true },
                    contentAlignment = Alignment.Center,
                ) {
                    if (videoMeta?.bitmap != null) {
                        Image(
                            bitmap = videoMeta!!.bitmap!!.asImageBitmap(),
                            contentDescription = fileName,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize(),
                        )
                    }
                    Box(
                        modifier = Modifier
                            .size(48.dp)
                            .waterDroplet(corner = 999.dp, elevated = true),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.PlayArrow,
                            contentDescription = stringResource(R.string.common_open),
                            tint = mesh.accent,
                            modifier = Modifier.size(28.dp),
                        )
                    }
                    videoMeta?.durationLabel?.let { dur ->
                        Box(
                            modifier = Modifier
                                .align(Alignment.BottomEnd)
                                .padding(8.dp)
                                .clip(RoundedCornerShape(999.dp))
                                .background(Color(0x99050C16))
                                .padding(horizontal = 8.dp, vertical = 3.dp),
                        ) {
                            Text(
                                text = dur,
                                style = TextStyle(fontFamily = GeistMono, fontSize = 10.sp, fontWeight = FontWeight.W600, color = Color.White),
                            )
                        }
                    }
                }
                CompactFileMetaRow(fileName, fileSize, primaryFg, secondaryFg)
            }
            category == FileRenderCategory.AUDIO && fileUri != null -> {
                InlineAudioDropletPlayer(
                    context = context,
                    fileUri = fileUri,
                    fileName = fileName,
                    fileSize = fileSize,
                    primaryFg = primaryFg,
                    secondaryFg = secondaryFg,
                )
            }
            category == FileRenderCategory.PDF && fileUri != null -> {
                val pdfPreview by produceState<PdfPagePreview?>(initialValue = null, fileUri) {
                    value = loadPdfPageBitmap(context, fileUri, pageIndex = 0)
                }
                if (pdfPreview?.bitmap != null) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(186.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color.White)
                            .clickable { showPdfModal = true },
                    ) {
                        Image(
                            bitmap = pdfPreview!!.bitmap!!.asImageBitmap(),
                            contentDescription = fileName,
                            contentScale = ContentScale.Crop,
                            alignment = Alignment.TopCenter,
                            modifier = Modifier.fillMaxSize(),
                        )
                        Box(
                            modifier = Modifier
                                .align(Alignment.BottomEnd)
                                .padding(8.dp)
                                .clip(RoundedCornerShape(999.dp))
                                .background(Color(0xB30B192C))
                                .padding(horizontal = 8.dp, vertical = 3.dp),
                        ) {
                            Text(
                                text = "PDF · ${pdfPreview!!.pageCount}P",
                                style = TextStyle(fontFamily = GeistMono, fontSize = 10.sp, fontWeight = FontWeight.W700, color = Color.White),
                            )
                        }
                    }
                    CompactFileMetaRow(fileName, fileSize, primaryFg, secondaryFg)
                } else {
                    FileChip(
                        name = fileName,
                        size = fileSize,
                        ext = fileExt,
                        onSurface = primaryFg,
                        onSurfaceSecondary = secondaryFg,
                    )
                }
            }
            (category == FileRenderCategory.MARKDOWN || category == FileRenderCategory.CODE_TEXT) && fileUri != null -> {
                val snippet by produceState<String?>(initialValue = null, fileUri) {
                    value = loadTextSnippet(context, fileUri, maxBytes = 32 * 1024)
                }
                if (!snippet.isNullOrBlank()) {
                    val isMarkdown = category == FileRenderCategory.MARKDOWN
                    val cardBg = if (isMarkdown) {
                        if (mesh.isDark) Color(0xEB101C2E) else Color(0xF5FFFFFF)
                    } else {
                        if (isOutgoing) Color(0x26000000) else mesh.surface
                    }
                    val cardTextFg = if (isMarkdown) mesh.textPrimary else primaryFg
                    val cardSubFg = if (isMarkdown) mesh.textSecondary else secondaryFg
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(cardBg)
                            .border(1.dp, if (isOutgoing && !isMarkdown) Color(0x33FFFFFF) else mesh.outline, RoundedCornerShape(12.dp))
                            .clickable { showTextModal = true }
                            .padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                text = fileName,
                                style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 12.sp, color = cardTextFg),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f),
                            )
                            Spacer(Modifier.width(6.dp))
                            Icon(
                                imageVector = Icons.Outlined.ContentCopy,
                                contentDescription = stringResource(R.string.common_copy),
                                tint = cardSubFg,
                                modifier = Modifier
                                    .size(15.dp)
                                    .clickable {
                                        scope.launch {
                                            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(fileName, snippet)))
                                        }
                                    },
                            )
                            Spacer(Modifier.width(6.dp))
                            Icon(
                                imageVector = Icons.Outlined.Fullscreen,
                                contentDescription = stringResource(R.string.common_open),
                                tint = cardSubFg,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                        if (isMarkdown) {
                            Box(modifier = Modifier.heightIn(max = 180.dp).clipToBounds()) {
                                RichMarkdownView(
                                    markdown = snippet!!,
                                    textColor = cardTextFg,
                                    secondaryColor = cardSubFg,
                                )
                            }
                        } else {
                            Text(
                                text = snippet!!.lineSequence().take(8).joinToString("\n"),
                                style = TextStyle(
                                    fontFamily = GeistMono,
                                    fontSize = 11.5.sp,
                                    lineHeight = 16.sp,
                                    color = cardTextFg.copy(alpha = 0.92f),
                                ),
                                maxLines = 8,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                } else {
                    FileChip(
                        name = fileName,
                        size = fileSize,
                        ext = fileExt,
                        onSurface = primaryFg,
                        onSurfaceSecondary = secondaryFg,
                    )
                }
            }
            else -> {
                FileChip(
                    name = fileName,
                    size = fileSize,
                    ext = fileExt,
                    onSurface = primaryFg,
                    onSurfaceSecondary = secondaryFg,
                )
            }
        }
    }

    if (showImageModal && fileUri != null) {
        ImageLightboxDialog(
            context = context,
            fileUri = fileUri,
            fileName = fileName,
            fileExt = fileExt,
            onDismiss = { showImageModal = false },
        )
    }
    if (showVideoModal && fileUri != null) {
        VideoPlayerDialog(
            context = context,
            fileUri = fileUri,
            fileName = fileName,
            fileExt = fileExt,
            onDismiss = { showVideoModal = false },
        )
    }
    if (showPdfModal && fileUri != null) {
        PdfReaderDialog(
            context = context,
            fileUri = fileUri,
            fileName = fileName,
            onDismiss = { showPdfModal = false },
        )
    }
    if (showTextModal && fileUri != null) {
        if (category == FileRenderCategory.MARKDOWN) {
            val mdContent by produceState(initialValue = "", fileUri) {
                value = loadTextSnippet(context, fileUri, maxBytes = 256 * 1024) ?: ""
            }
            MarkdownReaderDialog(
                title = fileName,
                markdown = mdContent,
                onDismiss = { showTextModal = false },
            )
        } else {
            TextDocumentDialog(
                context = context,
                fileUri = fileUri,
                fileName = fileName,
                isCode = true,
                onDismiss = { showTextModal = false },
            )
        }
    }
}

@Composable
private fun CompactFileMetaRow(
    fileName: String,
    fileSize: String,
    primaryFg: Color,
    secondaryFg: Color,
) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Text(
            text = fileName,
            style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 12.5.sp, color = primaryFg),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Spacer(Modifier.width(8.dp))
        Text(
            text = fileSize,
            style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W500, fontSize = 10.5.sp, color = secondaryFg),
        )
    }
}

@Composable
private fun InlineAudioDropletPlayer(
    context: Context,
    fileUri: String,
    fileName: String,
    fileSize: String,
    primaryFg: Color,
    secondaryFg: Color,
) {
    var isPlaying by remember { mutableStateOf(false) }
    var positionMs by remember { mutableIntStateOf(0) }
    var durationMs by remember { mutableIntStateOf(0) }
    val playerRef = remember { mutableStateOf<MediaPlayer?>(null) }

    DisposableEffect(fileUri) {
        onDispose {
            runCatching {
                playerRef.value?.stop()
                playerRef.value?.release()
            }
            playerRef.value = null
        }
    }

    LaunchedEffect(isPlaying) {
        while (isPlaying) {
            val mp = playerRef.value
            if (mp != null && runCatching { mp.isPlaying }.getOrDefault(false)) {
                positionMs = runCatching { mp.currentPosition }.getOrDefault(0)
                durationMs = runCatching { mp.duration }.getOrDefault(durationMs)
            }
            delay(250L)
        }
    }

    fun togglePlay() {
        val existing = playerRef.value
        if (existing != null) {
            if (runCatching { existing.isPlaying }.getOrDefault(false)) {
                runCatching { existing.pause() }
                isPlaying = false
            } else {
                runCatching { existing.start() }
                isPlaying = true
            }
            return
        }
        val uri = resolveShareableUri(context, fileUri) ?: Uri.parse(fileUri)
        val created = runCatching {
            MediaPlayer().apply {
                setDataSource(context, uri)
                prepare()
                durationMs = duration
                setOnCompletionListener {
                    isPlaying = false
                    positionMs = 0
                }
                start()
            }
        }.getOrNull()
        if (created != null) {
            playerRef.value = created
            isPlaying = true
        } else {
            openFileExternally(context, fileUri, "mp3")
        }
    }

    val frac = if (durationMs > 0) (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f) else 0f

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(
                modifier = Modifier
                    .size(36.dp)
                    .clip(CircleShape)
                    .background(primaryFg.copy(alpha = 0.16f))
                    .clickable { togglePlay() },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = if (isPlaying) Icons.Outlined.Pause else Icons.Outlined.PlayArrow,
                    contentDescription = fileName,
                    tint = primaryFg,
                    modifier = Modifier.size(20.dp),
                )
            }
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    text = fileName,
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 13.sp, color = primaryFg),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(4.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(primaryFg.copy(alpha = 0.22f)),
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth(frac)
                            .fillMaxSize()
                            .background(primaryFg),
                    )
                }
            }
            Text(
                text = if (durationMs > 0) formatDurationMs(if (isPlaying) positionMs else durationMs) else fileSize,
                style = TextStyle(fontFamily = GeistMono, fontSize = 10.5.sp, color = secondaryFg),
            )
        }
    }
}

@Composable
private fun ImageLightboxDialog(
    context: Context,
    fileUri: String,
    fileName: String,
    fileExt: String,
    onDismiss: () -> Unit,
) {
    val mesh = MeshTheme.colors
    val bitmap by produceState<Bitmap?>(initialValue = null, fileUri) {
        value = loadScaledBitmap(context, fileUri, 2048)
    }
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(0xE6050B14))
                .padding(16.dp),
        ) {
            bitmap?.let { bmp ->
                Image(
                    bitmap = bmp.asImageBitmap(),
                    contentDescription = fileName,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize().padding(vertical = 48.dp),
                )
            }
            Row(
                modifier = Modifier.fillMaxWidth().align(Alignment.TopCenter),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = fileName,
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = Color.White),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                MeshIconBtn(
                    icon = Icons.Outlined.Share,
                    contentDescription = null,
                    tint = Color.White,
                    onClick = { shareFileExternally(context, fileUri, fileExt, fileName) },
                )
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.OpenInNew,
                    contentDescription = null,
                    tint = Color.White,
                    onClick = { openFileExternally(context, fileUri, fileExt) },
                )
                MeshIconBtn(
                    icon = Icons.Outlined.Close,
                    contentDescription = stringResource(R.string.common_close),
                    tint = Color.White,
                    onClick = onDismiss,
                )
            }
        }
    }
}

@Composable
private fun VideoPlayerDialog(
    context: Context,
    fileUri: String,
    fileName: String,
    fileExt: String,
    onDismiss: () -> Unit,
) {
    val playUri = remember(fileUri) { resolveShareableUri(context, fileUri) ?: Uri.parse(fileUri) }
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(0xF2050B14))
                .padding(16.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = fileName,
                    style = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 14.sp, color = Color.White),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.OpenInNew,
                    contentDescription = null,
                    tint = Color.White,
                    onClick = { openFileExternally(context, fileUri, fileExt) },
                )
                MeshIconBtn(
                    icon = Icons.Outlined.Close,
                    contentDescription = stringResource(R.string.common_close),
                    tint = Color.White,
                    onClick = onDismiss,
                )
            }
            Spacer(Modifier.height(12.dp))
            Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                AndroidView(
                    factory = { ctx ->
                        VideoView(ctx).apply {
                            val controller = MediaController(ctx)
                            controller.setAnchorView(this)
                            setMediaController(controller)
                            setVideoURI(playUri)
                            setOnPreparedListener { mp -> mp.start() }
                        }
                    },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
}

@Composable
private fun PdfReaderDialog(
    context: Context,
    fileUri: String,
    fileName: String,
    onDismiss: () -> Unit,
) {
    val mesh = MeshTheme.colors
    var pageIdx by remember { mutableIntStateOf(0) }
    val preview by produceState<PdfPagePreview?>(initialValue = null, fileUri, pageIdx) {
        value = loadPdfPageBitmap(context, fileUri, pageIndex = pageIdx, targetWidth = 1440)
    }
    val totalPages = preview?.pageCount ?: 1

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(mesh.canvas)
                .padding(16.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = fileName,
                    style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 15.sp, color = mesh.textPrimary),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.OpenInNew,
                    contentDescription = null,
                    bordered = true,
                    onClick = { openFileExternally(context, fileUri, "pdf") },
                )
                MeshIconBtn(
                    icon = Icons.Outlined.Close,
                    contentDescription = stringResource(R.string.common_close),
                    bordered = true,
                    onClick = onDismiss,
                )
            }
            Spacer(Modifier.height(12.dp))
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .waterDroplet(corner = 18.dp)
                    .padding(8.dp),
                contentAlignment = Alignment.Center,
            ) {
                preview?.bitmap?.let { bmp ->
                    Image(
                        bitmap = bmp.asImageBitmap(),
                        contentDescription = fileName,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            Spacer(Modifier.height(12.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.NavigateBefore,
                    contentDescription = null,
                    bordered = true,
                    onClick = { if (pageIdx > 0) pageIdx-- },
                )
                Spacer(Modifier.width(16.dp))
                Text(
                    text = "${pageIdx + 1} / $totalPages",
                    style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W700, fontSize = 13.sp, color = mesh.textPrimary),
                )
                Spacer(Modifier.width(16.dp))
                MeshIconBtn(
                    icon = Icons.AutoMirrored.Outlined.NavigateNext,
                    contentDescription = null,
                    bordered = true,
                    onClick = { if (pageIdx + 1 < totalPages) pageIdx++ },
                )
            }
        }
    }
}

@Composable
private fun TextDocumentDialog(
    context: Context,
    fileUri: String,
    fileName: String,
    isCode: Boolean,
    onDismiss: () -> Unit,
) {
    val mesh = MeshTheme.colors
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    val content by produceState(initialValue = "", fileUri) {
        value = loadTextSnippet(context, fileUri, maxBytes = 256 * 1024) ?: ""
    }
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(mesh.canvas)
                .padding(16.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = fileName,
                    style = TextStyle(fontFamily = SpaceGrotesk, fontWeight = FontWeight.W700, fontSize = 15.sp, color = mesh.textPrimary),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                MeshIconBtn(
                    icon = Icons.Outlined.ContentCopy,
                    contentDescription = stringResource(R.string.common_copy),
                    bordered = true,
                    onClick = {
                        scope.launch {
                            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(fileName, content)))
                        }
                    },
                )
                MeshIconBtn(
                    icon = Icons.Outlined.Close,
                    contentDescription = stringResource(R.string.common_close),
                    bordered = true,
                    onClick = onDismiss,
                )
            }
            Spacer(Modifier.height(12.dp))
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .waterDroplet(corner = 18.dp)
                    .padding(14.dp)
                    .verticalScroll(rememberScrollState())
                    .let { if (isCode) it.horizontalScroll(rememberScrollState()) else it },
            ) {
                SelectionContainer {
                    Text(
                        text = content,
                        style = TextStyle(
                            fontFamily = if (isCode) GeistMono else Geist,
                            fontSize = if (isCode) 12.sp else 14.sp,
                            lineHeight = if (isCode) 18.sp else 21.sp,
                            color = mesh.textPrimary,
                        ),
                    )
                }
            }
        }
    }
}

private data class VideoThumbMeta(val bitmap: Bitmap?, val durationLabel: String?)
private data class PdfPagePreview(val bitmap: Bitmap?, val pageCount: Int)

private fun formatDurationMs(ms: Int): String {
    val totalSec = (ms / 1000).coerceAtLeast(0)
    return String.format(Locale.US, "%d:%02d", totalSec / 60, totalSec % 60)
}

private suspend fun loadScaledBitmap(context: Context, uriStr: String, maxDim: Int): Bitmap? =
    withContext(Dispatchers.IO) {
        runCatching {
            val uri = Uri.parse(uriStr)
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            openStream(context, uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            val w = bounds.outWidth
            val h = bounds.outHeight
            if (w <= 0 || h <= 0) return@runCatching null
            var sample = 1
            while (w / sample > maxDim || h / sample > maxDim) sample *= 2
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            openStream(context, uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
        }.getOrNull()
    }

private suspend fun loadVideoThumb(context: Context, uriStr: String): VideoThumbMeta? =
    withContext(Dispatchers.IO) {
        val retriever = MediaMetadataRetriever()
        try {
            val uri = Uri.parse(uriStr)
            if (uri.scheme == "content") {
                retriever.setDataSource(context, uri)
            } else {
                val path = uri.path ?: return@withContext null
                if (!File(path).exists()) return@withContext null
                retriever.setDataSource(path)
            }
            val bmp = retriever.getFrameAtTime(0)
            val durMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toIntOrNull()
            VideoThumbMeta(bmp, durMs?.let(::formatDurationMs))
        } catch (_: Throwable) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

private suspend fun loadPdfPageBitmap(
    context: Context,
    uriStr: String,
    pageIndex: Int,
    targetWidth: Int = 900,
): PdfPagePreview? = withContext(Dispatchers.IO) {
    runCatching {
        val uri = Uri.parse(uriStr)
        val pfd: ParcelFileDescriptor = if (uri.scheme == "content") {
            context.contentResolver.openFileDescriptor(uri, "r")
        } else {
            val f = File(uri.path ?: return@runCatching null)
            if (!f.exists()) return@runCatching null
            ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
        } ?: return@runCatching null

        pfd.use { descriptor ->
            PdfRenderer(descriptor).use { renderer ->
                val count = renderer.pageCount
                if (count <= 0) return@use null
                val safeIdx = pageIndex.coerceIn(0, count - 1)
                renderer.openPage(safeIdx).use { page ->
                    val scale = targetWidth.toFloat() / page.width.coerceAtLeast(1)
                    val bmpW = targetWidth
                    val bmpH = (page.height * scale).toInt().coerceAtLeast(1)
                    val bmp = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
                    bmp.eraseColor(android.graphics.Color.WHITE)
                    page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    PdfPagePreview(bmp, count)
                }
            }
        }
    }.getOrNull()
}

private suspend fun loadTextSnippet(context: Context, uriStr: String, maxBytes: Int): String? =
    withContext(Dispatchers.IO) {
        runCatching {
            val uri = Uri.parse(uriStr)
            openStream(context, uri)?.use { stream ->
                val buf = ByteArray(maxBytes)
                var total = 0
                while (total < maxBytes) {
                    val n = stream.read(buf, total, maxBytes - total)
                    if (n <= 0) break
                    total += n
                }
                if (total <= 0) null else String(buf, 0, total, Charsets.UTF_8)
            }
        }.getOrNull()
    }

private fun openStream(context: Context, uri: Uri): java.io.InputStream? {
    return if (uri.scheme == "content") {
        context.contentResolver.openInputStream(uri)
    } else {
        val f = File(uri.path ?: return null)
        if (f.exists() && f.isFile) f.inputStream() else null
    }
}
