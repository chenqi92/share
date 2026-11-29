//! 富文本 Markdown 渲染器（GTK4）：
//! - 修复 KaTeX 网页复制产生的竖排碎裂公式（如 `S\ndialog\n(\nt\n)\nS\ndialog\n(t)` -> `$S_{\text{dialog}}(t)$`）
//! - 支持标题、表格、引用与 GitHub Callout (`> [!NOTE]` 等)、带一键复制的代码块
//! - 支持 LaTeX 数学公式（`$...$`、`$$...$$`、上下标、希腊字母、符号与 `\frac{a}{b}` 叠式分式）
//! - 支持 Mermaid 流程图 / 时序图（````mermaid` `graph` / `flowchart` / `sequenceDiagram` 可视化节点连线卡片）
//! - 超长消息（> 10 行或 > 400 字符）自动折叠为 ~220px 高对比度毛玻璃卡片，提供「展开全文 / 收起」与「阅读视图」弹窗

use adw::prelude::*;
use std::cell::Cell;
use std::rc::Rc;

const COLLAPSE_LINE_LIMIT: usize = 10;
const COLLAPSE_CHAR_LIMIT: usize = 400;

#[derive(Debug, Clone)]
pub enum MdBlock {
    Heading { level: u8, text: String },
    Paragraph(String),
    CodeBlock { lang: String, code: String },
    Mermaid { code: String },
    MathBlock { expr: String },
    Callout { kind: String, title: String, body: String },
    Blockquote(String),
    List(Vec<(Option<usize>, String)>),
    Table { headers: Vec<String>, rows: Vec<Vec<String>> },
}

/// 判断文本是否属于需要折叠的长消息（> 10 行或 > 400 字符）。
pub fn is_long_message(text: &str) -> bool {
    text.lines().count() > COLLAPSE_LINE_LIMIT || text.chars().count() > COLLAPSE_CHAR_LIMIT
}

/// 判断文本是否包含结构化 Markdown / 公式 / KaTeX 碎裂块。
pub fn has_rich_syntax(text: &str) -> bool {
    let normalized = normalize_katex_paste(text);
    if normalized != text {
        return true;
    }
    text.contains("```")
        || text.contains("$$")
        || text.contains("\\frac")
        || text.contains("\\[")
        || has_inline_dollar_math(text)
        || text.lines().any(|l| {
            let t = l.trim_start();
            t.starts_with("# ")
                || t.starts_with("## ")
                || t.starts_with("### ")
                || t.starts_with("#### ")
                || t.starts_with("> ")
                || t.starts_with("- ")
                || t.starts_with("* ")
                || (t.starts_with('|') && t.ends_with('|') && t.len() > 2)
        })
}

fn has_inline_dollar_math(s: &str) -> bool {
    let bytes = s.as_bytes();
    let mut first = None;
    for (i, &b) in bytes.iter().enumerate() {
        if b == b'$' && (i == 0 || bytes[i - 1] != b'\\') {
            if let Some(start) = first {
                if i > start + 1 {
                    let inner = &s[start + 1..i];
                    if !inner.starts_with(' ') && !inner.ends_with(' ') && !inner.contains('\n') {
                        return true;
                    }
                }
                first = Some(i);
            } else {
                first = Some(i);
            }
        }
    }
    false
}

/// 归一化网页 KaTeX 复制粘贴产生的竖排碎裂片段。
/// 典型输入：`S\ndialog\n(\nt\n)\nS\ndialog\n(t)` -> `$S_{\text{dialog}}(t)$`
pub fn normalize_katex_paste(raw: &str) -> String {
    let text = raw.replace("\r\n", "\n");
    let lines: Vec<&str> = text.split('\n').collect();
    if lines.len() < 4 {
        return text;
    }

    let mut out: Vec<String> = Vec::with_capacity(lines.len());
    let mut i = 0;
    let mut in_fence = false;

    while i < lines.len() {
        let trimmed = lines[i].trim();
        if trimmed.starts_with("```") {
            in_fence = !in_fence;
            out.push(lines[i].to_string());
            i += 1;
            continue;
        }
        if in_fence {
            out.push(lines[i].to_string());
            i += 1;
            continue;
        }

        if is_katex_fragment_line(trimmed) {
            let start = i;
            while i < lines.len() && is_katex_fragment_line(lines[i].trim()) {
                i += 1;
            }
            let slice = &lines[start..i];
            if let Some(rebuilt) = try_rebuild_katex_run(slice) {
                out.push(rebuilt);
            } else {
                for l in slice {
                    out.push((*l).to_string());
                }
            }
        } else {
            out.push(lines[i].to_string());
            i += 1;
        }
    }

    out.join("\n")
}

fn is_katex_fragment_line(trimmed: &str) -> bool {
    if trimmed.is_empty() || trimmed.chars().count() > 20 {
        return false;
    }
    if trimmed.starts_with('#')
        || trimmed.starts_with("> ")
        || trimmed.starts_with("- ")
        || trimmed.starts_with("* ")
        || trimmed.starts_with("```")
        || (trimmed.starts_with('|') && trimmed.ends_with('|'))
    {
        return false;
    }
    if trimmed.contains(' ') {
        return false;
    }
    // 排除含中文句读或普通中文短句
    if trimmed.chars().any(|c| {
        matches!(c, '。' | '，' | '！' | '？' | '；' | '：')
            || ('\u{4E00}'..='\u{9FFF}').contains(&c)
    }) {
        return false;
    }
    trimmed.chars().all(|c| {
        c.is_ascii_alphanumeric()
            || matches!(
                c,
                '(' | ')' | '[' | ']' | '{' | '}' | '+' | '-' | '*' | '/' | '=' | '_' | '^' | ','
                    | '.' | '\\' | '<' | '>' | '|' | '\''
            )
            || ('\u{0370}'..='\u{03FF}').contains(&c)
            || ('\u{2200}'..='\u{22FF}').contains(&c)
    })
}

fn try_rebuild_katex_run(slice: &[&str]) -> Option<String> {
    let tokens: Vec<&str> = slice.iter().map(|s| s.trim()).collect();
    if tokens.len() < 4 {
        return None;
    }

    // 情况 A：KaTeX 双树复制重复（前半段拼接与后半段拼接完全一致）
    for mid in 2..tokens.len() {
        let left_joined: String = tokens[..mid].concat();
        let right_joined: String = tokens[mid..].concat();
        if !left_joined.is_empty() && left_joined == right_joined {
            let finer = if mid >= tokens.len() - mid {
                &tokens[..mid]
            } else {
                &tokens[mid..]
            };
            return Some(format!("${}$", assemble_math_tokens(finer)));
        }
    }

    // 情况 B：单树竖排碎裂（至少 4 行，且绝大多数为单字符符号/括号/变量）
    let single_char_count = tokens.iter().filter(|t| t.chars().count() == 1).count();
    let has_math_punct = tokens.iter().any(|t| {
        t.chars()
            .any(|c| matches!(c, '(' | ')' | '=' | '+' | '-' | '^' | '_'))
    });
    if single_char_count * 2 >= tokens.len() && has_math_punct {
        return Some(format!("${}$", assemble_math_tokens(&tokens)));
    }

    None
}

fn assemble_math_tokens(tokens: &[&str]) -> String {
    let mut out = String::new();
    let mut i = 0;
    while i < tokens.len() {
        let cur = tokens[i];
        let is_single_symbol = cur.chars().count() == 1
            && cur
                .chars()
                .next()
                .is_some_and(|c| c.is_ascii_alphabetic() || ('\u{0370}'..='\u{03FF}').contains(&c));

        if is_single_symbol && i + 1 < tokens.len() {
            let next = tokens[i + 1];
            let next_is_sub_word = next.len() >= 2
                && next.chars().all(|c| c.is_ascii_alphabetic());
            let next_is_sub_idx = next.len() == 1
                && next.chars().all(|c| c.is_ascii_digit())
                && (i + 2 >= tokens.len() || tokens[i + 2].starts_with('(') || tokens[i + 2] == "=");

            if next_is_sub_word {
                out.push_str(cur);
                out.push_str("_{\\text{");
                out.push_str(next);
                out.push_str("}}");
                i += 2;
                continue;
            } else if next_is_sub_idx {
                out.push_str(cur);
                out.push_str("_{");
                out.push_str(next);
                out.push('}');
                i += 2;
                continue;
            }
        }

        out.push_str(cur);
        i += 1;
    }
    out
}

/// 将归一化后的 Markdown 文本解析为结构化块列表。
pub fn parse_blocks(raw: &str) -> Vec<MdBlock> {
    let cleaned = normalize_katex_paste(raw);
    let lines: Vec<&str> = cleaned.lines().collect();
    let mut blocks = Vec::new();
    let mut i = 0;

    while i < lines.len() {
        let line = lines[i];
        let trimmed = line.trim();

        if trimmed.is_empty() {
            i += 1;
            continue;
        }

        // 1. Fenced code block / Mermaid
        if let Some(fence_lang) = trimmed.strip_prefix("```") {
            let lang = fence_lang.trim().to_ascii_lowercase();
            i += 1;
            let mut body_lines = Vec::new();
            while i < lines.len() && !lines[i].trim_start().starts_with("```") {
                body_lines.push(lines[i]);
                i += 1;
            }
            if i < lines.len() {
                i += 1;
            }
            let code = body_lines.join("\n");
            if lang == "mermaid" || looks_like_mermaid(&code) && lang.is_empty() {
                blocks.push(MdBlock::Mermaid { code });
            } else {
                blocks.push(MdBlock::CodeBlock { lang, code });
            }
            continue;
        }

        // 2. Display math $$ ... $$ or \[ ... \]
        if trimmed.starts_with("$$") || trimmed.starts_with("\\[") {
            let end_marker = if trimmed.starts_with("$$") { "$$" } else { "\\]" };
            let start_marker_len = 2;
            let after_open = trimmed[start_marker_len..].trim();
            if after_open.ends_with(end_marker) && after_open.len() >= end_marker.len() {
                let expr = after_open[..after_open.len() - end_marker.len()].trim().to_string();
                blocks.push(MdBlock::MathBlock { expr });
                i += 1;
                continue;
            }
            let mut expr_lines = Vec::new();
            if !after_open.is_empty() {
                expr_lines.push(after_open.to_string());
            }
            i += 1;
            while i < lines.len() {
                let t = lines[i].trim();
                if let Some(before_close) = t.strip_suffix(end_marker) {
                    if !before_close.trim().is_empty() {
                        expr_lines.push(before_close.trim().to_string());
                    }
                    i += 1;
                    break;
                }
                expr_lines.push(lines[i].to_string());
                i += 1;
            }
            blocks.push(MdBlock::MathBlock {
                expr: expr_lines.join(" ").trim().to_string(),
            });
            continue;
        }

        // 3. Heading
        if let Some((lvl, heading_text)) = parse_heading(trimmed) {
            blocks.push(MdBlock::Heading {
                level: lvl,
                text: heading_text.to_string(),
            });
            i += 1;
            continue;
        }

        // 4. Table
        if trimmed.starts_with('|')
            && trimmed.ends_with('|')
            && i + 1 < lines.len()
            && is_table_separator(lines[i + 1].trim())
        {
            let headers = split_table_row(trimmed);
            i += 2;
            let mut rows = Vec::new();
            while i < lines.len() {
                let rt = lines[i].trim();
                if rt.starts_with('|') && rt.ends_with('|') {
                    rows.push(split_table_row(rt));
                    i += 1;
                } else {
                    break;
                }
            }
            blocks.push(MdBlock::Table { headers, rows });
            continue;
        }

        // 5. Blockquote / GitHub Callout (> [!NOTE] ...)
        if trimmed.starts_with('>') {
            let mut q_lines = Vec::new();
            while i < lines.len() && lines[i].trim_start().starts_with('>') {
                let stripped = lines[i]
                    .trim_start()
                    .strip_prefix('>')
                    .unwrap_or("")
                    .trim_start();
                q_lines.push(stripped);
                i += 1;
            }
            if let Some(first) = q_lines.first() {
                if let Some((kind, inline_title)) = parse_callout_tag(first) {
                    let body = q_lines[1..].join("\n").trim().to_string();
                    let final_body = if body.is_empty() {
                        inline_title.clone()
                    } else {
                        body
                    };
                    let title = if !inline_title.is_empty() && final_body != inline_title {
                        inline_title
                    } else {
                        kind.clone()
                    };
                    blocks.push(MdBlock::Callout {
                        kind,
                        title,
                        body: final_body,
                    });
                    continue;
                }
            }
            blocks.push(MdBlock::Blockquote(q_lines.join("\n")));
            continue;
        }

        // 6. Bullet / Ordered List
        if let Some(first_item) = parse_list_item(trimmed) {
            let mut items = vec![first_item];
            i += 1;
            while i < lines.len() {
                if let Some(item) = parse_list_item(lines[i].trim()) {
                    items.push(item);
                    i += 1;
                } else {
                    break;
                }
            }
            blocks.push(MdBlock::List(items));
            continue;
        }

        // 7. Paragraph
        let mut para = vec![line];
        i += 1;
        while i < lines.len() {
            let nt = lines[i].trim();
            if nt.is_empty()
                || nt.starts_with("```")
                || nt.starts_with("$$")
                || nt.starts_with("\\[")
                || parse_heading(nt).is_some()
                || nt.starts_with('>')
                || parse_list_item(nt).is_some()
                || (nt.starts_with('|')
                    && nt.ends_with('|')
                    && i + 1 < lines.len()
                    && is_table_separator(lines[i + 1].trim()))
            {
                break;
            }
            para.push(lines[i]);
            i += 1;
        }
        blocks.push(MdBlock::Paragraph(para.join("\n")));
    }

    blocks
}

fn looks_like_mermaid(code: &str) -> bool {
    let first = code.lines().find(|l| !l.trim().is_empty()).unwrap_or("").trim();
    first.starts_with("graph ")
        || first.starts_with("flowchart ")
        || first.starts_with("sequenceDiagram")
}

fn parse_heading(trimmed: &str) -> Option<(u8, &str)> {
    let hashes = trimmed.bytes().take_while(|&b| b == b'#').count();
    if (1..=6).contains(&hashes) {
        let rest = &trimmed[hashes..];
        if let Some(title) = rest.strip_prefix(' ') {
            return Some((hashes as u8, title.trim()));
        }
    }
    None
}

fn is_table_separator(trimmed: &str) -> bool {
    if !(trimmed.starts_with('|') && trimmed.ends_with('|')) {
        return false;
    }
    let cells = split_table_row(trimmed);
    !cells.is_empty()
        && cells.iter().all(|c| {
            let t = c.trim();
            !t.is_empty() && t.chars().all(|ch| matches!(ch, '-' | ':' | ' ')) && t.contains('-')
        })
}

fn split_table_row(trimmed: &str) -> Vec<String> {
    let inner = trimmed.strip_prefix('|').unwrap_or(trimmed);
    let inner = inner.strip_suffix('|').unwrap_or(inner);
    inner.split('|').map(|c| c.trim().to_string()).collect()
}

fn parse_callout_tag(line: &str) -> Option<(String, String)> {
    let rest = line.trim().strip_prefix("[!")?;
    let close = rest.find(']')?;
    let kind = rest[..close].trim().to_ascii_uppercase();
    if matches!(
        kind.as_str(),
        "NOTE" | "TIP" | "IMPORTANT" | "WARNING" | "CAUTION"
    ) {
        let after = rest[close + 1..].trim().to_string();
        Some((kind, after))
    } else {
        None
    }
}

fn parse_list_item(trimmed: &str) -> Option<(Option<usize>, String)> {
    if let Some(rest) = trimmed
        .strip_prefix("- [x] ")
        .or_else(|| trimmed.strip_prefix("- [X] "))
    {
        return Some((None, format!("☑ {}", rest.trim())));
    }
    if let Some(rest) = trimmed.strip_prefix("- [ ] ") {
        return Some((None, format!("☐ {}", rest.trim())));
    }
    if let Some(rest) = trimmed
        .strip_prefix("- ")
        .or_else(|| trimmed.strip_prefix("* "))
        .or_else(|| trimmed.strip_prefix("+ "))
    {
        return Some((None, rest.trim().to_string()));
    }
    let digits = trimmed.bytes().take_while(|b| b.is_ascii_digit()).count();
    if digits > 0 && trimmed[digits..].starts_with(". ") {
        if let Ok(num) = trimmed[..digits].parse::<usize>() {
            return Some((Some(num), trimmed[digits + 2..].trim().to_string()));
        }
    }
    None
}

// ─── LaTeX 数学排版（Unicode 符号 + Pango 上下标 + 叠式分式）──────────────

/// 判断表达式顶层是否为 `\frac{num}{den}`，若是则拆出分子与分母供叠式分式组件渲染。
pub fn split_top_level_frac(expr: &str) -> Option<(String, String)> {
    let s = expr.trim();
    let rest = s.strip_prefix("\\frac")?.trim_start();
    let (num, after_num) = take_braced_group(rest)?;
    let (den, after_den) = take_braced_group(after_num.trim_start())?;
    if after_den.trim().is_empty() {
        Some((num, den))
    } else {
        None
    }
}

fn take_braced_group(s: &str) -> Option<(String, &str)> {
    let s = s.trim_start();
    if !s.starts_with('{') {
        return None;
    }
    let mut depth = 0usize;
    for (idx, ch) in s.char_indices() {
        match ch {
            '{' => depth += 1,
            '}' => {
                depth -= 1;
                if depth == 0 {
                    return Some((s[1..idx].to_string(), &s[idx + 1..]));
                }
            }
            _ => {}
        }
    }
    None
}

/// 把 LaTeX 数学表达式转为优雅的 Pango Markup（含希腊字母、运算符、斜体变量、上下标与行内分式）。
pub fn math_to_pango_markup(expr: &str) -> String {
    let mut s = expr.trim().to_string();
    // 展开 \text{...} / \mathrm{...}
    s = replace_braced_cmd(&s, "\\text", |inner| inner.to_string());
    s = replace_braced_cmd(&s, "\\mathrm", |inner| inner.to_string());
    s = replace_braced_cmd(&s, "\\mathbf", |inner| inner.to_string());
    s = replace_braced_cmd(&s, "\\sqrt", |inner| format!("√({})", inner));

    // 展开行内 \frac{a}{b} -> (a)⁄(b)
    while let Some(pos) = s.find("\\frac") {
        let after = &s[pos + 5..];
        if let Some((num, rem1)) = take_braced_group(after) {
            if let Some((den, rem2)) = take_braced_group(rem1) {
                let n_clean = if num.len() <= 2 { num } else { format!("({})", num) };
                let d_clean = if den.len() <= 2 { den } else { format!("({})", den) };
                let replaced = format!("{}⁄{}", n_clean, d_clean);
                let tail_offset = s.len() - rem2.len();
                s = format!("{}{}{}", &s[..pos], replaced, &s[tail_offset..]);
                continue;
            }
        }
        break;
    }

    const SYMBOLS: &[(&str, &str)] = &[
        ("\\alpha", "α"),
        ("\\beta", "β"),
        ("\\gamma", "γ"),
        ("\\delta", "δ"),
        ("\\epsilon", "ε"),
        ("\\varepsilon", "ε"),
        ("\\zeta", "ζ"),
        ("\\eta", "η"),
        ("\\theta", "θ"),
        ("\\lambda", "λ"),
        ("\\mu", "μ"),
        ("\\nu", "ν"),
        ("\\xi", "ξ"),
        ("\\pi", "π"),
        ("\\rho", "ρ"),
        ("\\sigma", "σ"),
        ("\\tau", "τ"),
        ("\\phi", "φ"),
        ("\\varphi", "φ"),
        ("\\chi", "χ"),
        ("\\psi", "ψ"),
        ("\\omega", "ω"),
        ("\\Delta", "Δ"),
        ("\\Gamma", "Γ"),
        ("\\Lambda", "Λ"),
        ("\\Omega", "Ω"),
        ("\\Phi", "Φ"),
        ("\\Pi", "Π"),
        ("\\Sigma", "Σ"),
        ("\\Theta", "Θ"),
        ("\\infty", "∞"),
        ("\\partial", "∂"),
        ("\\nabla", "∇"),
        ("\\pm", "±"),
        ("\\mp", "∓"),
        ("\\times", "×"),
        ("\\cdot", "·"),
        ("\\div", "÷"),
        ("\\leq", "≤"),
        ("\\le", "≤"),
        ("\\geq", "≥"),
        ("\\ge", "≥"),
        ("\\neq", "≠"),
        ("\\ne", "≠"),
        ("\\approx", "≈"),
        ("\\equiv", "≡"),
        ("\\sim", "∼"),
        ("\\rightarrow", "→"),
        ("\\to", "→"),
        ("\\leftarrow", "←"),
        ("\\leftrightarrow", "↔"),
        ("\\Rightarrow", "⇒"),
        ("\\Leftarrow", "⇐"),
        ("\\Leftrightarrow", "⇔"),
        ("\\forall", "∀"),
        ("\\exists", "∃"),
        ("\\in", "∈"),
        ("\\notin", "∉"),
        ("\\subset", "⊂"),
        ("\\subseteq", "⊆"),
        ("\\cup", "∪"),
        ("\\cap", "∩"),
        ("\\sum", "∑"),
        ("\\prod", "∏"),
        ("\\int", "∫"),
        ("\\left", ""),
        ("\\right", ""),
        ("\\,", " "),
        ("\\;", " "),
        ("\\quad", "  "),
    ];
    for (k, v) in SYMBOLS {
        s = s.replace(k, v);
    }

    // 处理上下标 _{...} / _x / ^{...} / ^x 转为 Pango <sub> / <sup>
    let mut out = String::new();
    let chars: Vec<char> = s.chars().collect();
    let mut idx = 0;
    while idx < chars.len() {
        let ch = chars[idx];
        if (ch == '_' || ch == '^') && idx + 1 < chars.len() {
            let tag = if ch == '_' { "sub" } else { "sup" };
            idx += 1;
            if chars[idx] == '{' {
                let mut depth = 0usize;
                let start = idx + 1;
                let mut end = chars.len();
                while idx < chars.len() {
                    if chars[idx] == '{' {
                        depth += 1;
                    } else if chars[idx] == '}' {
                        depth -= 1;
                        if depth == 0 {
                            end = idx;
                            idx += 1;
                            break;
                        }
                    }
                    idx += 1;
                }
                let inner: String = chars[start..end].iter().collect();
                out.push_str(&format!(
                    "<{}>{}</{}>",
                    tag,
                    gtk::glib::markup_escape_text(&inner),
                    tag
                ));
                continue;
            } else {
                let single = chars[idx].to_string();
                idx += 1;
                out.push_str(&format!(
                    "<{}>{}</{}>",
                    tag,
                    gtk::glib::markup_escape_text(&single),
                    tag
                ));
                continue;
            }
        }
        if ch != '{' && ch != '}' {
            out.push_str(&gtk::glib::markup_escape_text(&ch.to_string()));
        }
        idx += 1;
    }

    format!("<span font_style=\"italic\">{}</span>", out)
}

fn replace_braced_cmd<F: Fn(&str) -> String>(s: &str, cmd: &str, f: F) -> String {
    let mut cur = s.to_string();
    while let Some(pos) = cur.find(cmd) {
        let after = &cur[pos + cmd.len()..];
        if let Some((inner, rem)) = take_braced_group(after) {
            let tail_offset = cur.len() - rem.len();
            cur = format!("{}{}{}", &cur[..pos], f(&inner), &cur[tail_offset..]);
        } else {
            break;
        }
    }
    cur
}

/// 将行内 Markdown（`**粗体**`、`*斜体*`、`` `代码` ``、`$公式$`、`[链接](url)`）转为安全 Pango Markup。
pub fn inline_markdown_to_pango(input: &str) -> String {
    let mut out = String::new();
    let chars: Vec<char> = input.chars().collect();
    let mut i = 0;

    while i < chars.len() {
        // Inline code `...`
        if chars[i] == '`' {
            if let Some(end) = chars[i + 1..].iter().position(|&c| c == '`') {
                let code: String = chars[i + 1..i + 1 + end].iter().collect();
                out.push_str(&format!(
                    "<tt>{}</tt>",
                    gtk::glib::markup_escape_text(&code)
                ));
                i += end + 2;
                continue;
            }
        }

        // Inline math $...$
        if chars[i] == '$' && (i == 0 || chars[i - 1] != '\\') {
            if let Some(end) = chars[i + 1..].iter().position(|&c| c == '$') {
                if end > 0 {
                    let expr: String = chars[i + 1..i + 1 + end].iter().collect();
                    if !expr.starts_with(' ') && !expr.ends_with(' ') && !expr.contains('\n') {
                        out.push_str(&math_to_pango_markup(&expr));
                        i += end + 2;
                        continue;
                    }
                }
            }
        }

        // Bold **...**
        if i + 1 < chars.len() && chars[i] == '*' && chars[i + 1] == '*' {
            let rest: String = chars[i + 2..].iter().collect();
            if let Some(end_byte) = rest.find("**") {
                let inner = &rest[..end_byte];
                out.push_str(&format!("<b>{}</b>", inline_markdown_to_pango(inner)));
                i += 2 + inner.chars().count() + 2;
                continue;
            }
        }

        // Italic *...*
        if chars[i] == '*' {
            if let Some(end) = chars[i + 1..].iter().position(|&c| c == '*') {
                if end > 0 {
                    let inner: String = chars[i + 1..i + 1 + end].iter().collect();
                    out.push_str(&format!(
                        "<i>{}</i>",
                        gtk::glib::markup_escape_text(&inner)
                    ));
                    i += end + 2;
                    continue;
                }
            }
        }

        // Markdown link [label](url)
        if chars[i] == '[' {
            let rest: String = chars[i + 1..].iter().collect();
            if let Some((label, after_bracket)) = rest.split_once("](") {
                if let Some((url, _)) = after_bracket.split_once(')') {
                    let clean_url = url.trim();
                    if clean_url.starts_with("http://") || clean_url.starts_with("https://") {
                        out.push_str(&format!(
                            "<a href=\"{}\">{}</a>",
                            gtk::glib::markup_escape_text(clean_url),
                            gtk::glib::markup_escape_text(label)
                        ));
                        i += 1 + label.chars().count() + 2 + url.chars().count() + 1;
                        continue;
                    }
                }
            }
        }

        out.push_str(&gtk::glib::markup_escape_text(&chars[i].to_string()));
        i += 1;
    }

    out
}

// ─── Mermaid 解析与可视化卡片 ─────────────────────────────────────────────

#[derive(Debug, Clone)]
pub struct MermaidEdge {
    pub from_label: String,
    pub to_label: String,
    pub edge_label: Option<String>,
}

#[derive(Debug, Clone)]
pub struct MermaidGraph {
    pub horizontal: bool,
    pub edges: Vec<MermaidEdge>,
    pub standalone_nodes: Vec<String>,
}

pub fn parse_mermaid(code: &str) -> MermaidGraph {
    let mut horizontal = false;
    let mut node_labels: std::collections::HashMap<String, String> =
        std::collections::HashMap::new();
    let mut edges = Vec::new();
    let mut standalone = Vec::new();

    for raw_line in code.lines() {
        let line = raw_line.trim().trim_end_matches(';');
        if line.is_empty() || line.starts_with("%%") {
            continue;
        }
        if let Some(rest) = line
            .strip_prefix("graph ")
            .or_else(|| line.strip_prefix("flowchart "))
        {
            let dir = rest.trim().to_ascii_uppercase();
            horizontal = dir.starts_with("LR") || dir.starts_with("RL");
            continue;
        }
        if line.starts_with("sequenceDiagram") {
            horizontal = false;
            continue;
        }
        if line.starts_with("subgraph ") || line == "end" || line.starts_with("participant ") {
            if let Some(p) = line.strip_prefix("participant ") {
                let (id, lbl) = if let Some((a, b)) = p.split_once(" as ") {
                    (a.trim(), b.trim())
                } else {
                    (p.trim(), p.trim())
                };
                node_labels.insert(id.to_string(), lbl.trim_matches('"').to_string());
            }
            continue;
        }

        // Sequence diagram: Alice->>Bob: Message
        if let Some((lhs, msg)) = line.split_once(':') {
            for arrow in ["-->>", "->>", "-->", "->"] {
                if let Some((a, b)) = lhs.split_once(arrow) {
                    let from_id = a.trim();
                    let to_id = b.trim();
                    let from_lbl = node_labels
                        .get(from_id)
                        .cloned()
                        .unwrap_or_else(|| from_id.to_string());
                    let to_lbl = node_labels
                        .get(to_id)
                        .cloned()
                        .unwrap_or_else(|| to_id.to_string());
                    let edge_lbl = msg.trim();
                    edges.push(MermaidEdge {
                        from_label: from_lbl,
                        to_label: to_lbl,
                        edge_label: (!edge_lbl.is_empty()).then(|| edge_lbl.to_string()),
                    });
                    break;
                }
            }
            if !edges.is_empty() {
                continue;
            }
        }

        // Flowchart edge: A[Start] -->|Yes| B(Process) or A --> B
        if let Some((lhs, edge_lbl, rhs)) = split_flowchart_edge(line) {
            let (from_id, from_lbl) = extract_mermaid_node(lhs, &mut node_labels);
            let (to_id, to_lbl) = extract_mermaid_node(rhs, &mut node_labels);
            if !from_id.is_empty() && !to_id.is_empty() {
                edges.push(MermaidEdge {
                    from_label: from_lbl,
                    to_label: to_lbl,
                    edge_label: edge_lbl,
                });
                continue;
            }
        }

        let (nid, nlbl) = extract_mermaid_node(line, &mut node_labels);
        if !nid.is_empty() && !standalone.contains(&nlbl) {
            standalone.push(nlbl);
        }
    }

    MermaidGraph {
        horizontal,
        edges,
        standalone_nodes: standalone,
    }
}

fn split_flowchart_edge(line: &str) -> Option<(&str, Option<String>, &str)> {
    for arrow in ["==>", "-.->", "-->", "---", "->"] {
        if let Some((lhs, rhs_raw)) = line.split_once(arrow) {
            let rhs_trim = rhs_raw.trim();
            if let Some(after_bar) = rhs_trim.strip_prefix('|') {
                if let Some((lbl, rhs_rest)) = after_bar.split_once('|') {
                    return Some((
                        lhs.trim(),
                        (!lbl.trim().is_empty()).then(|| lbl.trim().to_string()),
                        rhs_rest.trim(),
                    ));
                }
            }
            return Some((lhs.trim(), None, rhs_trim));
        }
    }
    None
}

fn extract_mermaid_node(
    raw: &str,
    map: &mut std::collections::HashMap<String, String>,
) -> (String, String) {
    let s = raw.trim();
    for (open, close) in [("[", "]"), ("(", ")"), ("{", "}")] {
        if let Some(pos) = s.find(open) {
            if s.ends_with(close) && pos > 0 {
                let id = s[..pos].trim().to_string();
                let inner = s[pos + open.len()..s.len() - close.len()]
                    .trim()
                    .trim_matches('"')
                    .trim_matches('[')
                    .trim_matches(']')
                    .trim_matches('(')
                    .trim_matches(')')
                    .to_string();
                let lbl = if inner.is_empty() { id.clone() } else { inner };
                map.insert(id.clone(), lbl.clone());
                return (id, lbl);
            }
        }
    }
    let id = s.trim_matches('"').to_string();
    let lbl = map.get(&id).cloned().unwrap_or_else(|| id.clone());
    (id, lbl)
}

// ─── GTK4 组件构建 ────────────────────────────────────────────────────────

/// 构建完整的消息正文组件（含富文本块、自动折叠与「阅读视图」弹窗按钮）。
pub fn build_message_content(raw_text: &str, max_width_chars: i32) -> gtk::Box {
    let outer = gtk::Box::new(gtk::Orientation::Vertical, 8);
    let normalized = normalize_katex_paste(raw_text);
    let long = is_long_message(&normalized);

    let rendered = render_blocks_widget(&normalized, max_width_chars);

    if long {
        outer.add_css_class("meshdrop-rich-card");
        let scroller = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::Never)
            .vscrollbar_policy(gtk::PolicyType::Never)
            .propagate_natural_height(true)
            .max_content_height(220)
            .min_content_width(300)
            .build();
        scroller.set_child(Some(&rendered));
        outer.append(&scroller);

        let bar = gtk::Box::new(gtk::Orientation::Horizontal, 6);
        bar.set_margin_top(2);

        let expand_btn = gtk::Button::with_label(&t!("bubble.expand_more"));
        expand_btn.add_css_class("meshdrop-bubble-action");
        let expanded = Rc::new(Cell::new(false));
        let scroller_c = scroller.clone();
        let expanded_c = expanded.clone();
        expand_btn.connect_clicked(move |btn| {
            let next = !expanded_c.get();
            expanded_c.set(next);
            if next {
                scroller_c.set_max_content_height(4000);
                btn.set_label(&t!("bubble.collapse"));
            } else {
                scroller_c.set_max_content_height(220);
                btn.set_label(&t!("bubble.expand_more"));
            }
        });
        bar.append(&expand_btn);

        let reader_btn = gtk::Button::with_label(&t!("bubble.reader_view"));
        reader_btn.add_css_class("meshdrop-bubble-action");
        let full_source = normalized.clone();
        reader_btn.connect_clicked(move |btn| {
            present_reader_dialog(btn, &full_source);
        });
        bar.append(&reader_btn);

        let sp = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        sp.set_hexpand(true);
        bar.append(&sp);

        bar.append(&crate::components::file_preview::build_text_copy_action(raw_text));
        outer.append(&bar);
    } else {
        outer.append(&rendered);
        let act_row = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        act_row.set_halign(gtk::Align::End);
        act_row.append(&crate::components::file_preview::build_text_copy_action(raw_text));
        outer.append(&act_row);
    }

    outer
}

pub fn render_blocks_widget(markdown: &str, max_width_chars: i32) -> gtk::Box {
    let col = gtk::Box::new(gtk::Orientation::Vertical, 8);
    if !has_rich_syntax(markdown) {
        let lb = gtk::Label::new(Some(markdown));
        lb.set_wrap(true);
        lb.set_wrap_mode(gtk::pango::WrapMode::WordChar);
        lb.set_xalign(0.0);
        lb.set_halign(gtk::Align::Start);
        lb.set_max_width_chars(max_width_chars);
        lb.set_selectable(true);
        col.append(&lb);
        return col;
    }

    for block in parse_blocks(markdown) {
        match block {
            MdBlock::Heading { level, text } => {
                let lb = gtk::Label::new(None);
                let pt = match level {
                    1 => 18000,
                    2 => 15500,
                    3 => 14000,
                    _ => 13000,
                };
                lb.set_markup(&format!(
                    "<span size=\"{}\" weight=\"bold\">{}</span>",
                    pt,
                    inline_markdown_to_pango(&text)
                ));
                lb.set_xalign(0.0);
                lb.set_halign(gtk::Align::Start);
                lb.set_wrap(true);
                lb.set_max_width_chars(max_width_chars);
                lb.set_selectable(true);
                col.append(&lb);
            }
            MdBlock::Paragraph(text) => {
                let lb = gtk::Label::new(None);
                lb.set_markup(&inline_markdown_to_pango(&text));
                lb.set_xalign(0.0);
                lb.set_halign(gtk::Align::Start);
                lb.set_wrap(true);
                lb.set_wrap_mode(gtk::pango::WrapMode::WordChar);
                lb.set_max_width_chars(max_width_chars);
                lb.set_selectable(true);
                col.append(&lb);
            }
            MdBlock::CodeBlock { lang, code } => {
                col.append(&build_code_card(&lang, &code, max_width_chars));
            }
            MdBlock::Mermaid { code } => {
                col.append(&build_mermaid_card(&code));
            }
            MdBlock::MathBlock { expr } => {
                col.append(&build_math_card(&expr));
            }
            MdBlock::Callout { kind, title, body } => {
                let box_card = gtk::Box::new(gtk::Orientation::Vertical, 4);
                box_card.add_css_class("meshdrop-md-callout");
                let head = gtk::Label::new(None);
                head.set_markup(&format!(
                    "<b>{}</b>",
                    gtk::glib::markup_escape_text(&format!("{} · {}", kind, title))
                ));
                head.set_halign(gtk::Align::Start);
                box_card.append(&head);
                if !body.is_empty() {
                    let b = gtk::Label::new(None);
                    b.set_markup(&inline_markdown_to_pango(&body));
                    b.set_halign(gtk::Align::Start);
                    b.set_xalign(0.0);
                    b.set_wrap(true);
                    b.set_max_width_chars(max_width_chars);
                    b.set_selectable(true);
                    box_card.append(&b);
                }
                col.append(&box_card);
            }
            MdBlock::Blockquote(body) => {
                let q = gtk::Box::new(gtk::Orientation::Vertical, 4);
                q.add_css_class("meshdrop-md-quote");
                let lb = gtk::Label::new(None);
                lb.set_markup(&inline_markdown_to_pango(&body));
                lb.set_halign(gtk::Align::Start);
                lb.set_xalign(0.0);
                lb.set_wrap(true);
                lb.set_max_width_chars(max_width_chars);
                lb.set_selectable(true);
                q.append(&lb);
                col.append(&q);
            }
            MdBlock::List(items) => {
                let list_box = gtk::Box::new(gtk::Orientation::Vertical, 4);
                for (num, item_txt) in items {
                    let row = gtk::Box::new(gtk::Orientation::Horizontal, 6);
                    let bullet = match num {
                        Some(n) => format!("{}.", n),
                        None => "•".to_string(),
                    };
                    let b_lbl = gtk::Label::new(Some(&bullet));
                    b_lbl.set_valign(gtk::Align::Start);
                    b_lbl.add_css_class("meshdrop-mono");
                    row.append(&b_lbl);

                    let t_lbl = gtk::Label::new(None);
                    t_lbl.set_markup(&inline_markdown_to_pango(&item_txt));
                    t_lbl.set_halign(gtk::Align::Start);
                    t_lbl.set_xalign(0.0);
                    t_lbl.set_wrap(true);
                    t_lbl.set_max_width_chars(max_width_chars.saturating_sub(4));
                    t_lbl.set_selectable(true);
                    row.append(&t_lbl);
                    list_box.append(&row);
                }
                col.append(&list_box);
            }
            MdBlock::Table { headers, rows } => {
                col.append(&build_table_card(&headers, &rows));
            }
        }
    }
    col
}

fn build_code_card(lang: &str, code: &str, max_width_chars: i32) -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Vertical, 6);
    card.add_css_class("meshdrop-code-snippet");

    let top = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let badge_txt = if lang.is_empty() { "code" } else { lang };
    let badge = gtk::Label::new(Some(badge_txt));
    badge.add_css_class("meshdrop-meta");
    badge.set_halign(gtk::Align::Start);
    badge.set_hexpand(true);
    top.append(&badge);
    top.append(&crate::components::file_preview::build_text_copy_action(code));
    card.append(&top);

    let lb = gtk::Label::new(Some(code));
    lb.add_css_class("meshdrop-mono");
    lb.set_halign(gtk::Align::Start);
    lb.set_xalign(0.0);
    lb.set_wrap(true);
    lb.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    lb.set_max_width_chars(max_width_chars + 6);
    lb.set_selectable(true);
    card.append(&lb);
    card
}

fn build_math_card(expr: &str) -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Vertical, 4);
    card.add_css_class("meshdrop-math-card");
    card.set_halign(gtk::Align::Fill);

    if let Some((num, den)) = split_top_level_frac(expr) {
        let frac = gtk::Box::new(gtk::Orientation::Vertical, 2);
        frac.set_halign(gtk::Align::Center);
        let num_lb = gtk::Label::new(None);
        num_lb.set_markup(&math_to_pango_markup(&num));
        frac.append(&num_lb);

        let bar = gtk::Separator::new(gtk::Orientation::Horizontal);
        frac.append(&bar);

        let den_lb = gtk::Label::new(None);
        den_lb.set_markup(&math_to_pango_markup(&den));
        frac.append(&den_lb);
        card.append(&frac);
    } else {
        let lb = gtk::Label::new(None);
        lb.set_markup(&format!(
            "<span size=\"13500\">{}</span>",
            math_to_pango_markup(expr)
        ));
        lb.set_halign(gtk::Align::Center);
        lb.set_wrap(true);
        lb.set_selectable(true);
        card.append(&lb);
    }
    card
}

fn build_mermaid_card(code: &str) -> gtk::Box {
    let card = gtk::Box::new(gtk::Orientation::Vertical, 8);
    card.add_css_class("meshdrop-mermaid-card");

    let top = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    let tag = gtk::Label::new(Some("MERMAID DIAGRAM"));
    tag.add_css_class("meshdrop-meta");
    tag.set_halign(gtk::Align::Start);
    tag.set_hexpand(true);
    top.append(&tag);
    top.append(&crate::components::file_preview::build_text_copy_action(code));
    card.append(&top);

    let graph = parse_mermaid(code);
    if graph.edges.is_empty() && graph.standalone_nodes.is_empty() {
        let fallback = gtk::Label::new(Some(code));
        fallback.add_css_class("meshdrop-mono");
        fallback.set_halign(gtk::Align::Start);
        fallback.set_xalign(0.0);
        fallback.set_selectable(true);
        card.append(&fallback);
        return card;
    }

    let flow_col = gtk::Box::new(gtk::Orientation::Vertical, 6);
    for edge in &graph.edges {
        let orient = if graph.horizontal {
            gtk::Orientation::Horizontal
        } else {
            gtk::Orientation::Vertical
        };
        let step = gtk::Box::new(orient, 6);
        step.set_halign(gtk::Align::Center);

        step.append(&mermaid_node_pill(&edge.from_label));

        let arrow_glyph = if graph.horizontal { "→" } else { "↓" };
        let arrow_txt = match &edge.edge_label {
            Some(lbl) => format!("{} {}", lbl, arrow_glyph),
            None => arrow_glyph.to_string(),
        };
        let arrow = gtk::Label::new(Some(&arrow_txt));
        arrow.add_css_class("meshdrop-meta");
        arrow.set_halign(gtk::Align::Center);
        step.append(&arrow);

        step.append(&mermaid_node_pill(&edge.to_label));
        flow_col.append(&step);
    }

    for node in &graph.standalone_nodes {
        let p = mermaid_node_pill(node);
        p.set_halign(gtk::Align::Center);
        flow_col.append(&p);
    }

    card.append(&flow_col);
    card
}

fn mermaid_node_pill(label: &str) -> gtk::Box {
    let b = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    b.add_css_class("meshdrop-mermaid-node");
    let lb = gtk::Label::new(Some(label));
    lb.set_wrap(true);
    lb.set_max_width_chars(24);
    b.append(&lb);
    b
}

fn build_table_card(headers: &[String], rows: &[Vec<String>]) -> gtk::ScrolledWindow {
    let sc = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Automatic)
        .vscrollbar_policy(gtk::PolicyType::Never)
        .propagate_natural_height(true)
        .propagate_natural_width(true)
        .build();

    let grid = gtk::Grid::builder()
        .column_spacing(12)
        .row_spacing(6)
        .build();
    grid.add_css_class("meshdrop-md-table");

    for (c, h) in headers.iter().enumerate() {
        let lb = gtk::Label::new(None);
        lb.set_markup(&format!("<b>{}</b>", inline_markdown_to_pango(h)));
        lb.set_halign(gtk::Align::Start);
        grid.attach(&lb, c as i32, 0, 1, 1);
    }

    let sep = gtk::Separator::new(gtk::Orientation::Horizontal);
    grid.attach(&sep, 0, 1, headers.len().max(1) as i32, 1);

    for (r, row) in rows.iter().enumerate() {
        for (c, cell) in row.iter().enumerate() {
            let lb = gtk::Label::new(None);
            lb.set_markup(&inline_markdown_to_pango(cell));
            lb.set_halign(gtk::Align::Start);
            lb.set_selectable(true);
            grid.attach(&lb, c as i32, (r + 2) as i32, 1, 1);
        }
    }

    sc.set_child(Some(&grid));
    sc
}

fn present_reader_dialog(anchor: &gtk::Button, markdown: &str) {
    let parent = anchor.root().and_then(|r| r.downcast::<gtk::Window>().ok());
    let win = adw::Window::builder()
        .title(t!("bubble.reader_view").as_ref())
        .default_width(760)
        .default_height(600)
        .modal(true)
        .build();
    if let Some(p) = parent.as_ref() {
        win.set_transient_for(Some(p));
    }

    let tv = adw::ToolbarView::new();
    let hb = adw::HeaderBar::new();
    hb.pack_end(&crate::components::file_preview::build_text_copy_action(markdown));
    tv.add_top_bar(&hb);

    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .hexpand(true)
        .build();
    let content = render_blocks_widget(markdown, 76);
    content.set_margin_top(20);
    content.set_margin_bottom(24);
    content.set_margin_start(28);
    content.set_margin_end(28);
    scroll.set_child(Some(&content));

    tv.set_content(Some(&scroll));
    win.set_content(Some(&tv));
    win.present();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn katex_vertical_paste_rebuilds_clean_subscript_formula() {
        let broken = "S\ndialog\n(\nt\n)\nS\ndialog\n(t)";
        assert_eq!(normalize_katex_paste(broken), "$S_{\\text{dialog}}(t)$");
    }

    #[test]
    fn split_frac_extracts_numerator_and_denominator() {
        assert_eq!(
            split_top_level_frac("\\frac{a + b}{2c}"),
            Some(("a + b".into(), "2c".into()))
        );
    }

    #[test]
    fn mermaid_flowchart_parses_edges() {
        let src = "flowchart LR\n  A[Sender] -->|TLS 1.3| B(Receiver)";
        let g = parse_mermaid(src);
        assert!(g.horizontal);
        assert_eq!(g.edges.len(), 1);
        assert_eq!(g.edges[0].from_label, "Sender");
        assert_eq!(g.edges[0].to_label, "Receiver");
        assert_eq!(g.edges[0].edge_label.as_deref(), Some("TLS 1.3"));
    }
}
