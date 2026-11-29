package com.welape.meshdrop.ui.components

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RichMarkdownParserTest {

    @Test
    fun repairsBrokenVerticalKatexClipboardFragments() {
        val broken = "S\ndialog\n(\nt\n)\nS\ndialog\n(t)"
        assertEquals("\$S_{\\text{dialog}}(t)\$", normalizeKatexPaste(broken))

        val inProse = "状态函数\nS\ndialog\n(\nt\n)\nS\ndialog\n(t)\n满足收敛条件"
        assertEquals("状态函数 \$S_{\\text{dialog}}(t)\$ 满足收敛条件", normalizeKatexPaste(inProse))
    }

    @Test
    fun preservesNormalParagraphsAndFencedCode() {
        val code = "```kotlin\nval x = 1\nval x = 1\n```"
        assertEquals(code, normalizeKatexPaste(code))

        val normal = "今天下午三点开会\n请带上最新设计稿"
        assertEquals(normal, normalizeKatexPaste(normal))
    }

    @Test
    fun parsesLatexFractionsScriptsRootsAndSymbols() {
        val nodes = parseMathLatex("\\frac{\\alpha_1 + \\sqrt{x^2 + 1}}{\\Omega \\cdot \\infty}")
        assertEquals(1, nodes.size)
        val frac = nodes.single() as MathNode.Fraction
        assertTrue(frac.requiresComposableLayout())
        assertTrue(frac.num.any { it is MathNode.Sqrt })
        assertTrue(frac.num.any { it is MathNode.Script })
    }

    @Test
    fun parsesGfmTablesCalloutsMermaidAndTaskLists() {
        val md = """
            > [!WARNING] 安全提示
            > 首次连接请核对指纹

            | 平台 | 端口 | 状态 |
            | :--- | :---: | ---: |
            | Android | 9580 | 在线 |

            - [x] UDP 9581
            - [ ] TLS 1.3

            ```mermaid
            flowchart LR
                A[Phone] -->|TLS| B(MacBook)
            ```
        """.trimIndent()

        val blocks = parseMarkdownBlocks(md)
        assertTrue(blocks.any { it is MdBlock.Callout && it.kind == CalloutKind.WARNING })
        assertTrue(blocks.any { it is MdBlock.Table && it.headers.size == 3 && it.rows.size == 1 })
        assertTrue(blocks.any { it is MdBlock.ListGroup && it.items.size == 2 })
        assertTrue(blocks.any { it is MdBlock.MermaidBlock })
        assertTrue(shouldRenderAsRichCard(md))

        val diagram = parseMermaidDiagram("flowchart LR\nA[Phone] -->|TLS| B(MacBook)")
        assertNotNull(diagram)
        val flow = diagram as ParsedMermaid.Flowchart
        assertEquals(FlowDirection.LR, flow.direction)
        assertEquals(2, flow.nodes.size)
        assertEquals(1, flow.edges.size)
        assertEquals("TLS", flow.edges.single().label)
    }

    @Test
    fun parsesMermaidSequenceDiagram() {
        val seq = """
            sequenceDiagram
                participant P as Phone
                participant M as Mac
                P->>M: HELLO
                M-->>P: HELLO_ACK
        """.trimIndent()
        val parsed = parseMermaidDiagram(seq) as? ParsedMermaid.Sequence
        assertNotNull(parsed)
        assertEquals(2, parsed!!.participants.size)
        assertEquals(2, parsed.messages.size)
        assertEquals("HELLO", parsed.messages[0].text)
        assertTrue(parsed.messages[1].dashed)
    }
}
