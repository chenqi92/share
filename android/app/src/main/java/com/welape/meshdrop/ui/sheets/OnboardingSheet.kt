package com.welape.meshdrop.ui.sheets

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.welape.meshdrop.R
import com.welape.meshdrop.ui.components.MeshDropLockup
import com.welape.meshdrop.ui.components.MonoLabel
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk

data class OnboardStep(val tag: String, val title: String, val body: String)

@Composable
private fun rememberOnboardSteps(): List<OnboardStep> = listOf(
    OnboardStep(
        stringResource(R.string.onboarding_step1_tag),
        stringResource(R.string.onboarding_step1_title),
        stringResource(R.string.onboarding_step1_body),
    ),
    OnboardStep(
        stringResource(R.string.onboarding_step2_tag),
        stringResource(R.string.onboarding_step2_title),
        stringResource(R.string.onboarding_step2_body),
    ),
    OnboardStep(
        stringResource(R.string.onboarding_step3_tag),
        stringResource(R.string.onboarding_step3_title),
        stringResource(R.string.onboarding_step3_body),
    ),
    OnboardStep(
        stringResource(R.string.onboarding_step4_tag),
        stringResource(R.string.onboarding_step4_title),
        stringResource(R.string.onboarding_step4_body),
    ),
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OnboardingSheet(onClose: () -> Unit) {
    val mesh = MeshTheme.colors
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(
        onDismissRequest = onClose,
        sheetState = sheetState,
        containerColor = if (mesh.isDark) Color(0xFF0E1829) else Color(0xFFF6FAFF),
        contentColor = mesh.textPrimary,
    ) {
        OnboardingSheetContent(onClose = onClose)
    }
}

@Composable
fun OnboardingSheetContent(onClose: () -> Unit = {}) {
    val mesh = MeshTheme.colors
    val steps = rememberOnboardSteps()
    var idx by remember { mutableIntStateOf(0) }
    val step = steps[idx]
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(PaddingValues(horizontal = 22.dp, vertical = 20.dp)),
    ) {
        MeshDropLockup(markSize = 26.dp, fontSize = 20.sp)
        Spacer(Modifier.height(18.dp))

        MonoLabel(step.tag)
        Spacer(Modifier.height(6.dp))
        Text(
            step.title,
            style = TextStyle(
                fontFamily = SpaceGrotesk,
                fontWeight = FontWeight.W700,
                fontSize = 28.sp,
                color = mesh.textPrimary,
                letterSpacing = (-0.5).sp,
            ),
        )
        Spacer(Modifier.height(8.dp))
        Text(
            step.body,
            style = TextStyle(
                fontFamily = Geist,
                fontWeight = FontWeight.W400,
                fontSize = 14.sp,
                color = mesh.textSecondary,
                lineHeight = 22.sp,
            ),
        )

        Spacer(Modifier.height(18.dp))

        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            steps.forEachIndexed { i, _ ->
                val active = i == idx
                Box(
                    Modifier
                        .size(width = if (active) 26.dp else 8.dp, height = 6.dp)
                        .clip(RoundedCornerShape(3.dp))
                        .background(if (active) mesh.accent else mesh.divider),
                )
            }
        }

        Spacer(Modifier.height(18.dp))

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
            DropletActionBtn(
                label = if (idx == 0) stringResource(R.string.onboarding_skip) else stringResource(R.string.onboarding_prev),
                primary = false,
                modifier = Modifier.weight(1f),
                onClick = { if (idx > 0) idx-- else onClose() },
            )
            DropletActionBtn(
                label = if (idx == steps.lastIndex) stringResource(R.string.onboarding_start) else stringResource(R.string.onboarding_next),
                primary = true,
                modifier = Modifier.weight(1.4f),
                onClick = { if (idx < steps.lastIndex) idx++ else onClose() },
            )
        }
        Spacer(Modifier.height(14.dp))
    }
}
