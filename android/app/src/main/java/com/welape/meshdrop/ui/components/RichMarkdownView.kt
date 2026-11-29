package com.welape.meshdrop.ui.components

import android.content.ClipData
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckBox
import androidx.compose.material.icons.outlined.CheckBoxOutlineBlank
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lightbulb
import androidx.compose.material.icons.outlined.PriorityHigh
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.welape.meshdrop.R
import com.welape.meshdrop.ui.theme.Geist
import com.welape.meshdrop.ui.theme.GeistMono
import com.welape.meshdrop.ui.theme.GlacierBackdrop
import com.welape.meshdrop.ui.theme.MeshTheme
import com.welape.meshdrop.ui.theme.SpaceGrotesk
import com.welape.meshdrop.ui.theme.waterDroplet
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

// ─────────────────────────────────────────────────────────────────────
// 1. KaTeX Copy-Paste Normalizer
// ─────────────────────────────────────────────────────────────────────

private val INVISIBLE_KATEX_CHARS = charArrayOf('\u200B', '\u200C', '\u200D', '\u2061', '\u2062', '\uFEFF')
private val KNOWN_MATH_FUNCS = setOf(
    "sin", "cos", "tan", "cot", "sec", "csc",
    "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
    "log", "ln", "lg", "exp", "min", "max", "sup", "inf",
    "lim", "det", "dim", "ker", "arg", "deg", "gcd", "mod",
)

/**
 * Repairs broken vertical KaTeX clipboard fragments (where `.katex-html` vertical spans
 * and `.katex-mathml` compact text are pasted back-to-back across lines, e.g.
 * `S\ndialog\n(\nt\n)\nS\ndialog\n(t)` -> `$S_{\text{dialog}}(t)$`) without altering
 * normal prose or fenced code blocks.
 */
fun normalizeKatexPaste(raw: String): String {
    if (raw.isEmpty()) return raw
    val unified = raw.replace("\r\n", "\n")
    val lines = unified.split('\n')
    val out = ArrayList<String>(lines.size)

    var inFence = false
    var fenceMarker = ""
    var i = 0

    while (i < lines.size) {
        val line = lines[i]
        val trimmed = line.trim()

        if (!inFence && (trimmed.startsWith("```") || trimmed.startsWith("~~~"))) {
            inFence = true
            fenceMarker = trimmed.take(3)
            out.add(line)
            i++
            continue
        }
        if (inFence) {
            out.add(line)
            if (trimmed.startsWith(fenceMarker)) {
                inFence = false
                fenceMarker = ""
            }
            i++
            continue
        }

        val cleanedLine = stripInvisibleMathChars(line)
        val match = matchDuplicatedKatexLines(lines, i)
        if (match != null) {
            val latex = "$${match.reconstructedLatex}$"
            val canMergePrev = out.isNotEmpty() && isInlineProseContinuationPrev(out.last())
            val nextIdx = match.endExclusive
            val canMergeNext = nextIdx < lines.size && isInlineProseContinuationNext(lines[nextIdx])
            if (canMergePrev) {
                val prev = out.removeAt(out.lastIndex).trimEnd()
                val spacer = if (prev.isEmpty()) "" else " "
                if (canMergeNext) {
                    val nextLine = stripInvisibleMathChars(lines[nextIdx]).trimStart()
                    out.add("$prev$spacer$latex $nextLine")
                    i = nextIdx + 1
                } else {
                    out.add("$prev$spacer$latex")
                    i = nextIdx
                }
            } else if (canMergeNext) {
                val nextLine = stripInvisibleMathChars(lines[nextIdx]).trimStart()
                out.add("$latex $nextLine")
                i = nextIdx + 1
            } else {
                out.add(latex)
                i = nextIdx
            }
        } else {
            out.add(cleanedLine)
            i++
        }
    }
    return out.joinToString("\n")
}

private fun stripInvisibleMathChars(s: String): String {
    if (s.none { it in INVISIBLE_KATEX_CHARS }) return s
    return buildString(s.length) {
        for (ch in s) {
            if (ch !in INVISIBLE_KATEX_CHARS) append(ch)
        }
    }
}

private data class KatexPasteMatch(
    val endExclusive: Int,
    val reconstructedLatex: String,
)

private fun isCandidateKatexFragmentLine(rawLine: String): Boolean {
    val t = stripInvisibleMathChars(rawLine).trim()
    if (t.isEmpty() || t.length > 28) return false
    if (t.startsWith("#") || t.startsWith("```") || t.startsWith("~~~") ||
        t.startsWith("> ") || t.startsWith("- ") || t.startsWith("* ") ||
        t.startsWith("|")) return false
    if (t.any { it.code in 0x4E00..0x9FFF || it in "。！？；，" }) return false
    return true
}

private fun compactNoSpace(tokens: List<String>): String = buildString {
    for (tok in tokens) {
        for (ch in stripInvisibleMathChars(tok)) {
            if (!ch.isWhitespace()) {
                append(if (ch == '−') '-' else ch)
            }
        }
    }
}

private fun matchDuplicatedKatexLines(lines: List<String>, start: Int): KatexPasteMatch? {
    if (!isCandidateKatexFragmentLine(lines[start])) return null
    val maxWindow = minOf(lines.size, start + 36)
    var limit = start
    while (limit < maxWindow && isCandidateKatexFragmentLine(lines[limit])) {
        limit++
    }
    val spanLen = limit - start
    if (spanLen < 3) return null

    // Search for split where firstHalf (at least 2 lines) and secondHalf compact to identical characters
    for (split in (start + 2) until limit) {
        val firstHalf = lines.subList(start, split).map { stripInvisibleMathChars(it).trim() }
        val firstCompact = compactNoSpace(firstHalf)
        if (firstCompact.length < 2) continue

        var accLen = 0
        for (endIdx in (split + 1)..limit) {
            val piece = compactNoSpace(listOf(lines[endIdx - 1]))
            accLen += piece.length
            if (accLen < firstCompact.length) continue
            if (accLen > firstCompact.length) break
            val secondHalf = lines.subList(split, endIdx).map { stripInvisibleMathChars(it).trim() }
            val secondCompact = compactNoSpace(secondHalf)
            if (firstCompact == secondCompact) {
                val granular = if (firstHalf.size >= secondHalf.size) firstHalf else secondHalf
                val compact = if (firstHalf.size >= secondHalf.size) secondHalf else firstHalf
                if (looksLikeBrokenMathTokens(granular)) {
                    val latex = reconstructLatexFromTokens(granular, compact)
                    return KatexPasteMatch(endExclusive = endIdx, reconstructedLatex = latex)
                }
            }
        }
    }
    return null
}

private fun looksLikeBrokenMathTokens(tokens: List<String>): Boolean {
    if (tokens.size < 2) return false
    val avgLen = tokens.sumOf { it.length }.toDouble() / tokens.size
    if (avgLen > 10.0) return false
    val joined = tokens.joinToString("")
    val hasMathSyntax = joined.any { it in "()[]{}+-=−*/^_<>≤≥≠≈∈→⇒∑∏∫√αβγδεζηθλμνξπρστφχψωΔΣΩ0123456789" }
    val hasSingleLetterBase = tokens.first().length == 1 && tokens.first()[0].isLetter()
    return hasMathSyntax || hasSingleLetterBase
}

private fun reconstructLatexFromTokens(granular: List<String>, compact: List<String>): String {
    // If compact form already contains explicit LaTeX commands/scripts, prefer it
    val compactJoined = compact.joinToString("")
    if (compactJoined.contains("\\") || compactJoined.contains("_{") || compactJoined.contains("^{")) {
        return compactJoined
    }

    val sb = StringBuilder()
    var i = 0
    while (i < granular.size) {
        val cur = granular[i].replace('−', '-')
        val next = granular.getOrNull(i + 1)?.replace('−', '-')

        if (isSingleVariableToken(cur) && next != null) {
            if (isWordSubscriptToken(next)) {
                sb.append(mapUnicodeMathToken(cur))
                sb.append("_{\\text{").append(next).append("}}")
                i += 2
                continue
            }
            if (next.all { it.isDigit() } && next.isNotEmpty()) {
                sb.append(mapUnicodeMathToken(cur))
                sb.append("_{").append(next).append("}")
                i += 2
                continue
            }
        }

        if (cur == ")" && next != null && next.all { it.isDigit() } && next.isNotEmpty()) {
            sb.append(")^{").append(next).append("}")
            i += 2
            continue
        }

        val mapped = mapUnicodeMathToken(cur)
        if (mapped.startsWith("\\") && next != null && next.firstOrNull()?.isLetter() == true) {
            sb.append(mapped).append(' ')
        } else {
            sb.append(mapped)
        }
        i++
    }
    return sb.toString()
}

private fun isSingleVariableToken(t: String): Boolean {
    if (t.length != 1) return false
    val c = t[0]
    return c.isLetter()
}

private fun isWordSubscriptToken(t: String): Boolean {
    if (t.length < 2) return false
    if (!t.all { it in 'a'..'z' || it in 'A'..'Z' || it == '_' || it == '-' }) return false
    return t.lowercase() !in KNOWN_MATH_FUNCS
}

private fun mapUnicodeMathToken(t: String): String = when (t) {
    "≤" -> "\\le"
    "≥" -> "\\ge"
    "≠" -> "\\ne"
    "≈" -> "\\approx"
    "∈" -> "\\in"
    "→" -> "\\to"
    "⇒" -> "\\Rightarrow"
    "×" -> "\\times"
    "·" -> "\\cdot"
    "±" -> "\\pm"
    "∞" -> "\\infty"
    else -> t
}

private fun isInlineProseContinuationPrev(line: String): Boolean {
    val t = line.trim()
    if (t.isEmpty()) return false
    if (t.startsWith("#") || t.startsWith("|") || t.startsWith("```") || t.startsWith("~~~") || t.startsWith(">")) return false
    val last = t.last()
    return last !in ".。!！?？;；"
}

private fun isInlineProseContinuationNext(line: String): Boolean {
    val t = stripInvisibleMathChars(line).trim()
    if (t.isEmpty()) return false
    if (t.startsWith("#") || t.startsWith("|") || t.startsWith("```") || t.startsWith("~~~") ||
        t.startsWith("- ") || t.startsWith("* ") || t.startsWith(">")) return false
    return !isCandidateKatexFragmentLine(line)
}

// ─────────────────────────────────────────────────────────────────────
// 2. Markdown Block & Inline AST
// ─────────────────────────────────────────────────────────────────────

enum class CalloutKind { NOTE, TIP, IMPORTANT, WARNING, CAUTION }

enum class MdTableAlign { LEFT, CENTER, RIGHT }

sealed interface MdBlock {
    data class Heading(val level: Int, val text: String) : MdBlock
    data class Paragraph(val text: String) : MdBlock
    data class CodeBlock(val language: String, val code: String) : MdBlock
    data class MermaidBlock(val code: String) : MdBlock
    data class MathBlock(val latex: String) : MdBlock
    data class Callout(val kind: CalloutKind, val title: String?, val body: String) : MdBlock
    data class Blockquote(val text: String) : MdBlock
    data class ListGroup(val items: List<MdListItem>) : MdBlock
    data class Table(
        val headers: List<String>,
        val alignments: List<MdTableAlign>,
        val rows: List<List<String>>,
    ) : MdBlock
    data object ThematicBreak : MdBlock
}

data class MdListItem(
    val orderedIndex: Int?,
    val taskChecked: Boolean?,
    val text: String,
)

fun shouldRenderAsRichCard(rawText: String): Boolean {
    val normalized = normalizeKatexPaste(rawText)
    if (normalized.length > 360) return true
    if (normalized.count { it == '\n' } + 1 > 8) return true
    val blocks = parseMarkdownBlocks(normalized)
    return blocks.any {
        it is MdBlock.MathBlock ||
            it is MdBlock.MermaidBlock ||
            it is MdBlock.CodeBlock ||
            it is MdBlock.Table ||
            it is MdBlock.Callout
    }
}

fun isLongMessageText(rawText: String): Boolean {
    val normalized = normalizeKatexPaste(rawText)
    return normalized.length > 360 || normalized.count { it == '\n' } + 1 > 8
}

fun parseMarkdownBlocks(rawMarkdown: String): List<MdBlock> {
    val normalized = normalizeKatexPaste(rawMarkdown)
    val lines = normalized.split('\n')
    val blocks = ArrayList<MdBlock>()
    var i = 0

    while (i < lines.size) {
        val line = lines[i]
        val trimmed = line.trim()

        if (trimmed.isEmpty()) {
            i++
            continue
        }

        // 1) Fenced code block or Mermaid
        if (trimmed.startsWith("```") || trimmed.startsWith("~~~")) {
            val fence = trimmed.take(3)
            val lang = trimmed.substring(3).trim().lowercase()
            val bodyLines = ArrayList<String>()
            i++
            while (i < lines.size && !lines[i].trim().startsWith(fence)) {
                bodyLines.add(lines[i])
                i++
            }
            if (i < lines.size) i++ // consume closing fence
            val body = bodyLines.joinToString("\n")
            when (lang) {
                "mermaid", "flowchart" -> blocks.add(MdBlock.MermaidBlock(body))
                "math", "latex", "tex" -> blocks.add(MdBlock.MathBlock(body.trim()))
                else -> blocks.add(MdBlock.CodeBlock(lang, body))
            }
            continue
        }

        // 2) Display math $$ ... $$ or \[ ... \]
        if (trimmed.startsWith("$$") || trimmed.startsWith("\\[")) {
            val isDollar = trimmed.startsWith("$$")
            val closeDelim = if (isDollar) "$$" else "\\]"
            val afterOpen = trimmed.substring(2)
            if (afterOpen.endsWith(closeDelim) && afterOpen.length >= closeDelim.length &&
                !(isDollar && afterOpen == "$")) {
                val inner = afterOpen.removeSuffix(closeDelim).trim()
                if (inner.isNotEmpty()) {
                    blocks.add(MdBlock.MathBlock(inner))
                    i++
                    continue
                }
            }
            val mathLines = ArrayList<String>()
            if (afterOpen.isNotBlank()) mathLines.add(afterOpen)
            i++
            while (i < lines.size) {
                val cur = lines[i]
                val curTrim = cur.trim()
                if (curTrim.endsWith(closeDelim)) {
                    val beforeClose = curTrim.removeSuffix(closeDelim).trim()
                    if (beforeClose.isNotEmpty()) mathLines.add(beforeClose)
                    i++
                    break
                }
                mathLines.add(cur)
                i++
            }
            blocks.add(MdBlock.MathBlock(mathLines.joinToString("\n").trim()))
            continue
        }

        // 3) Thematic break
        if ((trimmed.all { it == '-' || it == ' ' } && trimmed.count { it == '-' } >= 3) ||
            (trimmed.all { it == '*' || it == ' ' } && trimmed.count { it == '*' } >= 3) ||
            (trimmed.all { it == '_' || it == ' ' } && trimmed.count { it == '_' } >= 3)) {
            blocks.add(MdBlock.ThematicBreak)
            i++
            continue
        }

        // 4) Heading # .. ######
        val headingMatch = HEADING_REGEX.matchEntire(trimmed)
        if (headingMatch != null) {
            val level = headingMatch.groupValues[1].length.coerceIn(1, 6)
            val title = headingMatch.groupValues[2].trim()
            blocks.add(MdBlock.Heading(level, title))
            i++
            continue
        }

        // 5) GFM Table
        if (trimmed.contains('|') && i + 1 < lines.size && isTableSeparatorLine(lines[i + 1])) {
            val headers = splitTableCells(trimmed)
            val alignments = parseTableAlignments(lines[i + 1], headers.size)
            i += 2
            val rows = ArrayList<List<String>>()
            while (i < lines.size && lines[i].trim().contains('|') && lines[i].trim().isNotEmpty()) {
                val cells = splitTableCells(lines[i].trim())
                val normalizedRow = List(headers.size) { idx -> cells.getOrElse(idx) { "" } }
                rows.add(normalizedRow)
                i++
            }
            blocks.add(MdBlock.Table(headers, alignments, rows))
            continue
        }

        // 6) Callout / Blockquote (> ...)
        if (trimmed.startsWith(">")) {
            val quoteLines = ArrayList<String>()
            while (i < lines.size && lines[i].trim().startsWith(">")) {
                val stripped = lines[i].trim().removePrefix(">").let {
                    if (it.startsWith(" ")) it.substring(1) else it
                }
                quoteLines.add(stripped)
                i++
            }
            val firstQuote = quoteLines.firstOrNull().orEmpty().trim()
            val calloutMatch = CALLOUT_HEADER_REGEX.matchEntire(firstQuote)
            if (calloutMatch != null) {
                val kind = runCatching {
                    CalloutKind.valueOf(calloutMatch.groupValues[1].uppercase())
                }.getOrDefault(CalloutKind.NOTE)
                val customTitle = calloutMatch.groupValues[2].trim().takeIf { it.isNotEmpty() }
                val body = quoteLines.drop(1).joinToString("\n").trim()
                blocks.add(MdBlock.Callout(kind, customTitle, body))
            } else {
                blocks.add(MdBlock.Blockquote(quoteLines.joinToString("\n").trim()))
            }
            continue
        }

        // 7) Lists (Task list, Unordered, Ordered)
        val firstListItem = parseListItemLine(line)
        if (firstListItem != null) {
            val items = ArrayList<MdListItem>()
            while (i < lines.size) {
                val parsed = parseListItemLine(lines[i]) ?: break
                items.add(parsed)
                i++
            }
            blocks.add(MdBlock.ListGroup(items))
            continue
        }

        // 8) Paragraph (accumulate until blank line or block starter)
        val paraLines = ArrayList<String>()
        while (i < lines.size) {
            val cur = lines[i]
            val curTrim = cur.trim()
            if (curTrim.isEmpty()) break
            if (paraLines.isNotEmpty() && (
                    curTrim.startsWith("```") ||
                    curTrim.startsWith("~~~") ||
                    curTrim.startsWith("$$") ||
                    curTrim.startsWith("\\[") ||
                    curTrim.startsWith(">") ||
                    HEADING_REGEX.matches(curTrim) ||
                    parseListItemLine(cur) != null ||
                    (curTrim.contains('|') && i + 1 < lines.size && isTableSeparatorLine(lines[i + 1]))
                )) {
                break
            }
            paraLines.add(curTrim)
            i++
        }
        if (paraLines.isNotEmpty()) {
            blocks.add(MdBlock.Paragraph(paraLines.joinToString("\n")))
        } else {
            i++
        }
    }
    return blocks
}

private val HEADING_REGEX = Regex("^(#{1,6})\\s+(.+)$")
private val CALLOUT_HEADER_REGEX = Regex("^\\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)]\\s*(.*)$", RegexOption.IGNORE_CASE)
private val TASK_ITEM_REGEX = Regex("^\\s*[-*+]\\s+\\[([ xX])]\\s+(.*)$")
private val UNORDERED_ITEM_REGEX = Regex("^\\s*[-*+]\\s+(.*)$")
private val ORDERED_ITEM_REGEX = Regex("^\\s*(\\d+)[.)]\\s+(.*)$")

private fun parseListItemLine(line: String): MdListItem? {
    TASK_ITEM_REGEX.matchEntire(line)?.let { m ->
        val checked = m.groupValues[1].equals("x", ignoreCase = true)
        return MdListItem(orderedIndex = null, taskChecked = checked, text = m.groupValues[2].trim())
    }
    UNORDERED_ITEM_REGEX.matchEntire(line)?.let { m ->
        return MdListItem(orderedIndex = null, taskChecked = null, text = m.groupValues[1].trim())
    }
    ORDERED_ITEM_REGEX.matchEntire(line)?.let { m ->
        val num = m.groupValues[1].toIntOrNull() ?: 1
        return MdListItem(orderedIndex = num, taskChecked = null, text = m.groupValues[2].trim())
    }
    return null
}

private fun splitTableCells(line: String): List<String> {
    val stripped = line.trim().removePrefix("|").removeSuffix("|")
    return stripped.split('|').map { it.trim() }
}

private fun isTableSeparatorLine(line: String): Boolean {
    val t = line.trim()
    if (!t.contains('|') || !t.contains('-')) return false
    val cells = splitTableCells(t)
    if (cells.isEmpty()) return false
    return cells.all { cell ->
        val c = cell.trim()
        c.isNotEmpty() && c.all { it == '-' || it == ':' } && c.count { it == '-' } >= 2
    }
}

private fun parseTableAlignments(line: String, count: Int): List<MdTableAlign> {
    val raw = splitTableCells(line)
    return List(count) { idx ->
        val c = raw.getOrElse(idx) { "---" }.trim()
        when {
            c.startsWith(":") && c.endsWith(":") -> MdTableAlign.CENTER
            c.endsWith(":") -> MdTableAlign.RIGHT
            else -> MdTableAlign.LEFT
        }
    }
}

// ─────────────────────────────────────────────────────────────────────
// 3. LaTeX Math AST & Symbol Table
// ─────────────────────────────────────────────────────────────────────

sealed interface MathNode {
    data class Plain(
        val text: String,
        val italic: Boolean = false,
        val bold: Boolean = false,
        val mono: Boolean = false,
    ) : MathNode
    data class Fraction(val num: List<MathNode>, val den: List<MathNode>) : MathNode
    data class Sqrt(val radicand: List<MathNode>, val degree: List<MathNode>? = null) : MathNode
    data class Script(
        val base: MathNode,
        val sub: List<MathNode>? = null,
        val sup: List<MathNode>? = null,
    ) : MathNode
    data class Group(val children: List<MathNode>) : MathNode
}

internal fun MathNode.requiresComposableLayout(): Boolean = when (this) {
    is MathNode.Fraction -> true
    is MathNode.Sqrt -> true
    is MathNode.Script -> base.requiresComposableLayout() ||
        sub?.any { it.requiresComposableLayout() } == true ||
        sup?.any { it.requiresComposableLayout() } == true
    is MathNode.Group -> children.any { it.requiresComposableLayout() }
    is MathNode.Plain -> false
}

private val LATEX_SYMBOLS: Map<String, String> = mapOf(
    // Lowercase Greek
    "alpha" to "α", "beta" to "β", "gamma" to "γ", "delta" to "δ",
    "epsilon" to "ε", "varepsilon" to "ε", "zeta" to "ζ", "eta" to "η",
    "theta" to "θ", "vartheta" to "ϑ", "iota" to "ι", "kappa" to "κ",
    "lambda" to "λ", "mu" to "μ", "nu" to "ν", "xi" to "ξ",
    "pi" to "π", "varpi" to "ϖ", "rho" to "ρ", "varrho" to "ϱ",
    "sigma" to "σ", "varsigma" to "ς", "tau" to "τ", "upsilon" to "υ",
    "phi" to "ϕ", "varphi" to "φ", "chi" to "χ", "psi" to "ψ", "omega" to "ω",
    // Uppercase Greek
    "Gamma" to "Γ", "Delta" to "Δ", "Theta" to "Θ", "Lambda" to "Λ",
    "Xi" to "Ξ", "Pi" to "Π", "Sigma" to "Σ", "Upsilon" to "Υ",
    "Phi" to "Φ", "Psi" to "Ψ", "Omega" to "Ω",
    // Relations & Operators
    "le" to " ≤ ", "leq" to " ≤ ", "ge" to " ≥ ", "geq" to " ≥ ",
    "ne" to " ≠ ", "neq" to " ≠ ", "approx" to " ≈ ", "equiv" to " ≡ ",
    "sim" to " ∼ ", "simeq" to " ≃ ", "cong" to " ≅ ", "propto" to " ∝ ",
    "in" to " ∈ ", "notin" to " ∉ ", "ni" to " ∋ ",
    "subset" to " ⊂ ", "subseteq" to " ⊆ ", "supset" to " ⊃ ", "supseteq" to " ⊇ ",
    "cup" to " ∪ ", "cap" to " ∩ ", "emptyset" to "∅", "varnothing" to "∅",
    "forall" to "∀", "exists" to "∃", "nabla" to "∇", "partial" to "∂",
    "to" to " → ", "rightarrow" to " → ", "leftarrow" to " ← ", "leftrightarrow" to " ↔ ",
    "Rightarrow" to " ⇒ ", "Leftarrow" to " ⇐ ", "Leftrightarrow" to " ⇔ ",
    "mapsto" to " ↦ ", "implies" to " ⟹ ", "iff" to " ⟺ ",
    "times" to " × ", "cdot" to " · ", "div" to " ÷ ", "pm" to " ± ", "mp" to " ∓ ",
    "infty" to "∞", "sum" to "∑", "prod" to "∏", "int" to "∫", "oint" to "∮",
    "dots" to "…", "ldots" to "…", "cdots" to "⋯", "vdots" to "⋮",
    "langle" to "⟨", "rangle" to "⟩", "lceil" to "⌈", "rceil" to "⌉",
    "lfloor" to "⌊", "rfloor" to "⌋", "quad" to "  ", "qquad" to "    ",
    "degree" to "°", "circ" to "∘", "bullet" to "•", "star" to "⋆",
    "ell" to "ℓ", "hbar" to "ℏ", "Re" to "ℜ", "Im" to "ℑ",
)

private val BLACKBOARD_BOLD: Map<Char, String> = mapOf(
    'R' to "ℝ", 'N' to "ℕ", 'Z' to "ℤ", 'Q' to "ℚ", 'C' to "ℂ", 'E' to "𝔼", 'P' to "ℙ",
)

fun parseMathLatex(latex: String): List<MathNode> = MathParser(latex.trim()).parseList(stopChar = null)

private class MathParser(private val src: String) {
    private var pos = 0

    fun parseList(stopChar: Char?): List<MathNode> {
        val out = ArrayList<MathNode>()
        while (pos < src.length) {
            val c = src[pos]
            if (stopChar != null && c == stopChar) {
                pos++
                break
            }
            if (c.isWhitespace()) {
                pos++
                continue
            }
            if (c == '_' || c == '^') {
                val base = if (out.isNotEmpty()) out.removeAt(out.lastIndex) else MathNode.Plain("")
                out.add(readScripts(base))
                continue
            }
            val atom = readAtom() ?: continue
            if (pos < src.length && (src[pos] == '_' || src[pos] == '^')) {
                out.add(readScripts(atom))
            } else {
                out.add(atom)
            }
        }
        return out
    }

    private fun skipSpaces() {
        while (pos < src.length && src[pos].isWhitespace()) pos++
    }

    private fun readScripts(base: MathNode): MathNode {
        var sub: List<MathNode>? = null
        var sup: List<MathNode>? = null
        while (pos < src.length) {
            skipSpaces()
            if (pos >= src.length) break
            when (src[pos]) {
                '_' -> {
                    pos++
                    sub = readGroupOrSingleAtom()
                }
                '^' -> {
                    pos++
                    sup = readGroupOrSingleAtom()
                }
                else -> break
            }
        }
        return MathNode.Script(base = base, sub = sub, sup = sup)
    }

    private fun readGroupOrSingleAtom(): List<MathNode> {
        skipSpaces()
        if (pos >= src.length) return emptyList()
        if (src[pos] == '{') {
            pos++
            return parseList(stopChar = '}')
        }
        val single = readAtom()
        return if (single != null) listOf(single) else emptyList()
    }

    private fun readRawBraceText(): String {
        skipSpaces()
        if (pos >= src.length) return ""
        if (src[pos] != '{') {
            val ch = src[pos]
            pos++
            return ch.toString()
        }
        pos++ // '{'
        var depth = 1
        val sb = StringBuilder()
        while (pos < src.length && depth > 0) {
            val ch = src[pos++]
            when (ch) {
                '{' -> {
                    depth++
                    sb.append(ch)
                }
                '}' -> {
                    depth--
                    if (depth > 0) sb.append(ch)
                }
                else -> sb.append(ch)
            }
        }
        return sb.toString()
    }

    private fun readOptionalBracketGroup(): List<MathNode>? {
        skipSpaces()
        if (pos >= src.length || src[pos] != '[') return null
        pos++ // '['
        return parseList(stopChar = ']')
    }

    private fun readAtom(): MathNode? {
        skipSpaces()
        if (pos >= src.length) return null
        val ch = src[pos]
        if (ch == '{') {
            pos++
            return MathNode.Group(parseList(stopChar = '}'))
        }
        if (ch == '\\') {
            pos++
            if (pos >= src.length) return MathNode.Plain("\\")
            val next = src[pos]
            if (!next.isLetter()) {
                pos++
                return when (next) {
                    ',', ';', ':' -> MathNode.Plain(" ")
                    '!' -> MathNode.Plain("")
                    '{', '}', '$', '%', '&', '_', '#' -> MathNode.Plain(next.toString())
                    ' ' -> MathNode.Plain(" ")
                    else -> MathNode.Plain(next.toString())
                }
            }
            val startCmd = pos
            while (pos < src.length && src[pos].isLetter()) pos++
            val cmd = src.substring(startCmd, pos)
            return when (cmd) {
                "frac", "dfrac", "tfrac" -> {
                    val num = readGroupOrSingleAtom()
                    val den = readGroupOrSingleAtom()
                    MathNode.Fraction(num, den)
                }
                "sqrt" -> {
                    val deg = readOptionalBracketGroup()
                    val rad = readGroupOrSingleAtom()
                    MathNode.Sqrt(rad, deg)
                }
                "text", "textrm", "mathrm", "operatorname" -> {
                    MathNode.Plain(readRawBraceText(), italic = false)
                }
                "textbf", "mathbf", "boldsymbol" -> {
                    MathNode.Plain(readRawBraceText(), italic = false, bold = true)
                }
                "textit", "mathit" -> {
                    MathNode.Plain(readRawBraceText(), italic = true)
                }
                "mathtt" -> {
                    MathNode.Plain(readRawBraceText(), mono = true)
                }
                "mathbb" -> {
                    val inner = readRawBraceText()
                    val mapped = inner.map { BLACKBOARD_BOLD[it] ?: it.toString() }.joinToString("")
                    MathNode.Plain(mapped, bold = true)
                }
                "left", "right", "bigl", "bigr", "Bigl", "Bigr", "displaystyle", "textstyle" -> {
                    readAtom()
                }
                in KNOWN_MATH_FUNCS -> MathNode.Plain(cmd, italic = false)
                else -> {
                    val sym = LATEX_SYMBOLS[cmd]
                    MathNode.Plain(sym ?: cmd, italic = false)
                }
            }
        }
        pos++
        return when {
            ch.isLetter() -> MathNode.Plain(ch.toString(), italic = true)
            ch in "+-=<>*/" -> MathNode.Plain(" $ch ", italic = false)
            else -> MathNode.Plain(ch.toString(), italic = false)
        }
    }
}

internal fun AnnotatedString.Builder.appendMathNodesAsAnnotated(
    nodes: List<MathNode>,
    baseFontSizeSp: Float,
    color: Color,
    shiftMultiplier: Float = 0f,
) {
    val shift = if (shiftMultiplier == 0f) BaselineShift.None else BaselineShift(shiftMultiplier)
    for (node in nodes) {
        when (node) {
            is MathNode.Plain -> {
                withStyle(
                    SpanStyle(
                        fontFamily = if (node.mono) GeistMono else Geist,
                        fontStyle = if (node.italic) FontStyle.Italic else FontStyle.Normal,
                        fontWeight = if (node.bold) FontWeight.W700 else FontWeight.W500,
                        fontSize = baseFontSizeSp.sp,
                        color = color,
                        baselineShift = shift,
                    )
                ) {
                    append(node.text)
                }
            }
            is MathNode.Group -> appendMathNodesAsAnnotated(node.children, baseFontSizeSp, color, shiftMultiplier)
            is MathNode.Script -> {
                appendMathNodesAsAnnotated(listOf(node.base), baseFontSizeSp, color, shiftMultiplier)
                node.sub?.let {
                    appendMathNodesAsAnnotated(it, baseFontSizeSp * 0.74f, color, shiftMultiplier - 0.24f)
                }
                node.sup?.let {
                    appendMathNodesAsAnnotated(it, baseFontSizeSp * 0.74f, color, shiftMultiplier + 0.34f)
                }
            }
            is MathNode.Sqrt -> {
                node.degree?.let {
                    appendMathNodesAsAnnotated(it, baseFontSizeSp * 0.68f, color, shiftMultiplier + 0.36f)
                }
                withStyle(SpanStyle(fontSize = baseFontSizeSp.sp, color = color, baselineShift = shift)) {
                    append("√(")
                }
                appendMathNodesAsAnnotated(node.radicand, baseFontSizeSp, color, shiftMultiplier)
                withStyle(SpanStyle(fontSize = baseFontSizeSp.sp, color = color, baselineShift = shift)) {
                    append(")")
                }
            }
            is MathNode.Fraction -> {
                withStyle(SpanStyle(fontSize = baseFontSizeSp.sp, color = color, baselineShift = shift)) {
                    append("(")
                }
                appendMathNodesAsAnnotated(node.num, baseFontSizeSp * 0.88f, color, shiftMultiplier)
                withStyle(SpanStyle(fontSize = baseFontSizeSp.sp, color = color, baselineShift = shift)) {
                    append(")/(")
                }
                appendMathNodesAsAnnotated(node.den, baseFontSizeSp * 0.88f, color, shiftMultiplier)
                withStyle(SpanStyle(fontSize = baseFontSizeSp.sp, color = color, baselineShift = shift)) {
                    append(")")
                }
            }
        }
    }
}

@Composable
fun MathExpressionView(
    nodes: List<MathNode>,
    fontSize: TextUnit,
    color: Color,
    modifier: Modifier = Modifier,
) {
    if (nodes.none { it.requiresComposableLayout() }) {
        val annotated = remember(nodes, fontSize, color) {
            buildAnnotatedString {
                appendMathNodesAsAnnotated(nodes, fontSize.value, color)
            }
        }
        Text(text = annotated, modifier = modifier)
        return
    }

    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(1.dp),
    ) {
        for (node in nodes) {
            MathSingleNodeView(node, fontSize, color)
        }
    }
}

@Composable
private fun MathSingleNodeView(
    node: MathNode,
    fontSize: TextUnit,
    color: Color,
) {
    when (node) {
        is MathNode.Plain, is MathNode.Group -> {
            val list = if (node is MathNode.Group) node.children else listOf(node)
            if (list.any { it.requiresComposableLayout() }) {
                MathExpressionView(list, fontSize, color)
            } else {
                val annotated = remember(list, fontSize, color) {
                    buildAnnotatedString { appendMathNodesAsAnnotated(list, fontSize.value, color) }
                }
                Text(text = annotated)
            }
        }
        is MathNode.Fraction -> {
            val childSize = (fontSize.value * 0.84f).coerceAtLeast(10.5f).sp
            Column(
                modifier = Modifier
                    .width(IntrinsicSize.Max)
                    .padding(horizontal = 3.dp, vertical = 1.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(modifier = Modifier.padding(horizontal = 2.dp), contentAlignment = Alignment.Center) {
                    MathExpressionView(node.num, childSize, color)
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(1.2.dp)
                        .background(color.copy(alpha = 0.85f)),
                )
                Box(modifier = Modifier.padding(horizontal = 2.dp), contentAlignment = Alignment.Center) {
                    MathExpressionView(node.den, childSize, color)
                }
            }
        }
        is MathNode.Sqrt -> {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (!node.degree.isNullOrEmpty()) {
                    Box(modifier = Modifier.padding(bottom = 6.dp)) {
                        MathExpressionView(node.degree, (fontSize.value * 0.65f).sp, color)
                    }
                }
                Text(
                    text = "√",
                    style = TextStyle(
                        fontFamily = Geist,
                        fontWeight = FontWeight.W600,
                        fontSize = (fontSize.value * 1.12f).sp,
                        color = color,
                    ),
                )
                Box(
                    modifier = Modifier
                        .drawBehind {
                            val y = 1.dp.toPx()
                            drawLine(
                                color = color.copy(alpha = 0.85f),
                                start = Offset(0f, y),
                                end = Offset(size.width, y),
                                strokeWidth = 1.1.dp.toPx(),
                            )
                        }
                        .padding(top = 2.dp, start = 2.dp, end = 2.dp),
                ) {
                    MathExpressionView(node.radicand, fontSize, color)
                }
            }
        }
        is MathNode.Script -> {
            if (!node.requiresComposableLayout()) {
                val annotated = remember(node, fontSize, color) {
                    buildAnnotatedString { appendMathNodesAsAnnotated(listOf(node), fontSize.value, color) }
                }
                Text(text = annotated)
            } else {
                val scriptSize = (fontSize.value * 0.72f).coerceAtLeast(9.5f).sp
                Row(verticalAlignment = Alignment.CenterVertically) {
                    MathSingleNodeView(node.base, fontSize, color)
                    Column(verticalArrangement = Arrangement.Center) {
                        if (!node.sup.isNullOrEmpty()) {
                            MathExpressionView(node.sup, scriptSize, color)
                        }
                        if (!node.sub.isNullOrEmpty()) {
                            MathExpressionView(node.sub, scriptSize, color)
                        }
                    }
                }
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────────
// 4. Inline Markdown + Math Tokenizer
// ─────────────────────────────────────────────────────────────────────

sealed interface InlineSegment {
    data class StyledText(val text: AnnotatedString) : InlineSegment
    data class LayoutMath(val nodes: List<MathNode>) : InlineSegment
}

private sealed interface RawInlineToken {
    data class TextSpan(
        val content: String,
        val bold: Boolean = false,
        val italic: Boolean = false,
        val strike: Boolean = false,
        val code: Boolean = false,
        val isLink: Boolean = false,
    ) : RawInlineToken
    data class InlineMath(val latex: String) : RawInlineToken
}

private fun tokenizeInline(
    src: String,
    bold: Boolean = false,
    italic: Boolean = false,
    strike: Boolean = false,
): List<RawInlineToken> {
    val out = ArrayList<RawInlineToken>()
    val buf = StringBuilder()
    var i = 0

    fun flushBuf() {
        if (buf.isNotEmpty()) {
            out.add(RawInlineToken.TextSpan(buf.toString(), bold = bold, italic = italic, strike = strike))
            buf.setLength(0)
        }
    }

    while (i < src.length) {
        val ch = src[i]

        // Escaped character (e.g. \$)
        if (ch == '\\' && i + 1 < src.length) {
            val next = src[i + 1]
            if (next == '(') {
                val end = src.indexOf("\\)", i + 2)
                if (end > i + 2) {
                    flushBuf()
                    out.add(RawInlineToken.InlineMath(src.substring(i + 2, end)))
                    i = end + 2
                    continue
                }
            }
            if (next == '[') {
                val end = src.indexOf("\\]", i + 2)
                if (end > i + 2) {
                    flushBuf()
                    out.add(RawInlineToken.InlineMath(src.substring(i + 2, end)))
                    i = end + 2
                    continue
                }
            }
            if (next in "\\`$*_[]{}()") {
                buf.append(next)
                i += 2
                continue
            }
        }

        // Inline code `...`
        if (ch == '`') {
            val end = src.indexOf('`', i + 1)
            if (end > i) {
                flushBuf()
                out.add(RawInlineToken.TextSpan(src.substring(i + 1, end), code = true))
                i = end + 1
                continue
            }
        }

        // Display math inline $$...$$
        if (ch == '$' && i + 1 < src.length && src[i + 1] == '$') {
            val end = src.indexOf("$$", i + 2)
            if (end > i + 2) {
                flushBuf()
                out.add(RawInlineToken.InlineMath(src.substring(i + 2, end)))
                i = end + 2
                continue
            }
        }

        // Inline math $...$ (Pandoc/GFM rules to avoid currency false-positives)
        if (ch == '$') {
            val closeIdx = findClosingInlineDollar(src, i)
            if (closeIdx > i + 1) {
                flushBuf()
                out.add(RawInlineToken.InlineMath(src.substring(i + 1, closeIdx)))
                i = closeIdx + 1
                continue
            }
        }

        // Bold **...**
        if ((src.startsWith("**", i) || src.startsWith("__", i)) && i + 2 < src.length) {
            val delim = src.substring(i, i + 2)
            val end = src.indexOf(delim, i + 2)
            if (end > i + 2) {
                flushBuf()
                out.addAll(tokenizeInline(src.substring(i + 2, end), bold = true, italic = italic, strike = strike))
                i = end + 2
                continue
            }
        }

        // Strikethrough ~~...~~
        if (src.startsWith("~~", i) && i + 2 < src.length) {
            val end = src.indexOf("~~", i + 2)
            if (end > i + 2) {
                flushBuf()
                out.addAll(tokenizeInline(src.substring(i + 2, end), bold = bold, italic = italic, strike = true))
                i = end + 2
                continue
            }
        }

        // Italic *...*
        if (ch == '*' && i + 1 < src.length && !src[i + 1].isWhitespace()) {
            val end = src.indexOf('*', i + 1)
            if (end > i + 1 && !src[end - 1].isWhitespace()) {
                flushBuf()
                out.addAll(tokenizeInline(src.substring(i + 1, end), bold = bold, italic = true, strike = strike))
                i = end + 1
                continue
            }
        }

        // Link [label](url)
        if (ch == '[') {
            val closeBracket = src.indexOf(']', i + 1)
            if (closeBracket > i && closeBracket + 1 < src.length && src[closeBracket + 1] == '(') {
                val closeParen = src.indexOf(')', closeBracket + 2)
                if (closeParen > closeBracket + 1) {
                    flushBuf()
                    val label = src.substring(i + 1, closeBracket)
                    out.add(RawInlineToken.TextSpan(label, bold = bold, italic = italic, isLink = true))
                    i = closeParen + 1
                    continue
                }
            }
        }

        buf.append(ch)
        i++
    }
    flushBuf()
    return out
}

private fun findClosingInlineDollar(src: String, openIdx: Int): Int {
    if (openIdx + 1 >= src.length) return -1
    val afterOpen = src[openIdx + 1]
    if (afterOpen.isWhitespace() || afterOpen == '$') return -1
    var k = openIdx + 1
    while (k < src.length) {
        val c = src[k]
        if (c == '\n') return -1
        if (c == '\\') {
            k += 2
            continue
        }
        if (c == '$') {
            val beforeClose = src[k - 1]
            val afterClose = src.getOrNull(k + 1)
            val followedByDigit = afterClose != null && afterClose.isDigit()
            if (!beforeClose.isWhitespace() && !followedByDigit) {
                return k
            }
        }
        k++
    }
    return -1
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun RichInlineText(
    raw: String,
    color: Color,
    codeBg: Color,
    accentColor: Color,
    fontSize: TextUnit = 14.sp,
    lineHeight: TextUnit = 20.sp,
    fontWeight: FontWeight = FontWeight.W400,
    textAlign: TextAlign = TextAlign.Start,
    modifier: Modifier = Modifier,
) {
    val segments = remember(raw, color, codeBg, accentColor, fontSize, fontWeight) {
        val tokens = tokenizeInline(raw)
        val built = ArrayList<InlineSegment>()
        var builder = AnnotatedString.Builder()
        var hasBuffered = false

        fun flushAnnotated() {
            if (hasBuffered) {
                built.add(InlineSegment.StyledText(builder.toAnnotatedString()))
                builder = AnnotatedString.Builder()
                hasBuffered = false
            }
        }

        for (tok in tokens) {
            when (tok) {
                is RawInlineToken.TextSpan -> {
                    hasBuffered = true
                    if (tok.code) {
                        builder.withStyle(
                            SpanStyle(
                                fontFamily = GeistMono,
                                fontWeight = FontWeight.W500,
                                fontSize = (fontSize.value * 0.88f).sp,
                                color = accentColor,
                                background = codeBg,
                            )
                        ) {
                            append(" ${tok.content} ")
                        }
                    } else {
                        builder.withStyle(
                            SpanStyle(
                                fontFamily = Geist,
                                fontWeight = if (tok.bold) FontWeight.W700 else fontWeight,
                                fontStyle = if (tok.italic) FontStyle.Italic else FontStyle.Normal,
                                textDecoration = when {
                                    tok.isLink -> TextDecoration.Underline
                                    tok.strike -> TextDecoration.LineThrough
                                    else -> TextDecoration.None
                                },
                                fontSize = fontSize,
                                color = if (tok.isLink) accentColor else color,
                            )
                        ) {
                            append(tok.content)
                        }
                    }
                }
                is RawInlineToken.InlineMath -> {
                    val mathNodes = parseMathLatex(tok.latex)
                    if (mathNodes.any { it.requiresComposableLayout() }) {
                        flushAnnotated()
                        built.add(InlineSegment.LayoutMath(mathNodes))
                    } else {
                        hasBuffered = true
                        builder.appendMathNodesAsAnnotated(mathNodes, fontSize.value, color)
                    }
                }
            }
        }
        flushAnnotated()
        built
    }

    if (segments.size == 1 && segments[0] is InlineSegment.StyledText) {
        Text(
            text = (segments[0] as InlineSegment.StyledText).text,
            style = TextStyle(
                fontFamily = Geist,
                fontSize = fontSize,
                lineHeight = lineHeight,
                fontWeight = fontWeight,
                color = color,
                textAlign = textAlign,
            ),
            modifier = modifier,
        )
    } else if (segments.isNotEmpty()) {
        FlowRow(
            modifier = modifier,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalArrangement = Arrangement.Center,
        ) {
            for (seg in segments) {
                when (seg) {
                    is InlineSegment.StyledText -> Text(
                        text = seg.text,
                        style = TextStyle(
                            fontFamily = Geist,
                            fontSize = fontSize,
                            lineHeight = lineHeight,
                            fontWeight = fontWeight,
                            color = color,
                        ),
                        modifier = Modifier.align(Alignment.CenterVertically),
                    )
                    is InlineSegment.LayoutMath -> MathExpressionView(
                        nodes = seg.nodes,
                        fontSize = fontSize,
                        color = color,
                        modifier = Modifier.align(Alignment.CenterVertically),
                    )
                }
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────────
// 5. Mermaid Flowchart & Sequence Diagram Parser + Canvas Renderer
// ─────────────────────────────────────────────────────────────────────

enum class FlowDirection { TD, LR }
enum class FlowNodeShape { RECT, ROUND, DIAMOND, CIRCLE }
enum class FlowEdgeStyle { SOLID, DASHED, THICK }

data class FlowNode(
    val id: String,
    val label: String,
    val shape: FlowNodeShape = FlowNodeShape.ROUND,
)

data class FlowEdge(
    val from: String,
    val to: String,
    val label: String? = null,
    val style: FlowEdgeStyle = FlowEdgeStyle.SOLID,
    val directed: Boolean = true,
)

sealed interface ParsedMermaid {
    data class Flowchart(
        val direction: FlowDirection,
        val nodes: List<FlowNode>,
        val edges: List<FlowEdge>,
    ) : ParsedMermaid

    data class Sequence(
        val participants: List<Pair<String, String>>,
        val messages: List<SeqMessage>,
    ) : ParsedMermaid
}

data class SeqMessage(
    val from: String,
    val to: String,
    val text: String,
    val dashed: Boolean,
)

fun parseMermaidDiagram(source: String): ParsedMermaid? {
    val lines = source.lines()
        .map { it.trim() }
        .filter { it.isNotEmpty() && !it.startsWith("%%") }
    if (lines.isEmpty()) return null

    val header = lines.first()
    if (header.startsWith("sequenceDiagram", ignoreCase = true)) {
        return parseSequenceDiagram(lines.drop(1))
    }

    val dir = if (header.contains(Regex("\\b(LR|RL)\\b", RegexOption.IGNORE_CASE))) {
        FlowDirection.LR
    } else {
        FlowDirection.TD
    }
    val bodyLines = if (header.startsWith("graph ", ignoreCase = true) ||
        header.startsWith("flowchart ", ignoreCase = true) ||
        header.equals("graph", ignoreCase = true) ||
        header.equals("flowchart", ignoreCase = true)) {
        lines.drop(1)
    } else {
        lines
    }
    return parseFlowchart(dir, bodyLines)
}

private val SEQ_PARTICIPANT_REGEX = Regex("^(?:participant|actor)\\s+([^\\s]+)(?:\\s+as\\s+(.+))?$", RegexOption.IGNORE_CASE)
private val SEQ_MSG_REGEX = Regex("^([^-:\\s]+)\\s*(--?>>?|--?\\)|--?x|->|-->)\\s*([^-:\\s]+)\\s*:\\s*(.*)$")

private fun parseSequenceDiagram(lines: List<String>): ParsedMermaid.Sequence? {
    val participants = LinkedHashMap<String, String>()
    val messages = ArrayList<SeqMessage>()

    for (raw in lines) {
        if (raw.startsWith("autonumber", true) || raw.startsWith("activate ", true) ||
            raw.startsWith("deactivate ", true) || raw.equals("end", true) ||
            raw.startsWith("loop ", true) || raw.startsWith("alt ", true) ||
            raw.startsWith("else", true) || raw.startsWith("opt ", true)) continue

        SEQ_PARTICIPANT_REGEX.matchEntire(raw)?.let { m ->
            val id = m.groupValues[1].trim()
            val alias = m.groupValues[2].trim().removeSurrounding("\"").ifEmpty { id }
            participants[id] = alias
            continue
        }

        SEQ_MSG_REGEX.matchEntire(raw)?.let { m ->
            val from = m.groupValues[1].trim()
            val arrow = m.groupValues[2].trim()
            val to = m.groupValues[3].trim()
            val msg = m.groupValues[4].trim()
            participants.putIfAbsent(from, from)
            participants.putIfAbsent(to, to)
            messages.add(SeqMessage(from, to, msg, dashed = arrow.startsWith("--")))
        }
    }
    if (participants.isEmpty()) return null
    return ParsedMermaid.Sequence(participants.entries.map { it.key to it.value }, messages)
}

private val EDGE_SPLIT_REGEX = Regex(
    """\s*(-->\s*\|[^|]*\||-\.->\s*\|[^|]*\||==>\s*\|[^|]*\||--\s+[^-]+\s+-->|-\.\s+[^.]+\s+\.->|-->|-\.->|==>|---)\s*"""
)

private fun parseFlowchart(direction: FlowDirection, lines: List<String>): ParsedMermaid.Flowchart? {
    val nodeMap = LinkedHashMap<String, FlowNode>()
    val edges = ArrayList<FlowEdge>()

    fun upsertNode(token: String): String? {
        val parsed = parseFlowNodeToken(token) ?: return null
        val existing = nodeMap[parsed.id]
        if (existing == null || (existing.label == existing.id && parsed.label != parsed.id)) {
            nodeMap[parsed.id] = parsed
        }
        return parsed.id
    }

    for (raw in lines) {
        val cleaned = raw.removeSuffix(";")
        if (cleaned.startsWith("subgraph", true) || cleaned.equals("end", true) ||
            cleaned.startsWith("classDef ", true) || cleaned.startsWith("class ", true) ||
            cleaned.startsWith("style ", true) || cleaned.startsWith("linkStyle ", true) ||
            cleaned.startsWith("direction ", true) || cleaned.startsWith("click ", true)) {
            continue
        }

        val matches = EDGE_SPLIT_REGEX.findAll(cleaned).toList()
        if (matches.isEmpty()) {
            upsertNode(cleaned)
            continue
        }

        val nodeTokens = ArrayList<String>()
        var cursor = 0
        for (m in matches) {
            nodeTokens.add(cleaned.substring(cursor, m.range.first).trim())
            cursor = m.range.last + 1
        }
        nodeTokens.add(cleaned.substring(cursor).trim())

        for (idx in matches.indices) {
            val leftRaw = nodeTokens[idx]
            val rightRaw = nodeTokens[idx + 1]
            val fromId = upsertNode(leftRaw) ?: continue
            val toId = upsertNode(rightRaw) ?: continue
            val op = matches[idx].value.trim()
            val (style, directed, label) = parseEdgeOp(op)
            edges.add(FlowEdge(from = fromId, to = toId, label = label, style = style, directed = directed))
        }
    }

    if (nodeMap.isEmpty()) return null
    return ParsedMermaid.Flowchart(direction, nodeMap.values.toList(), edges)
}

private fun parseFlowNodeToken(raw: String): FlowNode? {
    var t = raw.trim()
    if (t.isEmpty()) return null
    // Strip :::class suffix if present
    val classIdx = t.indexOf(":::")
    if (classIdx > 0) t = t.substring(0, classIdx).trim()

    var idEnd = 0
    while (idEnd < t.length && (t[idEnd].isLetterOrDigit() || t[idEnd] == '_' || t[idEnd] == '-')) {
        idEnd++
    }
    if (idEnd == 0) return null
    val id = t.substring(0, idEnd)
    val rest = t.substring(idEnd).trim()
    if (rest.isEmpty()) return FlowNode(id = id, label = id)

    fun cleanLabel(s: String): String = s.trim().removeSurrounding("\"").removeSurrounding("'").trim().ifEmpty { id }

    return when {
        rest.startsWith("((") && rest.endsWith("))") ->
            FlowNode(id, cleanLabel(rest.substring(2, rest.length - 2)), FlowNodeShape.CIRCLE)
        rest.startsWith("([") && rest.endsWith("])") ->
            FlowNode(id, cleanLabel(rest.substring(2, rest.length - 2)), FlowNodeShape.ROUND)
        rest.startsWith("{") && rest.endsWith("}") ->
            FlowNode(id, cleanLabel(rest.substring(1, rest.length - 1)), FlowNodeShape.DIAMOND)
        rest.startsWith("(") && rest.endsWith(")") ->
            FlowNode(id, cleanLabel(rest.substring(1, rest.length - 1)), FlowNodeShape.ROUND)
        rest.startsWith("[") && rest.endsWith("]") ->
            FlowNode(id, cleanLabel(rest.substring(1, rest.length - 1)), FlowNodeShape.RECT)
        else -> FlowNode(id, id)
    }
}

private fun parseEdgeOp(op: String): Triple<FlowEdgeStyle, Boolean, String?> {
    var label: String? = null
    if (op.contains('|')) {
        val first = op.indexOf('|')
        val last = op.lastIndexOf('|')
        if (last > first) {
            label = op.substring(first + 1, last).trim().removeSurrounding("\"").takeIf { it.isNotEmpty() }
        }
    } else if (op.startsWith("-- ") && op.endsWith("-->")) {
        label = op.removePrefix("--").removeSuffix("-->").trim().removeSurrounding("\"").takeIf { it.isNotEmpty() }
    } else if (op.startsWith("-. ") && op.endsWith(".->")) {
        label = op.removePrefix("-.").removeSuffix(".->").trim().removeSurrounding("\"").takeIf { it.isNotEmpty() }
    }
    val style = when {
        op.contains("-.") -> FlowEdgeStyle.DASHED
        op.contains("==") -> FlowEdgeStyle.THICK
        else -> FlowEdgeStyle.SOLID
    }
    val directed = op.contains('>')
    return Triple(style, directed, label)
}

@Composable
private fun MermaidDiagramCard(source: String) {
    val mesh = MeshTheme.colors
    val parsed = remember(source) { parseMermaidDiagram(source) }
    if (parsed == null) {
        CodeBlockCard(language = "mermaid", code = source)
        return
    }

    val badgeLabel = when (parsed) {
        is ParsedMermaid.Flowchart -> stringResource(R.string.md_diagram_mermaid)
        is ParsedMermaid.Sequence -> stringResource(R.string.md_diagram_sequence)
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(if (mesh.isDark) Color(0xCC0B1526) else Color(0xF0F4F9FF))
            .border(1.dp, mesh.outline, RoundedCornerShape(14.dp))
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            MeshChip(text = badgeLabel, tone = ChipTone.LIME, mono = true)
            Spacer(Modifier.weight(1f))
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            contentAlignment = Alignment.Center,
        ) {
            when (parsed) {
                is ParsedMermaid.Flowchart -> FlowchartCanvas(parsed)
                is ParsedMermaid.Sequence -> SequenceCanvas(parsed)
            }
        }
    }
}

@Composable
private fun FlowchartCanvas(diagram: ParsedMermaid.Flowchart) {
    val mesh = MeshTheme.colors
    val measurer = rememberTextMeasurer()

    // Compute topological layers
    val layers = remember(diagram) { computeFlowLayers(diagram.nodes, diagram.edges) }
    val maxPerLayer = layers.maxOfOrNull { it.size }?.coerceAtLeast(1) ?: 1
    val layerCount = layers.size.coerceAtLeast(1)

    val isLr = diagram.direction == FlowDirection.LR
    val nodeW = 124.dp
    val nodeH = 40.dp
    val colGap = 44.dp
    val rowGap = 38.dp

    val canvasW = if (isLr) {
        (nodeW + colGap) * layerCount - colGap + 24.dp
    } else {
        ((nodeW + 20.dp) * maxPerLayer).coerceAtLeast(240.dp)
    }
    val canvasH = if (isLr) {
        ((nodeH + 22.dp) * maxPerLayer).coerceAtLeast(96.dp)
    } else {
        (nodeH + rowGap) * layerCount - rowGap + 24.dp
    }

    val nodeFill = if (mesh.isDark) Color(0xFF13233B) else Color.White
    val nodeStroke = mesh.accent
    val edgeColor = if (mesh.isDark) Color(0xFF64748B) else Color(0xFF475569)
    val labelBg = if (mesh.isDark) Color(0xE60E1829) else Color(0xEBFFFFFF)
    val textColor = mesh.textPrimary
    val subTextColor = mesh.textSecondary

    val nodeLabelStyle = TextStyle(
        fontFamily = Geist,
        fontWeight = FontWeight.W600,
        fontSize = 11.5.sp,
        color = textColor,
    )
    val edgeLabelStyle = TextStyle(
        fontFamily = GeistMono,
        fontWeight = FontWeight.W500,
        fontSize = 9.5.sp,
        color = subTextColor,
    )

    Canvas(modifier = Modifier.size(canvasW, canvasH)) {
        val nw = nodeW.toPx()
        val nh = nodeH.toPx()
        val centers = HashMap<String, Offset>()

        layers.forEachIndexed { layerIdx, layerNodes ->
            val count = layerNodes.size.coerceAtLeast(1)
            layerNodes.forEachIndexed { itemIdx, node ->
                val cx: Float
                val cy: Float
                if (isLr) {
                    cx = 12.dp.toPx() + nw / 2f + layerIdx * (nw + colGap.toPx())
                    val slotH = size.height / count
                    cy = slotH * (itemIdx + 0.5f)
                } else {
                    val slotW = size.width / count
                    cx = slotW * (itemIdx + 0.5f)
                    cy = 12.dp.toPx() + nh / 2f + layerIdx * (nh + rowGap.toPx())
                }
                centers[node.id] = Offset(cx, cy)
            }
        }

        // 1) Draw edges
        for (edge in diagram.edges) {
            val fromCenter = centers[edge.from] ?: continue
            val toCenter = centers[edge.to] ?: continue
            val start = if (isLr) {
                Offset(fromCenter.x + nw / 2f, fromCenter.y)
            } else {
                Offset(fromCenter.x, fromCenter.y + nh / 2f)
            }
            val end = if (isLr) {
                Offset(toCenter.x - nw / 2f, toCenter.y)
            } else {
                Offset(toCenter.x, toCenter.y - nh / 2f)
            }

            val path = Path().apply {
                moveTo(start.x, start.y)
                if (isLr) {
                    val midX = (start.x + end.x) / 2f
                    cubicTo(midX, start.y, midX, end.y, end.x, end.y)
                } else {
                    val midY = (start.y + end.y) / 2f
                    cubicTo(start.x, midY, end.x, midY, end.x, end.y)
                }
            }
            val strokeW = if (edge.style == FlowEdgeStyle.THICK) 2.4.dp.toPx() else 1.4.dp.toPx()
            val dash = if (edge.style == FlowEdgeStyle.DASHED) {
                PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx()))
            } else null

            drawPath(
                path = path,
                color = edgeColor,
                style = Stroke(width = strokeW, pathEffect = dash),
            )
            if (edge.directed) {
                val angle = if (isLr) {
                    atan2(end.y - start.y, (end.x - start.x).coerceAtLeast(1f)) * 0.25f
                } else {
                    (Math.PI / 2.0).toFloat()
                }
                drawArrowHead(end, angle, edgeColor, 6.5.dp.toPx())
            }
            if (!edge.label.isNullOrBlank()) {
                val mid = Offset((start.x + end.x) / 2f, (start.y + end.y) / 2f)
                val layout = measurer.measure(edge.label.take(18), style = edgeLabelStyle, maxLines = 1)
                val pw = layout.size.width + 10.dp.toPx()
                val ph = layout.size.height + 4.dp.toPx()
                drawRoundRect(
                    color = labelBg,
                    topLeft = Offset(mid.x - pw / 2f, mid.y - ph / 2f),
                    size = Size(pw, ph),
                    cornerRadius = CornerRadius(6.dp.toPx()),
                )
                drawText(
                    textLayoutResult = layout,
                    topLeft = Offset(mid.x - layout.size.width / 2f, mid.y - layout.size.height / 2f),
                )
            }
        }

        // 2) Draw nodes
        for (node in diagram.nodes) {
            val c = centers[node.id] ?: continue
            val topLeft = Offset(c.x - nw / 2f, c.y - nh / 2f)
            when (node.shape) {
                FlowNodeShape.DIAMOND -> {
                    val dPath = Path().apply {
                        moveTo(c.x, c.y - nh * 0.6f)
                        lineTo(c.x + nw * 0.56f, c.y)
                        lineTo(c.x, c.y + nh * 0.6f)
                        lineTo(c.x - nw * 0.56f, c.y)
                        close()
                    }
                    drawPath(dPath, color = nodeFill)
                    drawPath(dPath, color = nodeStroke, style = Stroke(width = 1.3.dp.toPx()))
                }
                FlowNodeShape.CIRCLE -> {
                    val r = max(nh * 0.55f, 22.dp.toPx())
                    drawCircle(color = nodeFill, radius = r, center = c)
                    drawCircle(color = nodeStroke, radius = r, center = c, style = Stroke(width = 1.3.dp.toPx()))
                }
                FlowNodeShape.ROUND -> {
                    drawRoundRect(
                        color = nodeFill,
                        topLeft = topLeft,
                        size = Size(nw, nh),
                        cornerRadius = CornerRadius(nh / 2f),
                    )
                    drawRoundRect(
                        color = nodeStroke,
                        topLeft = topLeft,
                        size = Size(nw, nh),
                        cornerRadius = CornerRadius(nh / 2f),
                        style = Stroke(width = 1.3.dp.toPx()),
                    )
                }
                FlowNodeShape.RECT -> {
                    drawRoundRect(
                        color = nodeFill,
                        topLeft = topLeft,
                        size = Size(nw, nh),
                        cornerRadius = CornerRadius(10.dp.toPx()),
                    )
                    drawRoundRect(
                        color = nodeStroke,
                        topLeft = topLeft,
                        size = Size(nw, nh),
                        cornerRadius = CornerRadius(10.dp.toPx()),
                        style = Stroke(width = 1.3.dp.toPx()),
                    )
                }
            }
            val textLayout = measurer.measure(
                text = node.label,
                style = nodeLabelStyle,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                constraints = androidx.compose.ui.unit.Constraints(maxWidth = (nw - 14.dp.toPx()).toInt().coerceAtLeast(24)),
            )
            drawText(
                textLayoutResult = textLayout,
                topLeft = Offset(c.x - textLayout.size.width / 2f, c.y - textLayout.size.height / 2f),
            )
        }
    }
}

private fun computeFlowLayers(nodes: List<FlowNode>, edges: List<FlowEdge>): List<List<FlowNode>> {
    if (nodes.isEmpty()) return emptyList()
    val byId = nodes.associateBy { it.id }
    val inDegree = nodes.associate { it.id to 0 }.toMutableMap()
    val adj = nodes.associate { it.id to ArrayList<String>() }
    for (e in edges) {
        if (e.from != e.to && e.from in byId && e.to in byId) {
            adj[e.from]?.add(e.to)
            inDegree[e.to] = (inDegree[e.to] ?: 0) + 1
        }
    }
    val rank = HashMap<String, Int>()
    val queue = ArrayDeque<String>()
    for (n in nodes) {
        if ((inDegree[n.id] ?: 0) == 0) {
            rank[n.id] = 0
            queue.add(n.id)
        }
    }
    if (queue.isEmpty()) {
        rank[nodes.first().id] = 0
        queue.add(nodes.first().id)
    }
    val maxRankCap = nodes.size
    while (queue.isNotEmpty()) {
        val u = queue.removeFirst()
        val r = rank[u] ?: 0
        for (v in adj[u].orEmpty()) {
            val nextR = (r + 1).coerceAtMost(maxRankCap)
            val prevR = rank[v]
            if (prevR == null || (nextR > prevR && (inDegree[v] ?: 0) > 0)) {
                rank[v] = nextR
                inDegree[v] = (inDegree[v] ?: 1) - 1
                queue.add(v)
            }
        }
    }
    for (n in nodes) rank.putIfAbsent(n.id, 0)
    return nodes.groupBy { rank[it.id] ?: 0 }
        .toSortedMap()
        .values
        .map { it.toList() }
}

@Composable
private fun SequenceCanvas(diagram: ParsedMermaid.Sequence) {
    val mesh = MeshTheme.colors
    val measurer = rememberTextMeasurer()
    val count = diagram.participants.size.coerceAtLeast(1)
    val colSpan = 128.dp
    val boxW = 96.dp
    val boxH = 32.dp
    val msgStep = 40.dp

    val canvasW = (colSpan * count).coerceAtLeast(240.dp)
    val canvasH = boxH + 24.dp + msgStep * diagram.messages.size.coerceAtLeast(1) + 20.dp

    val headerFill = if (mesh.isDark) Color(0xFF13233B) else Color.White
    val lifelineColor = mesh.textTertiary.copy(alpha = 0.4f)
    val arrowColor = mesh.accent
    val titleStyle = TextStyle(fontFamily = Geist, fontWeight = FontWeight.W600, fontSize = 11.sp, color = mesh.textPrimary)
    val msgStyle = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W500, fontSize = 9.5.sp, color = mesh.textSecondary)

    Canvas(modifier = Modifier.size(canvasW, canvasH)) {
        val bw = boxW.toPx()
        val bh = boxH.toPx()
        val xByActor = HashMap<String, Float>()

        diagram.participants.forEachIndexed { idx, (id, alias) ->
            val cx = (size.width / count) * (idx + 0.5f)
            xByActor[id] = cx

            // Lifeline
            drawLine(
                color = lifelineColor,
                start = Offset(cx, bh + 8.dp.toPx()),
                end = Offset(cx, size.height - 8.dp.toPx()),
                strokeWidth = 1.dp.toPx(),
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())),
            )

            // Participant pill
            val topLeft = Offset(cx - bw / 2f, 6.dp.toPx())
            drawRoundRect(headerFill, topLeft, Size(bw, bh), CornerRadius(9.dp.toPx()))
            drawRoundRect(arrowColor, topLeft, Size(bw, bh), CornerRadius(9.dp.toPx()), style = Stroke(1.2.dp.toPx()))
            val tl = measurer.measure(
                alias,
                style = titleStyle,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                constraints = androidx.compose.ui.unit.Constraints(maxWidth = (bw - 10.dp.toPx()).toInt().coerceAtLeast(20)),
            )
            drawText(tl, topLeft = Offset(cx - tl.size.width / 2f, 6.dp.toPx() + (bh - tl.size.height) / 2f))
        }

        diagram.messages.forEachIndexed { idx, m ->
            val x1 = xByActor[m.from] ?: return@forEachIndexed
            val x2 = xByActor[m.to] ?: return@forEachIndexed
            val y = bh + 28.dp.toPx() + idx * msgStep.toPx()
            val dash = if (m.dashed) PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())) else null

            if (m.from == m.to) {
                val loopW = 28.dp.toPx()
                val loopH = 14.dp.toPx()
                val p = Path().apply {
                    moveTo(x1, y - 4.dp.toPx())
                    lineTo(x1 + loopW, y - 4.dp.toPx())
                    lineTo(x1 + loopW, y + loopH)
                    lineTo(x1, y + loopH)
                }
                drawPath(p, color = arrowColor, style = Stroke(1.3.dp.toPx(), pathEffect = dash))
                drawArrowHead(Offset(x1, y + loopH), Math.PI.toFloat(), arrowColor, 5.5.dp.toPx())
            } else {
                drawLine(
                    color = arrowColor,
                    start = Offset(x1, y),
                    end = Offset(x2, y),
                    strokeWidth = 1.4.dp.toPx(),
                    pathEffect = dash,
                )
                val angle = if (x2 >= x1) 0f else Math.PI.toFloat()
                drawArrowHead(Offset(x2, y), angle, arrowColor, 6.dp.toPx())
            }

            if (m.text.isNotBlank()) {
                val midX = if (m.from == m.to) x1 + 32.dp.toPx() else (x1 + x2) / 2f
                val ml = measurer.measure(m.text.take(32), style = msgStyle, maxLines = 1)
                drawText(ml, topLeft = Offset(midX - ml.size.width / 2f, y - ml.size.height - 3.dp.toPx()))
            }
        }
    }
}

private fun DrawScope.drawArrowHead(tip: Offset, angleRad: Float, color: Color, sizePx: Float) {
    val spread = 0.48f
    val p1 = Offset(
        tip.x - sizePx * cos(angleRad - spread),
        tip.y - sizePx * sin(angleRad - spread),
    )
    val p2 = Offset(
        tip.x - sizePx * cos(angleRad + spread),
        tip.y - sizePx * sin(angleRad + spread),
    )
    val head = Path().apply {
        moveTo(tip.x, tip.y)
        lineTo(p1.x, p1.y)
        lineTo(p2.x, p2.y)
        close()
    }
    drawPath(head, color = color)
}

// ─────────────────────────────────────────────────────────────────────
// 6. RichMarkdownView & Full-Screen Reader Dialog
// ─────────────────────────────────────────────────────────────────────

@Composable
fun RichMarkdownView(
    markdown: String,
    textColor: Color = MeshTheme.colors.textPrimary,
    secondaryColor: Color = MeshTheme.colors.textSecondary,
    modifier: Modifier = Modifier,
) {
    val mesh = MeshTheme.colors
    val blocks = remember(markdown) { parseMarkdownBlocks(markdown) }
    val codeInlineBg = if (mesh.isDark) Color(0x3338BDF8) else Color(0x1C0284C7)

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        for (block in blocks) {
            when (block) {
                is MdBlock.Heading -> {
                    val (size, weight) = when (block.level) {
                        1 -> 19.sp to FontWeight.W700
                        2 -> 17.sp to FontWeight.W700
                        3 -> 15.5.sp to FontWeight.W700
                        else -> 14.sp to FontWeight.W600
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        RichInlineText(
                            raw = block.text,
                            color = textColor,
                            codeBg = codeInlineBg,
                            accentColor = mesh.accent,
                            fontSize = size,
                            lineHeight = (size.value + 5f).sp,
                            fontWeight = weight,
                        )
                        if (block.level <= 2) {
                            HorizontalDivider(thickness = 0.8.dp, color = mesh.divider)
                        }
                    }
                }
                is MdBlock.Paragraph -> {
                    RichInlineText(
                        raw = block.text,
                        color = textColor,
                        codeBg = codeInlineBg,
                        accentColor = mesh.accent,
                    )
                }
                is MdBlock.MathBlock -> {
                    val mathNodes = remember(block.latex) { parseMathLatex(block.latex) }
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(if (mesh.isDark) Color(0x990D1829) else Color(0xCCF0F7FF))
                            .border(1.dp, mesh.outline, RoundedCornerShape(12.dp))
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        MathExpressionView(
                            nodes = mathNodes,
                            fontSize = 15.5.sp,
                            color = textColor,
                        )
                    }
                }
                is MdBlock.MermaidBlock -> {
                    MermaidDiagramCard(source = block.code)
                }
                is MdBlock.CodeBlock -> {
                    CodeBlockCard(language = block.language, code = block.code)
                }
                is MdBlock.Callout -> {
                    CalloutBlockCard(callout = block, textColor = textColor, codeInlineBg = codeInlineBg)
                }
                is MdBlock.Blockquote -> {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(mesh.surface.copy(alpha = 0.55f))
                            .padding(start = 2.dp, top = 4.dp, bottom = 4.dp, end = 10.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .width(3.dp)
                                .height(20.dp)
                                .clip(RoundedCornerShape(2.dp))
                                .background(mesh.accent),
                        )
                        Spacer(Modifier.width(10.dp))
                        RichInlineText(
                            raw = block.text,
                            color = secondaryColor,
                            codeBg = codeInlineBg,
                            accentColor = mesh.accent,
                            fontSize = 13.5.sp,
                        )
                    }
                }
                is MdBlock.ListGroup -> {
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        for (item in block.items) {
                            Row(
                                verticalAlignment = Alignment.Top,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                when {
                                    item.taskChecked != null -> {
                                        Icon(
                                            imageVector = if (item.taskChecked) Icons.Outlined.CheckBox else Icons.Outlined.CheckBoxOutlineBlank,
                                            contentDescription = null,
                                            tint = if (item.taskChecked) mesh.online else secondaryColor,
                                            modifier = Modifier.padding(top = 2.dp).size(16.dp),
                                        )
                                    }
                                    item.orderedIndex != null -> {
                                        Text(
                                            text = "${item.orderedIndex}.",
                                            style = TextStyle(
                                                fontFamily = GeistMono,
                                                fontWeight = FontWeight.W600,
                                                fontSize = 12.5.sp,
                                                color = mesh.accent,
                                            ),
                                            modifier = Modifier.padding(top = 2.dp),
                                        )
                                    }
                                    else -> {
                                        Text(
                                            text = "•",
                                            style = TextStyle(
                                                fontFamily = Geist,
                                                fontWeight = FontWeight.W700,
                                                fontSize = 14.sp,
                                                color = mesh.accent,
                                            ),
                                        )
                                    }
                                }
                                RichInlineText(
                                    raw = item.text,
                                    color = if (item.taskChecked == true) secondaryColor else textColor,
                                    codeBg = codeInlineBg,
                                    accentColor = mesh.accent,
                                    modifier = Modifier.weight(1f),
                                )
                            }
                        }
                    }
                }
                is MdBlock.Table -> {
                    MarkdownTableCard(table = block, textColor = textColor, codeInlineBg = codeInlineBg)
                }
                MdBlock.ThematicBreak -> {
                    HorizontalDivider(thickness = 0.8.dp, color = mesh.divider, modifier = Modifier.padding(vertical = 4.dp))
                }
            }
        }
    }
}

@Composable
private fun CodeBlockCard(language: String, code: String) {
    val mesh = MeshTheme.colors
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    var copied by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(if (mesh.isDark) Color(0xD9091220) else Color(0xF2F1F6FC))
            .border(1.dp, mesh.divider, RoundedCornerShape(12.dp)),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(if (mesh.isDark) Color(0x80132238) else Color(0xCCE2ECF7))
                .padding(horizontal = 10.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = language.ifBlank { "code" }.uppercase(),
                style = TextStyle(fontFamily = GeistMono, fontWeight = FontWeight.W600, fontSize = 10.sp, color = mesh.textTertiary),
                modifier = Modifier.weight(1f),
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .clip(RoundedCornerShape(6.dp))
                    .clickable {
                        scope.launch {
                            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("code", code)))
                            copied = true
                            delay(1500)
                            copied = false
                        }
                    }
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            ) {
                Icon(
                    imageVector = Icons.Outlined.ContentCopy,
                    contentDescription = stringResource(R.string.common_copy),
                    tint = if (copied) mesh.online else mesh.textSecondary,
                    modifier = Modifier.size(12.dp),
                )
                Text(
                    text = stringResource(if (copied) R.string.md_copied else R.string.common_copy),
                    style = TextStyle(
                        fontFamily = Geist,
                        fontWeight = FontWeight.W600,
                        fontSize = 10.5.sp,
                        color = if (copied) mesh.online else mesh.textSecondary,
                    ),
                )
            }
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 12.dp, vertical = 10.dp),
        ) {
            Text(
                text = code,
                style = TextStyle(
                    fontFamily = GeistMono,
                    fontWeight = FontWeight.W400,
                    fontSize = 12.sp,
                    lineHeight = 17.5.sp,
                    color = mesh.textPrimary,
                ),
            )
        }
    }
}

@Composable
private fun CalloutBlockCard(
    callout: MdBlock.Callout,
    textColor: Color,
    codeInlineBg: Color,
) {
    val mesh = MeshTheme.colors
    val (accent, icon, defaultLabel) = when (callout.kind) {
        CalloutKind.NOTE -> Triple(mesh.accent, Icons.Outlined.Info, "NOTE")
        CalloutKind.TIP -> Triple(mesh.online, Icons.Outlined.Lightbulb, "TIP")
        CalloutKind.IMPORTANT -> Triple(mesh.flame, Icons.Outlined.PriorityHigh, "IMPORTANT")
        CalloutKind.WARNING -> Triple(Color(0xFFF59E0B), Icons.Outlined.WarningAmber, "WARNING")
        CalloutKind.CAUTION -> Triple(mesh.danger, Icons.Outlined.ErrorOutline, "CAUTION")
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(accent.copy(alpha = if (mesh.isDark) 0.13f else 0.09f))
            .border(1.dp, accent.copy(alpha = 0.42f), RoundedCornerShape(12.dp))
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(imageVector = icon, contentDescription = null, tint = accent, modifier = Modifier.size(15.dp))
            Text(
                text = callout.title ?: defaultLabel,
                style = TextStyle(
                    fontFamily = GeistMono,
                    fontWeight = FontWeight.W700,
                    fontSize = 11.sp,
                    color = accent,
                    letterSpacing = 0.5.sp,
                ),
            )
        }
        if (callout.body.isNotBlank()) {
            RichInlineText(
                raw = callout.body,
                color = textColor,
                codeBg = codeInlineBg,
                accentColor = accent,
                fontSize = 13.sp,
                lineHeight = 18.5.sp,
            )
        }
    }
}

@Composable
private fun MarkdownTableCard(
    table: MdBlock.Table,
    textColor: Color,
    codeInlineBg: Color,
) {
    val mesh = MeshTheme.colors
    val headerBg = if (mesh.isDark) Color(0x99162742) else Color(0xCCE6F1FC)
    val cellBg = if (mesh.isDark) Color(0x660D1728) else Color(0xB3FFFFFF)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .border(1.dp, mesh.outline, RoundedCornerShape(12.dp))
            .horizontalScroll(rememberScrollState()),
    ) {
        Column {
            Row(modifier = Modifier.background(headerBg)) {
                table.headers.forEachIndexed { colIdx, header ->
                    val align = table.alignments.getOrElse(colIdx) { MdTableAlign.LEFT }.toTextAlign()
                    Box(
                        modifier = Modifier
                            .widthIn(min = 84.dp, max = 210.dp)
                            .padding(horizontal = 10.dp, vertical = 7.dp),
                    ) {
                        RichInlineText(
                            raw = header,
                            color = textColor,
                            codeBg = codeInlineBg,
                            accentColor = mesh.accent,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.W700,
                            textAlign = align,
                        )
                    }
                }
            }
            table.rows.forEach { row ->
                HorizontalDivider(thickness = 0.7.dp, color = mesh.divider)
                Row(modifier = Modifier.background(cellBg)) {
                    row.forEachIndexed { colIdx, cell ->
                        val align = table.alignments.getOrElse(colIdx) { MdTableAlign.LEFT }.toTextAlign()
                        Box(
                            modifier = Modifier
                                .widthIn(min = 84.dp, max = 210.dp)
                                .padding(horizontal = 10.dp, vertical = 7.dp),
                        ) {
                            RichInlineText(
                                raw = cell,
                                color = textColor,
                                codeBg = codeInlineBg,
                                accentColor = mesh.accent,
                                fontSize = 12.sp,
                                textAlign = align,
                            )
                        }
                    }
                }
            }
        }
    }
}

private fun MdTableAlign.toTextAlign(): TextAlign = when (this) {
    MdTableAlign.LEFT -> TextAlign.Start
    MdTableAlign.CENTER -> TextAlign.Center
    MdTableAlign.RIGHT -> TextAlign.End
}

@Composable
fun MarkdownReaderDialog(
    title: String,
    markdown: String,
    onDismiss: () -> Unit,
) {
    val mesh = MeshTheme.colors
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    var showRaw by remember { mutableStateOf(false) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        GlacierBackdrop {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .systemBarsPadding()
                    .padding(16.dp),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .waterDroplet(corner = 18.dp)
                        .padding(PaddingValues(horizontal = 14.dp, vertical = 10.dp)),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = title,
                        style = TextStyle(
                            fontFamily = SpaceGrotesk,
                            fontWeight = FontWeight.W700,
                            fontSize = 16.sp,
                            color = mesh.textPrimary,
                        ),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    MeshChip(
                        text = stringResource(if (showRaw) R.string.md_rendered else R.string.md_source),
                        tone = ChipTone.LIME,
                        modifier = Modifier.clickable { showRaw = !showRaw },
                    )
                    MeshIconBtn(
                        icon = Icons.Outlined.ContentCopy,
                        contentDescription = stringResource(R.string.common_copy),
                        bordered = true,
                        onClick = {
                            scope.launch {
                                clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(title, markdown)))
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
                        .waterDroplet(corner = 22.dp)
                        .padding(16.dp)
                        .verticalScroll(rememberScrollState()),
                ) {
                    SelectionContainer {
                        if (showRaw) {
                            Text(
                                text = markdown,
                                style = TextStyle(
                                    fontFamily = GeistMono,
                                    fontSize = 12.5.sp,
                                    lineHeight = 19.sp,
                                    color = mesh.textPrimary,
                                ),
                            )
                        } else {
                            RichMarkdownView(markdown = markdown)
                        }
                    }
                }
            }
        }
    }
}
