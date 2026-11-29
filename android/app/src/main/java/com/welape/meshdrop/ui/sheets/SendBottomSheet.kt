package com.welape.meshdrop.ui.sheets

import android.net.Uri
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AttachFile
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SendBottomSheet(
    onDismiss: () -> Unit,
    onPickDevices: () -> Unit,
    onSendTextDraft: (String) -> Unit = {},
    onPickFiles: (List<Uri>) -> Unit = {},
) {
    val mesh = MeshTheme.colors
    var draft by remember { mutableStateOf("") }
    val sheetState = rememberModalBottomSheetState()

    val hasRegistry = LocalActivityResultRegistryOwner.current != null
    val imageLauncher = if (hasRegistry) {
        rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
            if (uris.isNotEmpty()) onPickFiles(uris)
        }
    } else null
    val videoLauncher = if (hasRegistry) {
        rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
            if (uris.isNotEmpty()) onPickFiles(uris)
        }
    } else null
    val fileLauncher = if (hasRegistry) {
        rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
            if (uris.isNotEmpty()) onPickFiles(uris)
        }
    } else null

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = if (mesh.isDark) Color(0xFF0E1829) else Color(0xFFF6FAFF),
        contentColor = mesh.textPrimary,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .imePadding()
                .padding(PaddingValues(horizontal = 22.dp, vertical = 14.dp)),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(
                stringResource(R.string.send_title),
                style = TextStyle(
                    fontFamily = SpaceGrotesk,
                    fontWeight = FontWeight.W700,
                    fontSize = 22.sp,
                    color = mesh.textPrimary,
                    letterSpacing = (-0.4).sp,
                ),
            )

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                QuickActionTile(
                    modifier = Modifier.weight(1f),
                    icon = Icons.Outlined.Image,
                    label = stringResource(R.string.send_kind_image),
                    onClick = { imageLauncher?.launch(arrayOf("image/*")) ?: onPickDevices() },
                )
                QuickActionTile(
                    modifier = Modifier.weight(1f),
                    icon = Icons.Outlined.VideoLibrary,
                    label = stringResource(R.string.send_kind_multi),
                    onClick = { videoLauncher?.launch(arrayOf("video/*", "audio/*")) ?: onPickDevices() },
                )
                QuickActionTile(
                    modifier = Modifier.weight(1f),
                    icon = Icons.Outlined.AttachFile,
                    label = stringResource(R.string.send_kind_file),
                    onClick = { fileLauncher?.launch(arrayOf("*/*")) ?: onPickDevices() },
                )
            }

            Box(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 88.dp)
                    .waterDroplet(corner = 16.dp)
                    .padding(PaddingValues(horizontal = 14.dp, vertical = 12.dp)),
            ) {
                BasicTextField(
                    value = draft,
                    onValueChange = { draft = it },
                    textStyle = TextStyle(
                        fontFamily = Geist,
                        fontWeight = FontWeight.W400,
                        fontSize = 14.sp,
                        color = mesh.textPrimary,
                    ),
                    cursorBrush = SolidColor(mesh.accent),
                    maxLines = 6,
                    modifier = Modifier.fillMaxWidth(),
                    decorationBox = { inner ->
                        if (draft.isEmpty()) {
                            Text(
                                stringResource(R.string.send_note_placeholder),
                                style = TextStyle(
                                    fontFamily = GeistMono,
                                    fontWeight = FontWeight.W500,
                                    fontSize = 12.sp,
                                    color = mesh.textTertiary,
                                ),
                            )
                        }
                        inner()
                    },
                )
            }

            DropletActionBtn(
                label = if (draft.isBlank()) stringResource(R.string.send_pick_target) else stringResource(R.string.send_pick_target_with_note),
                primary = true,
                modifier = Modifier.fillMaxWidth(),
                onClick = {
                    if (draft.isNotBlank()) onSendTextDraft(draft.trim())
                    onPickDevices()
                },
            )
            Spacer(Modifier.height(12.dp))
        }
    }
}

@Composable
private fun QuickActionTile(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val mesh = MeshTheme.colors
    Column(
        modifier = modifier
            .waterDroplet(corner = 18.dp)
            .clickable(onClick = onClick)
            .padding(PaddingValues(horizontal = 12.dp, vertical = 16.dp)),
    ) {
        Icon(imageVector = icon, contentDescription = label, tint = mesh.accent, modifier = Modifier.size(22.dp))
        Spacer(Modifier.height(10.dp))
        Text(
            label,
            style = TextStyle(
                fontFamily = Geist,
                fontWeight = FontWeight.W600,
                fontSize = 14.sp,
                color = mesh.textPrimary,
            ),
        )
    }
}
