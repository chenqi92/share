package com.welape.meshdrop.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.cash.paparazzi.DeviceConfig
import app.cash.paparazzi.Paparazzi
import com.android.resources.NightMode
import com.welape.meshdrop.mock.MockMessage
import com.welape.meshdrop.mock.MsgKind
import com.welape.meshdrop.mock.MsgSide
import com.welape.meshdrop.ui.theme.MeshDropTheme
import com.welape.meshdrop.ui.theme.MeshTheme
import org.junit.Rule
import org.junit.Test

/**
 * Exercises RichMarkdownView (LaTeX stacked fractions, KaTeX repair, Mermaid diagrams,
 * GFM tables, Callouts) and MsgBubble frosted auto-collapse card through Layoutlib.
 */
class RichMarkdownRenderTest {

    @get:Rule
    val paparazzi: Paparazzi = Paparazzi(
        deviceConfig = DeviceConfig.PIXEL_6.copy(softButtons = false),
        renderingMode = com.android.ide.common.rendering.api.SessionParams.RenderingMode.NORMAL,
    )

    private val sampleRichMessage = """
        # MeshDrop 协议摘要

        状态函数
        S
        dialog
        (
        t
        )
        S
        dialog
        (t)
        满足带宽边界 $\alpha_i + \beta^2 \le \Omega$：

        $$\frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$$

        > [!NOTE] VPN 直连说明
        > 支持 `tun0`、Tailscale `100.64.0.0/10` 与 UDP `:9581` 探测。

        | 通道 | 端口 | 加密 |
        | :--- | :---: | ---: |
        | TCP | 9580 | TLS 1.3 |
        | UDP | 9581 | Ed25519 |

        ```mermaid
        flowchart LR
            A[Android] -->|MDSD1?| B(MacBook)
            B -->|TLS 9580| C{Verified}
        ```
    """.trimIndent()

    private fun renderSample(dark: Boolean) {
        paparazzi.unsafeUpdateConfig(
            deviceConfig = DeviceConfig.PIXEL_6.copy(
                nightMode = if (dark) NightMode.NIGHT else NightMode.NOTNIGHT,
                softButtons = false,
            ),
        )
        paparazzi.snapshot {
            MeshDropTheme(darkTheme = dark) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(MeshTheme.colors.canvas)
                        .padding(16.dp),
                ) {
                    RichMarkdownView(markdown = sampleRichMessage)
                    MsgBubble(
                        msg = MockMessage(
                            id = "rich-1",
                            side = MsgSide.OUT,
                            kind = MsgKind.TEXT,
                            time = "14:20",
                            text = sampleRichMessage,
                        ),
                    )
                }
            }
        }
    }

    @Test
    fun rendersRichMarkdownAndCollapsedBubbleLight() = renderSample(dark = false)

    @Test
    fun rendersRichMarkdownAndCollapsedBubbleDark() = renderSample(dark = true)
}
