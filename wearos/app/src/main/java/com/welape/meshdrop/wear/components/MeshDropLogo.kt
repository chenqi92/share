package com.welape.meshdrop.wear.components

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import com.welape.meshdrop.wear.R
import com.welape.meshdrop.wear.ui.theme.MDColor

@Composable
fun MeshDropMark(sizeDp: Int = 14) {
    Image(
        painter = painterResource(R.drawable.ic_meshdrop),
        contentDescription = null,
        modifier = Modifier.size(sizeDp.dp),
        colorFilter = ColorFilter.tint(MDColor.lime),
    )
}
