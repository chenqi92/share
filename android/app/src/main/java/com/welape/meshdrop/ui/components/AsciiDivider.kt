package com.welape.meshdrop.ui.components

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.MeshTheme

/** Clean, quiet Glacier section header (replaces legacy ASCII divider). */
@Composable
fun AsciiDivider(
    label: String,
    modifier: Modifier = Modifier,
) {
    val mesh = MeshTheme.colors
    if (label.isBlank()) {
        HorizontalDivider(
            modifier = modifier.fillMaxWidth().padding(vertical = 8.dp),
            thickness = 0.8.dp,
            color = mesh.divider,
        )
        return
    }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(PaddingValues(top = 14.dp, bottom = 8.dp)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            style = TextStyle(
                fontFamily = Geist,
                fontWeight = FontWeight.W600,
                fontSize = 12.sp,
                letterSpacing = 0.2.sp,
                color = mesh.textTertiary,
            ),
        )
    }
}

@Composable
fun MonoLabel(
    label: String,
    modifier: Modifier = Modifier,
) {
    Text(
        modifier = modifier,
        text = label,
        style = TextStyle(
            fontFamily = GeistMono,
            fontWeight = FontWeight.W600,
            fontSize = 10.5.sp,
            letterSpacing = 0.6.sp,
            color = MeshTheme.colors.textTertiary,
        ),
    )
}
