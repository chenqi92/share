import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif

// MARK: - 1. 复制粘贴数学公式与文本规范化（跨全 Apple 端可单测）

public enum RichMarkdownNormalizer {
    /// 修复从网页（KaTeX / MathML 双层 DOM）复制粘贴时产生的逐字符竖排残影：
    /// 例如：
    /// - `S\ndialog\n(\nt\n)\nS\ndialog\n\n(t)` -> `$S_{\text{dialog}}(t)$`
    /// - `S\nambient\nS\nambient` -> `$S_{\text{ambient}}$`
    /// - `Q\n(\nt\n)\n\n8\ns\nQ(t)>8s 时` -> `$Q(t)>8\text{s}$ 时`
    public static func normalize(_ raw: String) -> String {
        guard !raw.isEmpty else { return raw }
        let unified = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = unified.components(separatedBy: "\n")
        guard lines.count >= 4 else { return unified }

        var out: [String] = []
        var idx = 0
        var inFence = false

        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                out.append(lines[idx])
                idx += 1
                continue
            }
            if inFence {
                out.append(lines[idx])
                idx += 1
                continue
            }

            // 模式 1：A \n sub \n ( \n arg \n ) \n A \n sub [\n] (arg) 尾随正文
            if idx + 6 < lines.count,
               let repaired = matchVerticalSubscriptCall(lines: lines, start: idx) {
                appendMergedInline(to: &out, math: repaired.replacement, trailing: repaired.trailing)
                idx = repaired.nextIndex
                continue
            }

            // 模式 2：A \n sub \n A \n sub（无括号的下标符号双份残影，如 S\nambient\nS\nambient）
            if idx + 3 < lines.count,
               let repaired = matchVerticalSubscriptPlain(lines: lines, start: idx) {
                appendMergedInline(to: &out, math: repaired.replacement, trailing: repaired.trailing)
                idx = repaired.nextIndex
                continue
            }

            // 模式 3：通用竖排 MathML token 序列紧跟同一表达式的紧凑行（如 Q / ( / t / ) / 8 / s / Q(t)>8s 时...）
            if let repaired = matchVerticalTokenEcho(lines: lines, start: idx) {
                appendMergedInline(to: &out, math: repaired.replacement, trailing: repaired.trailing)
                idx = repaired.nextIndex
                continue
            }

            out.append(lines[idx])
            idx += 1
        }

        return out.joined(separator: "\n")
    }

    private struct RepairMatch {
        let replacement: String
        let trailing: String
        let nextIndex: Int
    }

    private static func appendMergedInline(to out: inout [String], math: String, trailing: String) {
        let combined = trailing.isEmpty ? math : "\(math)\(trailing)"
        if let last = out.last,
           !last.trimmingCharacters(in: .whitespaces).isEmpty,
           !last.trimmingCharacters(in: .whitespaces).hasPrefix("#"),
           !last.trimmingCharacters(in: .whitespaces).hasPrefix(">"),
           !last.trimmingCharacters(in: .whitespaces).hasPrefix("- "),
           !last.trimmingCharacters(in: .whitespaces).hasPrefix("|") {
            let spacer = last.last.map { isASCIIAlphaNum($0) } == true ? " " : ""
            out[out.count - 1] = last + spacer + combined
        } else {
            out.append(combined)
        }
    }

    private static func matchVerticalSubscriptCall(lines: [String], start: Int) -> RepairMatch? {
        let base = lines[start].trimmingCharacters(in: .whitespaces)
        let sub = lines[start + 1].trimmingCharacters(in: .whitespaces)
        let openP = lines[start + 2].trimmingCharacters(in: .whitespaces)
        let arg = lines[start + 3].trimmingCharacters(in: .whitespaces)
        let closeP = lines[start + 4].trimmingCharacters(in: .whitespaces)
        let base2 = lines[start + 5].trimmingCharacters(in: .whitespaces)
        let sub2 = lines[start + 6].trimmingCharacters(in: .whitespaces)

        guard isSingleSymbol(base),
              isIdentifierToken(sub),
              openP == "(",
              isMathArgToken(arg),
              closeP == ")",
              base2 == base else { return nil }

        let formattedSub = sub.count > 1 ? "\\text{\(sub)}" : sub
        let math = "$\(base)_{\(formattedSub)}(\(arg))$"

        // Case 6a: sub2 already has `(arg)...` on the same line
        if sub2.hasPrefix("\(sub)(\(arg))") {
            let rest = String(sub2.dropFirst("\(sub)(\(arg))".count))
            return RepairMatch(replacement: math, trailing: rest, nextIndex: start + 7)
        }

        guard sub2 == sub else { return nil }
        var probe = start + 7
        while probe < lines.count && lines[probe].trimmingCharacters(in: .whitespaces).isEmpty {
            probe += 1
        }
        if probe < lines.count {
            let nextTrim = lines[probe].trimmingCharacters(in: .whitespaces)
            let prefix = "(\(arg))"
            if nextTrim.hasPrefix(prefix) {
                let rest = String(nextTrim.dropFirst(prefix.count))
                return RepairMatch(replacement: math, trailing: rest, nextIndex: probe + 1)
            }
        }
        return RepairMatch(replacement: math, trailing: "", nextIndex: start + 7)
    }

    private static func matchVerticalSubscriptPlain(lines: [String], start: Int) -> RepairMatch? {
        let base = lines[start].trimmingCharacters(in: .whitespaces)
        let sub = lines[start + 1].trimmingCharacters(in: .whitespaces)
        let base2 = lines[start + 2].trimmingCharacters(in: .whitespaces)
        let sub2Line = lines[start + 3].trimmingCharacters(in: .whitespaces)
        guard isSingleSymbol(base),
              isIdentifierToken(sub),
              base2 == base,
              sub2Line.hasPrefix(sub) else { return nil }
        let rest = String(sub2Line.dropFirst(sub.count))
        guard rest.isEmpty || rest.first?.isLetter == false || isCJK(rest.first!) else { return nil }
        let formattedSub = sub.count > 1 ? "\\text{\(sub)}" : sub
        return RepairMatch(replacement: "$\(base)_{\(formattedSub)}$", trailing: rest, nextIndex: start + 4)
    }

    private static func matchVerticalTokenEcho(lines: [String], start: Int) -> RepairMatch? {
        var tokens: [String] = []
        var cursor = start
        var nonEmptyLines = 0
        while cursor < lines.count && nonEmptyLines < 10 {
            let t = lines[cursor].trimmingCharacters(in: .whitespaces)
            if t.isEmpty {
                cursor += 1
                continue
            }
            if t.count <= 8 && isShortMathFragment(t) {
                tokens.append(t)
                nonEmptyLines += 1
                cursor += 1
                // 检查紧随其后的下一行是否就是这些竖排 token 的紧凑回显行
                var echoIdx = cursor
                while echoIdx < lines.count && lines[echoIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                    echoIdx += 1
                }
                if tokens.count >= 3, echoIdx < lines.count,
                   let hit = matchCompactEchoLine(tokens: tokens, line: lines[echoIdx]) {
                    return RepairMatch(replacement: hit.math, trailing: hit.trailing, nextIndex: echoIdx + 1)
                }
            } else {
                break
            }
        }
        return nil
    }

    private static func matchCompactEchoLine(tokens: [String], line: String) -> (math: String, trailing: String)? {
        let joinedAlphaNum = tokens.joined().filter { $0.isLetter || $0.isNumber || $0 == "(" || $0 == ")" }
        guard joinedAlphaNum.count >= 3 else { return nil }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // 取紧凑公式前缀（ASCII 数学字符序列）
        var endIdx = trimmed.startIndex
        while endIdx < trimmed.endIndex {
            let ch = trimmed[endIdx]
            if isCompactMathChar(ch) {
                endIdx = trimmed.index(after: endIdx)
            } else {
                break
            }
        }
        let expr = String(trimmed[..<endIdx]).trimmingCharacters(in: .whitespaces)
        guard expr.count >= 3 else { return nil }
        let exprAlphaNum = expr.filter { $0.isLetter || $0.isNumber || $0 == "(" || $0 == ")" }
        guard exprAlphaNum == joinedAlphaNum else { return nil }
        let rest = String(trimmed[endIdx...])
        return ("$\(expr)$", rest)
    }

    private static func isSingleSymbol(_ s: String) -> Bool {
        s.count == 1 && (s.first?.isLetter == true)
    }

    private static func isIdentifierToken(_ s: String) -> Bool {
        guard (1...16).contains(s.count) else { return false }
        return s.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_")) }
    }

    private static func isMathArgToken(_ s: String) -> Bool {
        guard (1...12).contains(s.count) else { return false }
        return s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "+-=,._".contains($0)) }
    }

    private static func isShortMathFragment(_ s: String) -> Bool {
        s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "()+-=<>/_.,^".contains($0)) }
    }

    private static func isCompactMathChar(_ ch: Character) -> Bool {
        if ch.isASCII && (ch.isLetter || ch.isNumber || "()+-=<>/_.,^* ".contains(ch)) { return true }
        return "≤≥≠≈±×÷∈".contains(ch)
    }

    private static func isASCIIAlphaNum(_ ch: Character) -> Bool {
        ch.isASCII && (ch.isLetter || ch.isNumber)
    }

    private static func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        return scalar.value >= 0x2E80
    }
}

// MARK: - 2. 结构化富文本 AST（标题 / 数学块 / Mermaid 流程图 / 提示框 / 表格 / 代码块 / 行内公式）

public enum RichCalloutKind: String, Sendable, Equatable {
    case note, tip, important, warning, caution

    public var title: String {
        switch self {
        case .note: return "NOTE"
        case .tip: return "TIP"
        case .important: return "IMPORTANT"
        case .warning: return "WARNING"
        case .caution: return "CAUTION"
        }
    }

    public var iconName: String {
        switch self {
        case .note: return "info.circle.fill"
        case .tip: return "lightbulb.fill"
        case .important: return "sparkles"
        case .warning: return "exclamationmark.triangle.fill"
        case .caution: return "flame.fill"
        }
    }
}

public enum RichInlineSegment: Sendable, Equatable {
    case markdownText(String)
    case inlineCode(String)
    case inlineMath(String)
}

public struct RichListItem: Sendable, Equatable {
    public let checked: Bool?
    public let segments: [RichInlineSegment]
}

public enum RichBlock: Sendable, Equatable {
    case heading(level: Int, segments: [RichInlineSegment])
    case paragraph(segments: [RichInlineSegment])
    case mathBlock(latex: String)
    case mermaid(code: String)
    case codeBlock(language: String?, code: String)
    case callout(kind: RichCalloutKind, body: [RichBlock])
    case blockquote(body: [RichBlock])
    case list(ordered: Bool, items: [RichListItem])
    case table(headers: [[RichInlineSegment]], rows: [[[RichInlineSegment]]])
    case divider
}

public struct ParsedRichDocument: Sendable, Equatable {
    public let normalizedSource: String
    public let blocks: [RichBlock]
    public let lineCount: Int
    public let characterCount: Int
    public let hasMath: Bool
    public let hasDiagram: Bool
    public let hasCodeOrTable: Bool

    public var isStructuredCardPreferred: Bool {
        characterCount > 240 || lineCount > 6 || hasDiagram || hasCodeOrTable || blocks.contains {
            switch $0 {
            case .mathBlock, .callout, .heading: return true
            default: return false
            }
        }
    }

    public var shouldAutoCollapse: Bool {
        characterCount > 320 || lineCount > 8 || blocks.count > 5 || hasDiagram || blocks.contains {
            if case .table = $0 { return true }
            if case .codeBlock(_, let c) = $0, c.split(separator: "\n").count > 7 { return true }
            return false
        }
    }

    public init(_ rawSource: String) {
        let limited = rawSource.utf8.count > 240_000 ? String(rawSource.prefix(120_000)) : rawSource
        let normalized = RichMarkdownNormalizer.normalize(limited)
        self.normalizedSource = normalized
        self.lineCount = normalized.split(separator: "\n", omittingEmptySubsequences: false).count
        self.characterCount = normalized.count
        let parsedBlocks = Self.parseBlocks(from: normalized)
        self.blocks = parsedBlocks

        var foundMath = false
        var foundDiagram = false
        var foundCodeOrTable = false
        Self.inspect(parsedBlocks, math: &foundMath, diagram: &foundDiagram, codeOrTable: &foundCodeOrTable)
        self.hasMath = foundMath
        self.hasDiagram = foundDiagram
        self.hasCodeOrTable = foundCodeOrTable
    }

    private static func inspect(_ list: [RichBlock], math: inout Bool, diagram: inout Bool, codeOrTable: inout Bool) {
        for b in list {
            switch b {
            case .mathBlock:
                math = true
            case .mermaid:
                diagram = true
            case .codeBlock, .table:
                codeOrTable = true
            case .heading(_, let segs), .paragraph(let segs):
                if segs.contains(where: { if case .inlineMath = $0 { return true }; return false }) { math = true }
            case .list(_, let items):
                for item in items where item.segments.contains(where: { if case .inlineMath = $0 { return true }; return false }) {
                    math = true
                }
            case .callout(_, let inner), .blockquote(let inner):
                inspect(inner, math: &math, diagram: &diagram, codeOrTable: &codeOrTable)
            case .divider:
                break
            }
        }
    }

    static func parseBlocks(from text: String) -> [RichBlock] {
        let lines = text.components(separatedBy: "\n")
        var result: [RichBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 1. Fenced code / mermaid / math block
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = String(trimmed.prefix(3))
                let langRaw = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                let lang = langRaw.isEmpty ? nil : langRaw.lowercased()
                i += 1
                var buf: [String] = []
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                        i += 1
                        break
                    }
                    buf.append(lines[i])
                    i += 1
                }
                let body = buf.joined(separator: "\n")
                if let lang, ["mermaid", "flowchart", "sequence"].contains(lang) {
                    result.append(.mermaid(code: body))
                } else if let lang, ["math", "latex", "tex", "katex"].contains(lang) {
                    result.append(.mathBlock(latex: body.trimmingCharacters(in: .whitespacesAndNewlines)))
                } else {
                    result.append(.codeBlock(language: langRaw.isEmpty ? nil : langRaw, code: body))
                }
                continue
            }

            // 2. Display math $$ ... $$ or \[ ... \]
            if trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[") {
                let closing = trimmed.hasPrefix("$$") ? "$$" : "\\]"
                let afterOpen = String(trimmed.dropFirst(2))
                if let endRange = afterOpen.range(of: closing), afterOpen[endRange.upperBound...].trimmingCharacters(in: .whitespaces).isEmpty {
                    let inner = String(afterOpen[..<endRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    result.append(.mathBlock(latex: inner))
                    i += 1
                    continue
                }
                var buf: [String] = []
                if !afterOpen.trimmingCharacters(in: .whitespaces).isEmpty {
                    buf.append(afterOpen)
                }
                i += 1
                while i < lines.count {
                    let cur = lines[i]
                    if let closeRange = cur.range(of: closing) {
                        let before = String(cur[..<closeRange.lowerBound])
                        if !before.trimmingCharacters(in: .whitespaces).isEmpty {
                            buf.append(before)
                        }
                        i += 1
                        break
                    }
                    buf.append(cur)
                    i += 1
                }
                result.append(.mathBlock(latex: buf.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
                continue
            }

            // 3. Thematic break
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                result.append(.divider)
                i += 1
                continue
            }

            // 4. ATX Heading (# .. ######)
            if let heading = parseHeading(trimmed) {
                result.append(.heading(level: heading.level, segments: parseInlineSegments(heading.text)))
                i += 1
                continue
            }

            // 5. Blockquote & GitHub Callout (> [!NOTE])
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let qt = lines[i].trimmingCharacters(in: .whitespaces)
                    guard qt.hasPrefix(">") else { break }
                    var stripped = String(qt.dropFirst())
                    if stripped.hasPrefix(" ") { stripped.removeFirst() }
                    quoteLines.append(stripped)
                    i += 1
                }
                if let first = quoteLines.first, let callout = parseCalloutTag(first) {
                    var innerLines = Array(quoteLines.dropFirst())
                    if !callout.remainder.isEmpty {
                        innerLines.insert(callout.remainder, at: 0)
                    }
                    let innerBlocks = parseBlocks(from: innerLines.joined(separator: "\n"))
                    result.append(.callout(kind: callout.kind, body: innerBlocks))
                } else {
                    result.append(.blockquote(body: parseBlocks(from: quoteLines.joined(separator: "\n"))))
                }
                continue
            }

            // 6. GFM Table
            if trimmed.contains("|"), i + 1 < lines.count, isTableSeparatorLine(lines[i + 1]) {
                let headers = splitTableCells(trimmed).map(parseInlineSegments)
                i += 2
                var rows: [[[RichInlineSegment]]] = []
                while i < lines.count {
                    let rowTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    guard !rowTrim.isEmpty, rowTrim.contains("|") else { break }
                    rows.append(splitTableCells(rowTrim).map(parseInlineSegments))
                    i += 1
                }
                result.append(.table(headers: headers, rows: rows))
                continue
            }

            // 7. Ordered / Unordered / Task List
            if let firstItem = parseListLine(trimmed) {
                let ordered = firstItem.ordered
                var items: [RichListItem] = [RichListItem(checked: firstItem.checked, segments: parseInlineSegments(firstItem.content))]
                i += 1
                while i < lines.count {
                    let lt = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let nextItem = parseListLine(lt), nextItem.ordered == ordered else { break }
                    items.append(RichListItem(checked: nextItem.checked, segments: parseInlineSegments(nextItem.content)))
                    i += 1
                }
                result.append(.list(ordered: ordered, items: items))
                continue
            }

            // 8. Paragraph
            var para: [String] = [line]
            i += 1
            while i < lines.count {
                let nt = lines[i].trimmingCharacters(in: .whitespaces)
                if nt.isEmpty
                    || nt.hasPrefix("```") || nt.hasPrefix("~~~")
                    || nt.hasPrefix("$$") || nt.hasPrefix("\\[")
                    || nt == "---" || nt == "***" || nt == "___"
                    || parseHeading(nt) != nil
                    || nt.hasPrefix(">")
                    || parseListLine(nt) != nil
                    || (nt.contains("|") && i + 1 < lines.count && isTableSeparatorLine(lines[i + 1])) {
                    break
                }
                para.append(lines[i])
                i += 1
            }
            result.append(.paragraph(segments: parseInlineSegments(para.joined(separator: "\n"))))
        }

        return result
    }

    private static func parseHeading(_ s: String) -> (level: Int, text: String)? {
        var count = 0
        for ch in s {
            if ch == "#" { count += 1 } else { break }
        }
        guard (1...6).contains(count) else { return nil }
        let rest = s.dropFirst(count)
        guard rest.first == " " else { return nil }
        return (count, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func parseCalloutTag(_ line: String) -> (kind: RichCalloutKind, remainder: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("[!") , let close = trimmed.firstIndex(of: "]") else { return nil }
        let tag = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<close].lowercased()
        guard let kind = RichCalloutKind(rawValue: tag) else { return nil }
        let rem = trimmed[trimmed.index(after: close)...].trimmingCharacters(in: .whitespaces)
        return (kind, rem)
    }

    private static func isTableSeparatorLine(_ line: String) -> Bool {
        let cells = splitTableCells(line.trimmingCharacters(in: .whitespaces))
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let c = cell.trimmingCharacters(in: .whitespaces)
            guard c.count >= 3 else { return false }
            return c.allSatisfy { $0 == "-" || $0 == ":" } && c.contains("-")
        }
    }

    private static func splitTableCells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    private static func parseListLine(_ line: String) -> (ordered: Bool, checked: Bool?, content: String)? {
        for bullet in ["- ", "* ", "+ "] {
            if line.hasPrefix(bullet) {
                let body = String(line.dropFirst(2))
                if body.hasPrefix("[ ] ") { return (false, false, String(body.dropFirst(4))) }
                if body.hasPrefix("[x] ") || body.hasPrefix("[X] ") { return (false, true, String(body.dropFirst(4))) }
                return (false, nil, body)
            }
        }
        var digits = 0
        for ch in line {
            if ch.isASCII && ch.isNumber { digits += 1 } else { break }
        }
        if digits > 0 && digits <= 4 {
            let after = line.dropFirst(digits)
            if after.hasPrefix(". ") || after.hasPrefix(") ") {
                return (true, nil, String(after.dropFirst(2)))
            }
        }
        return nil
    }

    public static func parseInlineSegments(_ source: String) -> [RichInlineSegment] {
        var segments: [RichInlineSegment] = []
        var textBuffer = ""
        let chars = Array(source)
        var i = 0

        func flushText() {
            if !textBuffer.isEmpty {
                segments.append(.markdownText(textBuffer))
                textBuffer = ""
            }
        }

        while i < chars.count {
            let ch = chars[i]

            // Escaped \$
            if ch == "\\", i + 1 < chars.count, chars[i + 1] == "$" {
                textBuffer.append("$")
                i += 2
                continue
            }

            // Inline \( ... \)
            if ch == "\\", i + 1 < chars.count, chars[i + 1] == "(" {
                if let close = findSubsequence(chars, target: ["\\", ")"], from: i + 2) {
                    let latex = String(chars[(i + 2)..<close]).trimmingCharacters(in: .whitespaces)
                    if !latex.isEmpty {
                        flushText()
                        segments.append(.inlineMath(latex))
                        i = close + 2
                        continue
                    }
                }
            }

            // Inline code `...`
            if ch == "`" {
                if let close = chars[(i + 1)...].firstIndex(of: "`") {
                    flushText()
                    segments.append(.inlineCode(String(chars[(i + 1)..<close])))
                    i = close + 1
                    continue
                }
            }

            // Inline math $...$ (avoid matching currency like "$100 and $200")
            if ch == "$" {
                if i + 1 < chars.count, chars[i + 1] == "$" {
                    if let close = findSubsequence(chars, target: ["$", "$"], from: i + 2) {
                        let latex = String(chars[(i + 2)..<close]).trimmingCharacters(in: .whitespaces)
                        if !latex.isEmpty {
                            flushText()
                            segments.append(.inlineMath(latex))
                            i = close + 2
                            continue
                        }
                    }
                } else if i + 1 < chars.count, !chars[i + 1].isWhitespace {
                    if let close = findClosingSingleDollar(chars, from: i + 1) {
                        let candidate = String(chars[(i + 1)..<close])
                        let prevIsSpace = (close > i + 1) && chars[close - 1].isWhitespace
                        let nextIsDigit = (close + 1 < chars.count) && chars[close + 1].isNumber
                        if !prevIsSpace && !nextIsDigit && looksLikeInlineMath(candidate) {
                            flushText()
                            segments.append(.inlineMath(candidate))
                            i = close + 1
                            continue
                        }
                    }
                }
            }

            textBuffer.append(ch)
            i += 1
        }
        flushText()
        return segments
    }

    private static func findSubsequence(_ chars: [Character], target: [Character], from start: Int) -> Int? {
        guard target.count == 2, start + 1 < chars.count else { return nil }
        var idx = start
        while idx + 1 < chars.count {
            if chars[idx] == target[0] && chars[idx + 1] == target[1] { return idx }
            idx += 1
        }
        return nil
    }

    private static func findClosingSingleDollar(_ chars: [Character], from start: Int) -> Int? {
        var idx = start
        while idx < chars.count {
            if chars[idx] == "\n" { return nil }
            if chars[idx] == "\\", idx + 1 < chars.count {
                idx += 2
                continue
            }
            if chars[idx] == "$" { return idx }
            idx += 1
        }
        return nil
    }

    private static func looksLikeInlineMath(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= 240 else { return false }
        // Pure digits like "$100" without math operators -> treat as currency if followed by text,
        // whereas variables/commands/operators are math.
        if s.allSatisfy(\.isNumber) { return false }
        return true
    }
}

// MARK: - 3. LaTeX 数学公式解析器（分式 / 上下标 / 根号 / 求和积分 / 矩阵 / 希腊字母）

public indirect enum MathASTNode: Sendable, Equatable {
    case group([MathASTNode])
    case symbol(String, italic: Bool)
    case textRun(String)
    case fraction(num: MathASTNode, den: MathASTNode)
    case root(degree: MathASTNode?, body: MathASTNode)
    case script(base: MathASTNode, sub: MathASTNode?, sup: MathASTNode?)
    case bigOp(glyph: String, sub: MathASTNode?, sup: MathASTNode?)
    case accent(mark: String, base: MathASTNode)
    case delimited(left: String, body: MathASTNode, right: String)
    case matrix(rows: [[MathASTNode]], left: String, right: String)
}

public enum MathLaTeXParser {
    private static let commandSymbols: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ϵ", "varepsilon": "ε",
        "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ",
        "tau": "τ", "upsilon": "υ", "phi": "ϕ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π",
        "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "infty": "∞", "partial": "∂", "nabla": "∇", "pm": "±", "mp": "∓", "times": "×", "div": "÷",
        "cdot": "·", "cdots": "⋯", "ldots": "…", "dots": "…", "ast": "∗", "star": "⋆",
        "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥", "neq": "≠", "ne": "≠", "approx": "≈",
        "equiv": "≡", "sim": "∼", "simeq": "≃", "cong": "≅", "propto": "∝",
        "in": "∈", "notin": "∉", "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇",
        "cup": "∪", "cap": "∩", "emptyset": "∅", "varnothing": "∅",
        "forall": "∀", "exists": "∃", "neg": "¬", "land": "∧", "lor": "∨",
        "to": "→", "rightarrow": "→", "leftarrow": "←", "leftrightarrow": "↔",
        "Rightarrow": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔", "iff": "⟺", "mapsto": "↦",
        "ell": "ℓ", "hbar": "ℏ", "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ",
        "angle": "∠", "perp": "⊥", "parallel": "∥", "triangle": "△",
        "sin": "sin", "cos": "cos", "tan": "tan", "cot": "cot", "sec": "sec", "csc": "csc",
        "log": "log", "ln": "ln", "exp": "exp", "min": "min", "max": "max", "sup": "sup", "inf": "inf",
        "det": "det", "dim": "dim", "ker": "ker", "arg": "arg", "deg": "deg", "Pr": "Pr",
        "quad": "  ", "qquad": "    ", ",": " ", ";": " ", ":": " ", "!": ""
    ]

    private static let bigOps: [String: String] = [
        "sum": "∑", "prod": "∏", "coprod": "∐",
        "int": "∫", "iint": "∬", "iiint": "∭", "oint": "∮",
        "bigcup": "⋃", "bigcap": "⋂", "bigoplus": "⨁", "bigotimes": "⨂",
        "lim": "lim", "limsup": "lim sup", "liminf": "lim inf", "argmax": "arg max", "argmin": "arg min"
    ]

    public static func parse(_ latex: String) -> MathASTNode {
        let chars = Array(latex)
        var pos = 0
        let nodes = parseSequence(chars, pos: &pos, stopTokens: [])
        return nodes.count == 1 ? nodes[0] : .group(nodes)
    }

    private static func parseSequence(_ chars: [Character], pos: inout Int, stopTokens: Set<String>) -> [MathASTNode] {
        var list: [MathASTNode] = []
        while pos < chars.count {
            skipSpaces(chars, pos: &pos)
            guard pos < chars.count else { break }
            let ch = chars[pos]
            if ch == "}" && stopTokens.contains("}") { break }
            if ch == "]" && stopTokens.contains("]") { break }
            if ch == "&" && stopTokens.contains("&") { break }

            // Peek \right or \end or \\
            if ch == "\\" {
                let saved = pos
                let cmd = readCommand(chars, pos: &pos)
                if cmd == "\\" && stopTokens.contains("\\\\") {
                    pos = saved
                    break
                }
                if (cmd == "right" && stopTokens.contains("\\right")) || (cmd == "end" && stopTokens.contains("\\end")) {
                    pos = saved
                    break
                }
                pos = saved
            }

            guard let atom = parseAtomWithScripts(chars, pos: &pos) else {
                pos += 1
                continue
            }
            list.append(atom)
        }
        return list
    }

    private static func parseAtomWithScripts(_ chars: [Character], pos: inout Int) -> MathASTNode? {
        guard let base = parsePrimaryAtom(chars, pos: &pos) else { return nil }
        var subNode: MathASTNode?
        var supNode: MathASTNode?

        while pos < chars.count {
            skipSpaces(chars, pos: &pos)
            guard pos < chars.count else { break }
            if chars[pos] == "_" && subNode == nil {
                pos += 1
                subNode = parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false)
            } else if chars[pos] == "^" && supNode == nil {
                pos += 1
                supNode = parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false)
            } else if chars[pos] == "'" {
                var primes = ""
                while pos < chars.count && chars[pos] == "'" {
                    primes.append("′")
                    pos += 1
                }
                supNode = .symbol(primes, italic: false)
            } else {
                break
            }
        }

        if subNode == nil && supNode == nil { return base }
        if case .bigOp(let glyph, nil, nil) = base {
            return .bigOp(glyph: glyph, sub: subNode, sup: supNode)
        }
        return .script(base: base, sub: subNode, sup: supNode)
    }

    private static func parsePrimaryAtom(_ chars: [Character], pos: inout Int) -> MathASTNode? {
        skipSpaces(chars, pos: &pos)
        guard pos < chars.count else { return nil }
        let ch = chars[pos]

        if ch == "{" {
            pos += 1
            let inner = parseSequence(chars, pos: &pos, stopTokens: ["}"])
            if pos < chars.count && chars[pos] == "}" { pos += 1 }
            return inner.count == 1 ? inner[0] : .group(inner)
        }

        if ch == "\\" {
            let cmd = readCommand(chars, pos: &pos)
            switch cmd {
            case "frac", "dfrac", "tfrac":
                let num = parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false)
                let den = parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false)
                return .fraction(num: num, den: den)

            case "sqrt":
                skipSpaces(chars, pos: &pos)
                var deg: MathASTNode?
                if pos < chars.count && chars[pos] == "[" {
                    pos += 1
                    let dNodes = parseSequence(chars, pos: &pos, stopTokens: ["]"])
                    if pos < chars.count && chars[pos] == "]" { pos += 1 }
                    deg = dNodes.count == 1 ? dNodes[0] : .group(dNodes)
                }
                let body = parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false)
                return .root(degree: deg, body: body)

            case "text", "textrm", "mathrm", "textbf", "mathbf", "mathsf", "operatorname":
                let txt = readBracedRawText(chars, pos: &pos)
                return .textRun(txt)

            case "mathbb":
                let raw = readBracedRawText(chars, pos: &pos)
                let mapped = raw.map { blackboardBold($0) }.joined()
                return .symbol(mapped, italic: false)

            case "mathcal":
                let raw = readBracedRawText(chars, pos: &pos)
                return .symbol(raw, italic: true)

            case "hat", "widehat":
                return .accent(mark: "̂", base: parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false))
            case "bar", "overline":
                return .accent(mark: "̄", base: parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false))
            case "vec", "overrightarrow":
                return .accent(mark: "⃗", base: parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false))
            case "tilde", "widetilde":
                return .accent(mark: "̃", base: parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false))
            case "dot":
                return .accent(mark: "̇", base: parsePrimaryAtom(chars, pos: &pos) ?? .symbol("", italic: false))

            case "left":
                let leftDelim = readDelimiter(chars, pos: &pos)
                let inner = parseSequence(chars, pos: &pos, stopTokens: ["\\right"])
                var rightDelim = ")"
                if pos < chars.count && chars[pos] == "\\" {
                    let rcmd = readCommand(chars, pos: &pos)
                    if rcmd == "right" {
                        rightDelim = readDelimiter(chars, pos: &pos)
                    }
                }
                return .delimited(
                    left: leftDelim == "." ? "" : leftDelim,
                    body: inner.count == 1 ? inner[0] : .group(inner),
                    right: rightDelim == "." ? "" : rightDelim
                )

            case "begin":
                let env = readBracedRawText(chars, pos: &pos)
                return parseEnvironment(env: env, chars: chars, pos: &pos)

            case "{", "}", "%", "$", "#", "_", "&":
                return .symbol(cmd, italic: false)

            case "\\":
                return .symbol("\n", italic: false)

            default:
                if let op = bigOps[cmd] {
                    return .bigOp(glyph: op, sub: nil, sup: nil)
                }
                if let sym = commandSymbols[cmd] {
                    let isFuncName = sym.count > 1 && sym.allSatisfy(\.isLetter)
                    return .symbol(sym, italic: false && !isFuncName)
                }
                return .textRun(cmd)
            }
        }

        // Consecutive digits
        if ch.isASCII && ch.isNumber {
            var num = ""
            while pos < chars.count, (chars[pos].isASCII && (chars[pos].isNumber || chars[pos] == ".")) {
                num.append(chars[pos])
                pos += 1
            }
            return .symbol(num, italic: false)
        }

        pos += 1
        if ch.isASCII && ch.isLetter {
            return .symbol(String(ch), italic: true)
        }
        let prettyOp: String
        switch ch {
        case "-": prettyOp = " − "
        case "+": prettyOp = " + "
        case "=": prettyOp = " = "
        case ">": prettyOp = " > "
        case "<": prettyOp = " < "
        case "*": prettyOp = " · "
        default: prettyOp = String(ch)
        }
        return .symbol(prettyOp, italic: false)
    }

    private static func parseEnvironment(env: String, chars: [Character], pos: inout Int) -> MathASTNode {
        var rows: [[MathASTNode]] = []
        var currentRow: [MathASTNode] = []
        while pos < chars.count {
            let cell = parseSequence(chars, pos: &pos, stopTokens: ["&", "\\\\", "\\end"])
            currentRow.append(cell.count == 1 ? cell[0] : .group(cell))
            skipSpaces(chars, pos: &pos)
            guard pos < chars.count else { break }
            if chars[pos] == "&" {
                pos += 1
                continue
            }
            if chars[pos] == "\\" {
                let saved = pos
                let cmd = readCommand(chars, pos: &pos)
                if cmd == "\\" {
                    rows.append(currentRow)
                    currentRow = []
                    continue
                } else if cmd == "end" {
                    _ = readBracedRawText(chars, pos: &pos)
                    break
                } else {
                    pos = saved
                    break
                }
            } else {
                pos += 1
            }
        }
        if !currentRow.isEmpty { rows.append(currentRow) }
        let delims: (String, String)
        switch env {
        case "bmatrix": delims = ("[", "]")
        case "pmatrix": delims = ("(", ")")
        case "Bmatrix": delims = ("{", "}")
        case "vmatrix": delims = ("|", "|")
        case "Vmatrix": delims = ("‖", "‖")
        case "cases":   delims = ("{", "")
        default:        delims = ("", "")
        }
        return .matrix(rows: rows, left: delims.0, right: delims.1)
    }

    private static func skipSpaces(_ chars: [Character], pos: inout Int) {
        while pos < chars.count && chars[pos].isWhitespace {
            pos += 1
        }
    }

    private static func readCommand(_ chars: [Character], pos: inout Int) -> String {
        guard pos < chars.count, chars[pos] == "\\" else { return "" }
        pos += 1
        guard pos < chars.count else { return "" }
        if !chars[pos].isLetter {
            let single = String(chars[pos])
            pos += 1
            return single
        }
        var cmd = ""
        while pos < chars.count && chars[pos].isLetter {
            cmd.append(chars[pos])
            pos += 1
        }
        return cmd
    }

    private static func readBracedRawText(_ chars: [Character], pos: inout Int) -> String {
        skipSpaces(chars, pos: &pos)
        guard pos < chars.count else { return "" }
        if chars[pos] != "{" {
            let ch = chars[pos]
            pos += 1
            return String(ch)
        }
        pos += 1
        var depth = 1
        var out = ""
        while pos < chars.count && depth > 0 {
            let c = chars[pos]
            pos += 1
            if c == "{" { depth += 1; if depth > 1 { out.append(c) } }
            else if c == "}" { depth -= 1; if depth > 0 { out.append(c) } }
            else { out.append(c) }
        }
        return out
    }

    private static func readDelimiter(_ chars: [Character], pos: inout Int) -> String {
        skipSpaces(chars, pos: &pos)
        guard pos < chars.count else { return "" }
        if chars[pos] == "\\" {
            let c = readCommand(chars, pos: &pos)
            switch c {
            case "{": return "{"
            case "}": return "}"
            case "langle": return "⟨"
            case "rangle": return "⟩"
            case "lceil": return "⌈"
            case "rceil": return "⌉"
            case "lfloor": return "⌊"
            case "rfloor": return "⌋"
            case "|": return "‖"
            default: return c
            }
        }
        let d = String(chars[pos])
        pos += 1
        return d
    }

    private static func blackboardBold(_ c: Character) -> String {
        switch c {
        case "R": return "ℝ"
        case "N": return "ℕ"
        case "Z": return "ℤ"
        case "Q": return "ℚ"
        case "C": return "ℂ"
        case "E": return "𝔼"
        case "P": return "ℙ"
        default: return String(c)
        }
    }
}

// MARK: - 4. Mermaid 流程图与时序图轻量解析模型

public struct MermaidGraphModel: Sendable, Equatable {
    public enum Direction: Sendable, Equatable { case topDown, leftRight }
    public enum NodeShape: Sendable, Equatable { case rect, rounded, stadium, diamond, circle }

    public struct Node: Identifiable, Sendable, Equatable {
        public let id: String
        public var label: String
        public var shape: NodeShape
        public var layer: Int = 0
        public var orderInLayer: Int = 0
    }

    public struct Edge: Identifiable, Sendable, Equatable {
        public var id: String { "\(from)->\(to)#\(index)" }
        public let index: Int
        public let from: String
        public let to: String
        public let label: String?
        public let dashed: Bool
    }

    public struct SequenceMessage: Identifiable, Sendable, Equatable {
        public let id: Int
        public let from: String
        public let to: String
        public let text: String
        public let dashed: Bool
    }

    public enum DiagramKind: Sendable, Equatable {
        case flowchart(direction: Direction, nodes: [Node], edges: [Edge])
        case sequence(participants: [String], messages: [SequenceMessage])
    }

    public let kind: DiagramKind?

    public init(_ source: String) {
        let rawLines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("%%") }

        guard let header = rawLines.first else {
            self.kind = nil
            return
        }

        if header.lowercased().hasPrefix("sequencediagram") {
            self.kind = Self.parseSequence(Array(rawLines.dropFirst()))
        } else {
            self.kind = Self.parseFlowchart(rawLines)
        }
    }

    private static func parseSequence(_ lines: [String]) -> DiagramKind? {
        var participants: [String] = []
        var aliasToLabel: [String: String] = [:]
        var msgs: [SequenceMessage] = []

        func ensureActor(_ raw: String) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let display = aliasToLabel[trimmed] ?? trimmed
            if !participants.contains(display) { participants.append(display) }
            return display
        }

        for (idx, line) in lines.enumerated() {
            if line.lowercased().hasPrefix("participant ") || line.lowercased().hasPrefix("actor ") {
                let rest = line.drop(while: { !$0.isWhitespace }).trimmingCharacters(in: .whitespaces)
                if let asRange = rest.range(of: " as ", options: .caseInsensitive) {
                    let id = rest[..<asRange.lowerBound].trimmingCharacters(in: .whitespaces)
                    let label = rest[asRange.upperBound...].trimmingCharacters(in: .whitespaces)
                    aliasToLabel[id] = label
                    if !participants.contains(label) { participants.append(label) }
                } else if !participants.contains(rest) {
                    participants.append(rest)
                }
                continue
            }

            let arrows = ["-->>", "->>", "-->", "->"]
            for arrow in arrows {
                if let aRange = line.range(of: arrow),
                   let colon = line[aRange.upperBound...].firstIndex(of: ":") {
                    let fromRaw = String(line[..<aRange.lowerBound])
                    let toRaw = String(line[aRange.upperBound..<colon])
                    let msgText = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    let from = ensureActor(fromRaw)
                    let to = ensureActor(toRaw)
                    msgs.append(SequenceMessage(
                        id: idx,
                        from: from,
                        to: to,
                        text: msgText,
                        dashed: arrow.hasPrefix("--")
                    ))
                    break
                }
            }
        }
        guard !participants.isEmpty else { return nil }
        return .sequence(participants: participants, messages: msgs)
    }

    private static func parseFlowchart(_ lines: [String]) -> DiagramKind? {
        var direction: Direction = .topDown
        var bodyLines = lines
        let firstLower = lines[0].lowercased()
        if firstLower.hasPrefix("graph ") || firstLower.hasPrefix("flowchart ") || firstLower == "graph" || firstLower == "flowchart" {
            if firstLower.contains(" lr") || firstLower.contains(" rl") {
                direction = .leftRight
            }
            bodyLines.removeFirst()
        }

        var nodesByID: [String: Node] = [:]
        var nodeOrder: [String] = []
        var edges: [Edge] = []

        func upsertNode(_ rawToken: String) -> String? {
            let t = rawToken.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ";"))
            guard !t.isEmpty else { return nil }
            let parsed = parseNodeToken(t)
            guard !parsed.id.isEmpty else { return nil }
            if var existing = nodesByID[parsed.id] {
                if parsed.hasExplicitLabel {
                    existing.label = parsed.label
                    existing.shape = parsed.shape
                    nodesByID[parsed.id] = existing
                }
            } else {
                nodesByID[parsed.id] = Node(id: parsed.id, label: parsed.label, shape: parsed.shape)
                nodeOrder.append(parsed.id)
            }
            return parsed.id
        }

        for rawLine in bodyLines {
            let low = rawLine.lowercased()
            if low.hasPrefix("subgraph") || low == "end" || low.hasPrefix("style ") || low.hasPrefix("classdef ") || low.hasPrefix("class ") {
                continue
            }
            if let split = splitEdgeLine(rawLine) {
                if let u = upsertNode(split.lhs), let v = upsertNode(split.rhs) {
                    edges.append(Edge(index: edges.count, from: u, to: v, label: split.label, dashed: split.dashed))
                }
            } else {
                _ = upsertNode(rawLine)
            }
        }

        guard !nodesByID.isEmpty else { return nil }

        // 计算分层布局（最长路径有界分层，自动防环）
        var layers: [String: Int] = [:]
        for id in nodeOrder { layers[id] = 0 }
        let maxPass = min(nodeOrder.count + 1, 16)
        for _ in 0..<maxPass {
            var changed = false
            for e in edges where e.from != e.to {
                let candidate = min((layers[e.from] ?? 0) + 1, 12)
                if candidate > (layers[e.to] ?? 0) {
                    layers[e.to] = candidate
                    changed = true
                }
            }
            if !changed { break }
        }

        var bucketCounts: [Int: Int] = [:]
        var finalNodes: [Node] = []
        for id in nodeOrder {
            guard var n = nodesByID[id] else { continue }
            let l = layers[id] ?? 0
            let idxInLayer = bucketCounts[l, default: 0]
            bucketCounts[l] = idxInLayer + 1
            n.layer = l
            n.orderInLayer = idxInLayer
            finalNodes.append(n)
        }

        return .flowchart(direction: direction, nodes: finalNodes, edges: edges)
    }

    private static func splitEdgeLine(_ line: String) -> (lhs: String, rhs: String, label: String?, dashed: Bool)? {
        // `-- text -->` or `-. text .->`
        if let midStart = line.range(of: "-- "),
           let midEnd = line.range(of: " -->", range: midStart.upperBound..<line.endIndex) {
            let lhs = String(line[..<midStart.lowerBound])
            let lbl = String(line[midStart.upperBound..<midEnd.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rhs = String(line[midEnd.upperBound...])
            return (lhs, rhs, lbl.isEmpty ? nil : lbl, false)
        }

        let operators: [(op: String, dashed: Bool)] = [
            ("-.->", true), ("==>", false), ("-->", false), ("---", false), ("->", false)
        ]
        for item in operators {
            if let r = line.range(of: item.op) {
                let lhs = String(line[..<r.lowerBound])
                var rhs = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                var label: String?
                if rhs.hasPrefix("|"), let secondBar = rhs.dropFirst().firstIndex(of: "|") {
                    label = String(rhs[rhs.index(after: rhs.startIndex)..<secondBar]).trimmingCharacters(in: .whitespaces)
                    rhs = String(rhs[rhs.index(after: secondBar)...]).trimmingCharacters(in: .whitespaces)
                }
                return (lhs, rhs, label, item.dashed)
            }
        }
        return nil
    }

    private static func parseNodeToken(_ token: String) -> (id: String, label: String, shape: NodeShape, hasExplicitLabel: Bool) {
        let delimiters: [(open: String, close: String, shape: NodeShape)] = [
            ("([", "])", .stadium),
            ("((", "))", .circle),
            ("[", "]", .rect),
            ("(", ")", .rounded),
            ("{", "}", .diamond)
        ]
        for d in delimiters {
            if let openRange = token.range(of: d.open),
               token.hasSuffix(d.close),
               openRange.lowerBound > token.startIndex {
                let id = String(token[..<openRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let endIdx = token.index(token.endIndex, offsetBy: -d.close.count)
                guard openRange.upperBound <= endIdx else { continue }
                var lbl = String(token[openRange.upperBound..<endIdx]).trimmingCharacters(in: .whitespaces)
                if lbl.hasPrefix("\"") && lbl.hasSuffix("\"") && lbl.count >= 2 {
                    lbl = String(lbl.dropFirst().dropLast())
                }
                return (id, lbl.isEmpty ? id : lbl, d.shape, true)
            }
        }
        return (token, token, .rounded, false)
    }
}

// MARK: - 5. SwiftUI 富文本、公式、流程图与可折叠长文卡片视图

#if os(macOS) || os(iOS)
/// 气泡内智能消息视图：
/// - 纯短句与单个行内公式保持轻盈水滴对话排版；
/// - 纯 Emoji（1~3 个）自动放大为贴纸表情态；
/// - 长篇技术文本、多段 Markdown、数学公式块、流程图、代码块或表格自动切换为高对比度磨砂文稿卡，
///   支持自动折叠省略 + 一键「展开全文 / 收起」+「阅读视图」弹窗。
public struct CollapsibleRichMessageView: View {
    public let source: String
    public let isOutgoing: Bool

    @Environment(\.colorScheme) private var scheme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    #endif
    @State private var document: ParsedRichDocument
    @State private var isExpanded = false
    @State private var showReaderSheet = false

    public init(_ source: String, isOutgoing: Bool = false) {
        self.source = source
        self.isOutgoing = isOutgoing
        self._document = State(initialValue: ParsedRichDocument(source))
    }

    public var body: some View {
        Group {
            if Self.isJumboEmoji(source) {
                Text(verbatim: source.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.system(size: 40))
                    .padding(.vertical, 2)
            } else if document.isStructuredCardPreferred {
                structuredDocumentCard
            } else {
                RichBlocksStackView(blocks: document.blocks)
            }
        }
        .onChange(of: source) { _, newValue in
            document = ParsedRichDocument(newValue)
            isExpanded = false
        }
        .sheet(isPresented: $showReaderSheet) {
            RichMessageReaderSheet(source: source, document: document)
        }
    }

    private var structuredDocumentCard: some View {
        let collapses = document.shouldAutoCollapse
        let cardTextColor = scheme == .dark ? Color(white: 0.95) : Color(red: 0.055, green: 0.105, blue: 0.175)
        let cardBg = scheme == .dark
            ? Color(red: 0.065, green: 0.110, blue: 0.195).opacity(0.95)
            : Color.white.opacity(0.96)

        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                RichBlocksStackView(blocks: document.blocks)
                    .foregroundStyle(cardTextColor)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(maxHeight: (collapses && !isExpanded) ? 215 : nil, alignment: .topLeading)
                    .clipped()

                if collapses && !isExpanded {
                    LinearGradient(
                        colors: [cardBg.opacity(0), cardBg.opacity(0.92), cardBg],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 58)
                    .allowsHitTesting(false)
                }
            }

            Divider().opacity(0.35)

            cardFooter(collapses: collapses, cardTextColor: cardTextColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
        }
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(cardBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    isOutgoing ? Color.white.opacity(0.45) : Color.primary.opacity(0.10),
                    lineWidth: 0.9
                )
        )
        #if os(macOS)
        .frame(idealWidth: 480, maxWidth: 540, alignment: .leading)
        #else
        .frame(maxWidth: (hSize == .regular || vSize == .compact) ? 450 : 340, alignment: .leading)
        #endif
    }

    @ViewBuilder
    private func cardFooter(collapses: Bool, cardTextColor: Color) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    if document.hasMath {
                        badgePill(icon: "function", text: "公式")
                    }
                    if document.hasDiagram {
                        badgePill(icon: "point.3.connected.trianglepath.dotted", text: "流程图")
                    }
                    lineCountLabel(cardTextColor: cardTextColor)
                }

                Spacer(minLength: 6)

                if collapses {
                    expandButton(fullWidth: false)
                }
                readerButton(cardTextColor: cardTextColor, fullWidth: false)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    if document.hasMath {
                        badgePill(icon: "function", text: "公式")
                    }
                    if document.hasDiagram {
                        badgePill(icon: "point.3.connected.trianglepath.dotted", text: "流程图")
                    }
                    Spacer(minLength: 6)
                    lineCountLabel(cardTextColor: cardTextColor)
                }

                HStack(spacing: 8) {
                    if collapses {
                        expandButton(fullWidth: true)
                    }
                    readerButton(cardTextColor: cardTextColor, fullWidth: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if document.hasMath {
                        badgePill(icon: "function", text: "公式")
                    }
                    if document.hasDiagram {
                        badgePill(icon: "point.3.connected.trianglepath.dotted", text: "流程图")
                    }
                }
                lineCountLabel(cardTextColor: cardTextColor)
                if collapses {
                    expandButton(fullWidth: true)
                }
                readerButton(cardTextColor: cardTextColor, fullWidth: true)
            }
        }
    }

    private func lineCountLabel(cardTextColor: Color) -> some View {
        Text("\(document.lineCount) 行")
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(cardTextColor.opacity(0.55))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: true)
    }

    private func expandButton(fullWidth: Bool) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                Text(isExpanded ? "收起" : "展开全文")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: true)
            .foregroundStyle(Color(red: 0.012, green: 0.518, blue: 0.780))
            .padding(.horizontal, 10)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: fullWidth ? 28 : 24)
            .background(Color(red: 0.055, green: 0.647, blue: 0.914).opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: !fullWidth, vertical: true)
    }

    private func readerButton(cardTextColor: Color, fullWidth: Bool) -> some View {
        Button {
            showReaderSheet = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 9.5, weight: .bold))
                Text("阅读视图")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: true)
            .foregroundStyle(cardTextColor.opacity(0.78))
            .padding(.horizontal, 10)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: fullWidth ? 28 : 24)
            .background(cardTextColor.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: !fullWidth, vertical: true)
    }

    private func badgePill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .imageScale(.small)
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(Color(red: 0.012, green: 0.518, blue: 0.780))
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Color(red: 0.055, green: 0.647, blue: 0.914).opacity(0.12), in: Capsule())
        .fixedSize(horizontal: true, vertical: true)
    }

    public static func isJumboEmoji(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 3 else { return false }
        return trimmed.allSatisfy { ch in
            ch.unicodeScalars.contains { scalar in
                scalar.properties.isEmojiPresentation || scalar.value >= 0x1F300
            }
        }
    }
}

public struct RichMessageReaderSheet: View {
    public let source: String
    public let document: ParsedRichDocument
    @Environment(\.dismiss) private var dismiss
    @State private var showRawSource = false

    public init(source: String, document: ParsedRichDocument? = nil) {
        self.source = source
        self.document = document ?? ParsedRichDocument(source)
    }

    public var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    readerTitle
                    Spacer(minLength: 8)
                    readerModePicker
                        .frame(width: 140)
                    CopyTextButton(source)
                        .font(.system(size: 12, weight: .medium))
                        .imageScale(.small)
                        .lineLimit(1)
                        .fixedSize()
                    Button("关闭") { dismiss() }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        readerTitle
                        Spacer(minLength: 8)
                        CopyTextButton(source)
                            .font(.system(size: 12, weight: .medium))
                            .imageScale(.small)
                            .lineLimit(1)
                            .fixedSize()
                        Button("关闭") { dismiss() }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    readerModePicker
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                Group {
                    if showRawSource {
                        Text(verbatim: source)
                            .font(.system(size: 13, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        RichBlocksStackView(blocks: document.blocks)
                            .font(.system(size: 14.5))
                            .textSelection(.enabled)
                            .frame(maxWidth: 740, alignment: .leading)
                    }
                }
                #if os(iOS)
                .padding(16)
                #else
                .padding(24)
                #endif
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        #if os(macOS)
        .frame(minWidth: 660, idealWidth: 820, minHeight: 500, idealHeight: 680)
        #endif
    }

    private var readerTitle: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.richtext")
                .foregroundStyle(Color(red: 0.055, green: 0.647, blue: 0.914))
            Text("富文本阅读视图")
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private var readerModePicker: some View {
        Picker("", selection: $showRawSource) {
            Text("渲染").tag(false)
            Text("源码").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

public struct RichBlocksStackView: View {
    public let blocks: [RichBlock]

    public init(blocks: [RichBlock]) {
        self.blocks = blocks
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                RichSingleBlockView(block: block)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct RichSingleBlockView: View {
    let block: RichBlock

    @ViewBuilder
    var body: some View {
        switch block {
        case .heading(let level, let segments):
            RichInlineFlowView(segments: segments)
                .font(.system(size: CGFloat(max(14, 24 - level * 2)), weight: .bold))
                .padding(.top, level <= 2 ? 4 : 1)

        case .paragraph(let segments):
            RichInlineFlowView(segments: segments)

        case .mathBlock(let latex):
            ScrollView(.horizontal, showsIndicators: false) {
                MathNodeView(node: MathLaTeXParser.parse(latex), fontSize: 16, displayMode: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )

        case .mermaid(let code):
            MermaidDiagramView(code: code)

        case .codeBlock(let language, let code):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: (language ?? "CODE").uppercased())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .opacity(0.65)
                    Spacer()
                    CopyTextButton(code)
                        .font(.system(size: 11))
                }
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(verbatim: code)
                        .font(.system(size: 12, design: .monospaced))
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )

        case .callout(let kind, let inner):
            let tint = calloutColor(kind)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: kind.iconName)
                        .font(.system(size: 12, weight: .bold))
                    Text(kind.title)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(tint)
                RichBlocksStackView(blocks: inner)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(tint.opacity(0.32), lineWidth: 1)
            )

        case .blockquote(let inner):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(red: 0.055, green: 0.647, blue: 0.914).opacity(0.65))
                    .frame(width: 3)
                RichBlocksStackView(blocks: inner)
                    .opacity(0.88)
            }
            .fixedSize(horizontal: false, vertical: true)

        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let checked = item.checked {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(checked ? Color(red: 0.06, green: 0.72, blue: 0.50) : .secondary)
                        } else {
                            Text(verbatim: ordered ? "\(idx + 1)." : "•")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .opacity(0.7)
                                .frame(minWidth: 16, alignment: .trailing)
                        }
                        RichInlineFlowView(segments: item.segments)
                    }
                }
            }

        case .table(let headers, let rows):
            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(headers.indices, id: \.self) { c in
                            RichInlineFlowView(segments: headers[c])
                                .font(.system(size: 12, weight: .bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(minWidth: 78, alignment: .leading)
                                .background(Color.primary.opacity(0.07))
                                .overlay(Rectangle().stroke(Color.primary.opacity(0.14), lineWidth: 0.5))
                        }
                    }
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(headers.indices, id: \.self) { c in
                                let segs = c < rows[r].count ? rows[r][c] : []
                                RichInlineFlowView(segments: segs)
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .frame(minWidth: 78, alignment: .leading)
                                    .overlay(Rectangle().stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.primary.opacity(0.16), lineWidth: 0.8))
            }

        case .divider:
            Divider()
        }
    }

    private func calloutColor(_ kind: RichCalloutKind) -> Color {
        switch kind {
        case .note: return Color(red: 0.055, green: 0.647, blue: 0.914)
        case .tip: return Color(red: 0.063, green: 0.725, blue: 0.506)
        case .important: return Color(red: 0.486, green: 0.365, blue: 0.980)
        case .warning: return Color(red: 0.945, green: 0.620, blue: 0.075)
        case .caution: return Color(red: 0.937, green: 0.267, blue: 0.267)
        }
    }
}

/// 行内混排渲染：纯文本 + 代码胶囊 + 复杂数学公式（分式/根号/上下标）自然混排。
private struct RichInlineFlowView: View {
    let segments: [RichInlineSegment]

    var body: some View {
        if canFlattenAsSingleText {
            Text(buildAttributedString())
                .fixedSize(horizontal: false, vertical: true)
        } else {
            WrappingInlineHStack(spacing: 3, lineSpacing: 5) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    switch seg {
                    case .markdownText(let raw):
                        Text(Self.attributedMarkdown(raw))
                    case .inlineCode(let code):
                        Text(verbatim: code)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                    case .inlineMath(let latex):
                        MathNodeView(node: MathLaTeXParser.parse(latex), fontSize: 13.5, displayMode: false)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
        }
    }

    /// 若不含需要多维排版的分式/根号/矩阵，直接合成单个 AttributedString 以获得原生字符折行性能。
    private var canFlattenAsSingleText: Bool {
        for seg in segments {
            if case .inlineMath(let latex) = seg {
                if latex.contains("\\frac") || latex.contains("\\dfrac") || latex.contains("\\sqrt") || latex.contains("\\begin") {
                    return false
                }
            }
        }
        return true
    }

    private func buildAttributedString() -> AttributedString {
        var total = AttributedString()
        for seg in segments {
            switch seg {
            case .markdownText(let raw):
                total.append(Self.attributedMarkdown(raw))
            case .inlineCode(let code):
                var a = AttributedString(code)
                a.font = .system(size: 12.5, design: .monospaced)
                a.backgroundColor = .primary.opacity(0.09)
                total.append(a)
            case .inlineMath(let latex):
                total.append(Self.attributedSimpleMath(MathLaTeXParser.parse(latex)))
            }
        }
        return total
    }

    static func attributedMarkdown(_ raw: String) -> AttributedString {
        if let parsed = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            var sanitized = parsed
            for run in parsed.runs {
                if let link = run.link, !MarkdownDocument.isSafeLink(link) {
                    sanitized[run.range].link = nil
                }
            }
            return sanitized
        }
        return AttributedString(raw)
    }

    static func attributedSimpleMath(_ node: MathASTNode, scale: CGFloat = 13.5, baseline: CGFloat = 0) -> AttributedString {
        switch node {
        case .group(let list):
            var out = AttributedString()
            for item in list { out.append(attributedSimpleMath(item, scale: scale, baseline: baseline)) }
            return out
        case .symbol(let s, let italic):
            var a = AttributedString(s)
            a.font = italic
                ? .system(size: scale, weight: .regular, design: .serif).italic()
                : .system(size: scale, weight: .regular, design: .serif)
            a.baselineOffset = baseline
            return a
        case .textRun(let s):
            var a = AttributedString(s)
            a.font = .system(size: scale * 0.94, weight: .medium, design: .default)
            a.baselineOffset = baseline
            return a
        case .script(let base, let sub, let sup):
            var out = attributedSimpleMath(base, scale: scale, baseline: baseline)
            if let sub {
                out.append(attributedSimpleMath(sub, scale: max(9.5, scale * 0.74), baseline: baseline - scale * 0.22))
            }
            if let sup {
                out.append(attributedSimpleMath(sup, scale: max(9.5, scale * 0.74), baseline: baseline + scale * 0.34))
            }
            return out
        case .bigOp(let glyph, let sub, let sup):
            var out = AttributedString(glyph)
            out.font = .system(size: scale * 1.12, weight: .medium, design: .serif)
            out.baselineOffset = baseline
            if let sub {
                out.append(attributedSimpleMath(sub, scale: max(9.5, scale * 0.72), baseline: baseline - scale * 0.22))
            }
            if let sup {
                out.append(attributedSimpleMath(sup, scale: max(9.5, scale * 0.72), baseline: baseline + scale * 0.34))
            }
            return out
        case .accent(let mark, let inner):
            var out = attributedSimpleMath(inner, scale: scale, baseline: baseline)
            out.append(AttributedString(mark))
            return out
        case .delimited(let l, let body, let r):
            var out = AttributedString(l)
            out.append(attributedSimpleMath(body, scale: scale, baseline: baseline))
            out.append(AttributedString(r))
            return out
        case .fraction(let n, let d):
            var out = attributedSimpleMath(n, scale: scale * 0.88, baseline: baseline + 2)
            out.append(AttributedString("⁄"))
            out.append(attributedSimpleMath(d, scale: scale * 0.88, baseline: baseline - 2))
            return out
        case .root(_, let b):
            var out = AttributedString("√(")
            out.append(attributedSimpleMath(b, scale: scale, baseline: baseline))
            out.append(AttributedString(")"))
            return out
        case .matrix:
            return AttributedString("[…]")
        }
    }
}

/// 自适应折行布局（用于含分式/根号的行内图文公式混排）。
private struct WrappingInlineHStack: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 480
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var usedMaxW: CGFloat = 0

        for sub in subviews {
            let sz = sub.sizeThatFits(.init(width: maxW, height: nil))
            if x > 0 && x + sz.width > maxW {
                usedMaxW = max(usedMaxW, x)
                x = 0
                y += rowH + lineSpacing
                rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
        usedMaxW = max(usedMaxW, max(0, x - spacing))
        return CGSize(width: min(maxW, usedMaxW), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0

        for sub in subviews {
            let sz = sub.sizeThatFits(.init(width: bounds.width, height: nil))
            if x > bounds.minX && x + sz.width > bounds.maxX {
                x = bounds.minX
                y += rowH + lineSpacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

/// 二维数学公式排版组件（支持分式分子分母、根号横线、上下限大算子、矩阵与上下标）。
public struct MathNodeView: View {
    public let node: MathASTNode
    public var fontSize: CGFloat = 15
    public var displayMode: Bool = false

    public init(node: MathASTNode, fontSize: CGFloat = 15, displayMode: Bool = false) {
        self.node = node
        self.fontSize = fontSize
        self.displayMode = displayMode
    }

    @ViewBuilder
    public var body: some View {
        switch node {
        case .group(let list):
            HStack(alignment: .center, spacing: 1.5) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, item in
                    MathNodeView(node: item, fontSize: fontSize, displayMode: displayMode)
                }
            }

        case .symbol(let s, let italic):
            Text(verbatim: s)
                .font(italic
                    ? .system(size: fontSize, weight: .regular, design: .serif).italic()
                    : .system(size: fontSize, weight: .regular, design: .serif))

        case .textRun(let s):
            Text(verbatim: s)
                .font(.system(size: fontSize * 0.92, weight: .medium))

        case .fraction(let num, let den):
            VStack(spacing: 2) {
                MathNodeView(node: num, fontSize: max(10, fontSize * 0.84), displayMode: false)
                Rectangle()
                    .fill(Color.primary.opacity(0.78))
                    .frame(height: 1)
                MathNodeView(node: den, fontSize: max(10, fontSize * 0.84), displayMode: false)
            }
            .fixedSize()
            .padding(.horizontal, 2)

        case .root(let degree, let radicand):
            HStack(alignment: .bottom, spacing: 1) {
                if let degree {
                    MathNodeView(node: degree, fontSize: max(8.5, fontSize * 0.62), displayMode: false)
                        .offset(y: -fontSize * 0.42)
                }
                Text("√")
                    .font(.system(size: fontSize * 1.18, weight: .regular, design: .serif))
                MathNodeView(node: radicand, fontSize: fontSize * 0.95, displayMode: false)
                    .padding(.top, 2)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.75))
                            .frame(height: 1)
                    }
            }

        case .script(let base, let sub, let sup):
            HStack(alignment: .center, spacing: 1) {
                MathNodeView(node: base, fontSize: fontSize, displayMode: false)
                VStack(alignment: .leading, spacing: 0) {
                    if let sup {
                        MathNodeView(node: sup, fontSize: max(9, fontSize * 0.68), displayMode: false)
                    }
                    if let sub {
                        MathNodeView(node: sub, fontSize: max(9, fontSize * 0.68), displayMode: false)
                    }
                }
                .offset(y: sup != nil && sub == nil ? -fontSize * 0.28 : (sub != nil && sup == nil ? fontSize * 0.24 : 0))
            }

        case .bigOp(let glyph, let sub, let sup):
            if displayMode {
                VStack(spacing: 1) {
                    if let sup {
                        MathNodeView(node: sup, fontSize: max(9, fontSize * 0.66), displayMode: false)
                    }
                    Text(verbatim: glyph)
                        .font(.system(size: glyph.count > 1 ? fontSize : fontSize * 1.45, weight: .regular, design: .serif))
                    if let sub {
                        MathNodeView(node: sub, fontSize: max(9, fontSize * 0.66), displayMode: false)
                    }
                }
                .padding(.horizontal, 2)
            } else {
                HStack(alignment: .center, spacing: 1.5) {
                    Text(verbatim: glyph)
                        .font(.system(size: glyph.count > 1 ? fontSize * 0.95 : fontSize * 1.15, weight: .regular, design: .serif))
                    if sub != nil || sup != nil {
                        VStack(alignment: .leading, spacing: 0) {
                            if let sup { MathNodeView(node: sup, fontSize: max(8.5, fontSize * 0.65), displayMode: false) }
                            if let sub { MathNodeView(node: sub, fontSize: max(8.5, fontSize * 0.65), displayMode: false) }
                        }
                    }
                }
            }

        case .accent(let mark, let inner):
            MathNodeView(node: inner, fontSize: fontSize, displayMode: false)
                .overlay(alignment: .top) {
                    Text(verbatim: mark)
                        .font(.system(size: fontSize))
                        .offset(y: -fontSize * 0.35)
                }

        case .delimited(let left, let inner, let right):
            HStack(alignment: .center, spacing: 2) {
                if !left.isEmpty {
                    Text(verbatim: left)
                        .font(.system(size: fontSize * 1.15, weight: .light, design: .serif))
                }
                MathNodeView(node: inner, fontSize: fontSize, displayMode: displayMode)
                if !right.isEmpty {
                    Text(verbatim: right)
                        .font(.system(size: fontSize * 1.15, weight: .light, design: .serif))
                }
            }

        case .matrix(let rows, let left, let right):
            HStack(alignment: .center, spacing: 4) {
                if !left.isEmpty {
                    Text(verbatim: left)
                        .font(.system(size: fontSize * CGFloat(max(1.3, Double(rows.count) * 0.85)), weight: .ultraLight, design: .serif))
                }
                Grid(alignment: .center, horizontalSpacing: 12, verticalSpacing: 5) {
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(rows[r].indices, id: \.self) { c in
                                MathNodeView(node: rows[r][c], fontSize: fontSize * 0.9, displayMode: false)
                            }
                        }
                    }
                }
                if !right.isEmpty {
                    Text(verbatim: right)
                        .font(.system(size: fontSize * CGFloat(max(1.3, Double(rows.count) * 0.85)), weight: .ultraLight, design: .serif))
                }
            }
            .padding(.vertical, 3)
        }
    }
}

/// 原生矢量 Mermaid 流程图 / 时序图视图。
public struct MermaidDiagramView: View {
    public let code: String
    @State private var showCode = false

    public init(code: String) {
        self.code = code
    }

    private var model: MermaidGraphModel { MermaidGraphModel(code) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.055, green: 0.647, blue: 0.914))
                Text("FLOWCHART")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .opacity(0.75)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 6)
                Button(showCode ? "图形" : "源码") {
                    showCode.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color(red: 0.055, green: 0.647, blue: 0.914))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Color(red: 0.055, green: 0.647, blue: 0.914).opacity(0.10), in: Capsule())

                CopyTextButton(code)
                    .font(.system(size: 10.5, weight: .medium))
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }

            if showCode || model.kind == nil {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(verbatim: code)
                        .font(.system(size: 11.5, design: .monospaced))
                }
            } else if let kind = model.kind {
                ScrollView([.horizontal], showsIndicators: true) {
                    switch kind {
                    case .flowchart(let dir, let nodes, let edges):
                        FlowchartCanvas(direction: dir, nodes: nodes, edges: edges)
                    case .sequence(let participants, let messages):
                        SequenceDiagramCanvas(participants: participants, messages: messages)
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(red: 0.055, green: 0.647, blue: 0.914).opacity(0.22), lineWidth: 0.8)
        )
    }
}

private struct FlowchartCanvas: View {
    let direction: MermaidGraphModel.Direction
    let nodes: [MermaidGraphModel.Node]
    let edges: [MermaidGraphModel.Edge]

    private let nodeW: CGFloat = 136
    private let nodeH: CGFloat = 40
    private let hGap: CGFloat = 54
    private let vGap: CGFloat = 46

    var body: some View {
        let layout = computePositions()
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                let strokeColor = Color(red: 0.055, green: 0.647, blue: 0.914)
                for edge in edges {
                    guard let fromCenter = layout.centers[edge.from],
                          let toCenter = layout.centers[edge.to] else { continue }
                    let (start, end) = clippedEndpoints(from: fromCenter, to: toCenter)
                    var path = Path()
                    path.move(to: start)
                    let control2: CGPoint
                    if direction == .topDown {
                        let midY = (start.y + end.y) / 2
                        control2 = CGPoint(x: end.x, y: midY)
                        path.addCurve(to: end, control1: CGPoint(x: start.x, y: midY), control2: control2)
                    } else {
                        let midX = (start.x + end.x) / 2
                        control2 = CGPoint(x: midX, y: end.y)
                        path.addCurve(to: end, control1: CGPoint(x: midX, y: start.y), control2: control2)
                    }
                    let style = StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: edge.dashed ? [5, 4] : [])
                    context.stroke(path, with: .color(strokeColor.opacity(0.75)), style: style)
                    drawArrowHead(context: &context, tip: end, from: control2, color: strokeColor)

                    if let label = edge.label, !label.isEmpty {
                        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 7)
                        context.draw(
                            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary),
                            at: mid
                        )
                    }
                }
            }
            .frame(width: layout.size.width, height: layout.size.height)

            ForEach(nodes) { node in
                if let c = layout.centers[node.id] {
                    nodeView(node)
                        .frame(width: nodeW, height: nodeH)
                        .position(c)
                }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .padding(6)
    }

    @ViewBuilder
    private func nodeView(_ node: MermaidGraphModel.Node) -> some View {
        let accent = Color(red: 0.055, green: 0.647, blue: 0.914)
        ZStack {
            switch node.shape {
            case .diamond:
                DiamondNodeShape()
                    .fill(accent.opacity(0.14))
                    .overlay(DiamondNodeShape().stroke(accent.opacity(0.65), lineWidth: 1.2))
            case .stadium, .circle:
                Capsule()
                    .fill(accent.opacity(0.14))
                    .overlay(Capsule().stroke(accent.opacity(0.65), lineWidth: 1.2))
            case .rect:
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(accent.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(accent.opacity(0.62), lineWidth: 1.2))
            case .rounded:
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(accent.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(0.62), lineWidth: 1.2))
            }
            Text(node.label)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
        }
    }

    private func computePositions() -> (centers: [String: CGPoint], size: CGSize) {
        let maxLayer = max(nodes.map(\.layer).max() ?? 0, 0)
        var layerCounts: [Int: Int] = [:]
        for n in nodes { layerCounts[n.layer, default: 0] += 1 }
        let maxBreadth = max(layerCounts.values.max() ?? 1, 1)

        var centers: [String: CGPoint] = [:]
        if direction == .topDown {
            let totalW = max(CGFloat(maxBreadth) * nodeW + CGFloat(max(0, maxBreadth - 1)) * hGap + 24, 180)
            let totalH = max(CGFloat(maxLayer + 1) * nodeH + CGFloat(maxLayer) * vGap + 24, 72)
            for n in nodes {
                let count = layerCounts[n.layer] ?? 1
                let rowW = CGFloat(count) * nodeW + CGFloat(max(0, count - 1)) * hGap
                let startX = (totalW - rowW) / 2 + nodeW / 2
                let x = startX + CGFloat(n.orderInLayer) * (nodeW + hGap)
                let y = 12 + nodeH / 2 + CGFloat(n.layer) * (nodeH + vGap)
                centers[n.id] = CGPoint(x: x, y: y)
            }
            return (centers, CGSize(width: totalW, height: totalH))
        } else {
            let totalW = max(CGFloat(maxLayer + 1) * nodeW + CGFloat(maxLayer) * hGap + 24, 180)
            let totalH = max(CGFloat(maxBreadth) * nodeH + CGFloat(max(0, maxBreadth - 1)) * vGap + 24, 72)
            for n in nodes {
                let count = layerCounts[n.layer] ?? 1
                let colH = CGFloat(count) * nodeH + CGFloat(max(0, count - 1)) * vGap
                let startY = (totalH - colH) / 2 + nodeH / 2
                let x = 12 + nodeW / 2 + CGFloat(n.layer) * (nodeW + hGap)
                let y = startY + CGFloat(n.orderInLayer) * (nodeH + vGap)
                centers[n.id] = CGPoint(x: x, y: y)
            }
            return (centers, CGSize(width: totalW, height: totalH))
        }
    }

    private func clippedEndpoints(from a: CGPoint, to b: CGPoint) -> (CGPoint, CGPoint) {
        if direction == .topDown {
            let sy = a.y <= b.y ? a.y + nodeH / 2 : a.y - nodeH / 2
            let ey = a.y <= b.y ? b.y - nodeH / 2 : b.y + nodeH / 2
            return (CGPoint(x: a.x, y: sy), CGPoint(x: b.x, y: ey))
        } else {
            let sx = a.x <= b.x ? a.x + nodeW / 2 : a.x - nodeW / 2
            let ex = a.x <= b.x ? b.x - nodeW / 2 : b.x + nodeW / 2
            return (CGPoint(x: sx, y: a.y), CGPoint(x: ex, y: b.y))
        }
    }

    private func drawArrowHead(context: inout GraphicsContext, tip: CGPoint, from: CGPoint, color: Color) {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        let len: CGFloat = 7
        var arrow = Path()
        arrow.move(to: tip)
        arrow.addLine(to: CGPoint(x: tip.x - len * cos(angle - .pi / 6), y: tip.y - len * sin(angle - .pi / 6)))
        arrow.addLine(to: CGPoint(x: tip.x - len * cos(angle + .pi / 6), y: tip.y - len * sin(angle + .pi / 6)))
        arrow.closeSubpath()
        context.fill(arrow, with: .color(color))
    }
}

private struct DiamondNodeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

private struct SequenceDiagramCanvas: View {
    let participants: [String]
    let messages: [MermaidGraphModel.SequenceMessage]

    private let colW: CGFloat = 140
    private let rowH: CGFloat = 42

    var body: some View {
        let width = max(220, CGFloat(participants.count) * colW + 20)
        let height = CGFloat(messages.count + 1) * rowH + 46
        let accent = Color(red: 0.055, green: 0.647, blue: 0.914)

        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for idx in participants.indices {
                    let x = 10 + colW / 2 + CGFloat(idx) * colW
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 38))
                    line.addLine(to: CGPoint(x: x, y: height - 10))
                    context.stroke(line, with: .color(Color.primary.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }

                for (mIdx, msg) in messages.enumerated() {
                    guard let fi = participants.firstIndex(of: msg.from),
                          let ti = participants.firstIndex(of: msg.to) else { continue }
                    let x1 = 10 + colW / 2 + CGFloat(fi) * colW
                    let x2 = 10 + colW / 2 + CGFloat(ti) * colW
                    let y = 62 + CGFloat(mIdx) * rowH
                    var p = Path()
                    p.move(to: CGPoint(x: x1, y: y))
                    p.addLine(to: CGPoint(x: x2, y: y))
                    context.stroke(p, with: .color(accent.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, dash: msg.dashed ? [5, 3] : []))
                    let dir: CGFloat = x2 >= x1 ? 1 : -1
                    var head = Path()
                    head.move(to: CGPoint(x: x2, y: y))
                    head.addLine(to: CGPoint(x: x2 - 7 * dir, y: y - 4))
                    head.addLine(to: CGPoint(x: x2 - 7 * dir, y: y + 4))
                    head.closeSubpath()
                    context.fill(head, with: .color(accent))
                    context.draw(
                        Text(msg.text).font(.system(size: 10.5, weight: .medium)),
                        at: CGPoint(x: (x1 + x2) / 2, y: y - 10)
                    )
                }
            }
            .frame(width: width, height: height)

            HStack(spacing: 0) {
                ForEach(participants, id: \.self) { actor in
                    Text(actor)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent.opacity(0.55), lineWidth: 1))
                        .frame(width: colW)
                }
            }
            .padding(.leading, 10)
            .padding(.top, 4)
        }
        .frame(width: width, height: height)
    }
}
#endif
