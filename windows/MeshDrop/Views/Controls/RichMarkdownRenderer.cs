using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.System;
using Windows.UI;

namespace MeshDrop.Views.Controls;

/// <summary>
/// Windows WinUI 3 结构化 Markdown + LaTeX 公式 + Mermaid 流程图渲染器：
/// - 自动修复 KaTeX 网页竖排碎裂粘贴（如 "S\ndialog\n(\nt\n)\nS\ndialog\n(t)" -> "$S_{\text{dialog}}(t)$"）
/// - 支持标题、表格、引用块、GitHub Callouts (> [!NOTE] 等)、带一键复制的代码块
/// - 支持 LaTeX 数学公式（$...$、$$...$$、上下标、希腊字母、数学符号与 \frac{num}{den} 叠式分式）
/// - 支持 Mermaid 流程图 / 时序图（graph / flowchart / sequenceDiagram 节点连线卡片）
/// - 超长消息（> 10 行或 > 400 字符）自动折叠为 ~220px 高对比度毛玻璃卡片，附「展开全文 / 收起」与「阅读视图」弹窗
/// </summary>
public static class RichMarkdownRenderer
{
    public const int CollapseLineLimit = 10;
    public const int CollapseCharLimit = 400;

    public static bool IsLongMessage(string? text)
    {
        if (string.IsNullOrEmpty(text)) return false;
        if (text.Length > CollapseCharLimit) return true;
        var lines = 1;
        foreach (var ch in text)
        {
            if (ch == '\n' && ++lines > CollapseLineLimit)
                return true;
        }
        return false;
    }

    public static bool HasRichSyntax(string? raw)
    {
        if (string.IsNullOrEmpty(raw)) return false;
        var normalized = NormalizeKatexPaste(raw);
        if (!string.Equals(normalized, raw, StringComparison.Ordinal)) return true;
        if (raw.Contains("```", StringComparison.Ordinal)
            || raw.Contains("$$", StringComparison.Ordinal)
            || raw.Contains("\\frac", StringComparison.Ordinal)
            || raw.Contains("\\[", StringComparison.Ordinal)
            || HasInlineDollarMath(raw)
            || raw.Contains("**", StringComparison.Ordinal)
            || raw.Contains('`'))
            return true;

        foreach (var line in raw.Split('\n'))
        {
            var t = line.TrimStart();
            if (t.StartsWith("# ", StringComparison.Ordinal)
                || t.StartsWith("## ", StringComparison.Ordinal)
                || t.StartsWith("### ", StringComparison.Ordinal)
                || t.StartsWith("#### ", StringComparison.Ordinal)
                || t.StartsWith("> ", StringComparison.Ordinal)
                || t.StartsWith("- ", StringComparison.Ordinal)
                || t.StartsWith("* ", StringComparison.Ordinal)
                || (t.StartsWith('|') && t.TrimEnd().EndsWith('|') && t.Length > 2))
                return true;
        }
        return false;
    }

    private static bool HasInlineDollarMath(string s)
    {
        var first = -1;
        for (var i = 0; i < s.Length; i++)
        {
            if (s[i] == '$' && (i == 0 || s[i - 1] != '\\'))
            {
                if (first >= 0 && i > first + 1)
                {
                    var inner = s[(first + 1)..i];
                    if (!inner.StartsWith(' ') && !inner.EndsWith(' ') && !inner.Contains('\n'))
                        return true;
                }
                first = i;
            }
        }
        return false;
    }

    /// <summary>
    /// 归一化 KaTeX 竖排复制碎裂公式（例如 S\ndialog\n(\nt\n)\nS\ndialog\n(t) -> $S_{\text{dialog}}(t)$）。
    /// </summary>
    public static string NormalizeKatexPaste(string? raw)
    {
        if (string.IsNullOrEmpty(raw)) return string.Empty;
        var text = raw.Replace("\r\n", "\n");
        var lines = text.Split('\n');
        if (lines.Length < 4) return text;

        var output = new List<string>(lines.Length);
        var i = 0;
        var inFence = false;

        while (i < lines.Length)
        {
            var trimmed = lines[i].Trim();
            if (trimmed.StartsWith("```", StringComparison.Ordinal))
            {
                inFence = !inFence;
                output.Add(lines[i]);
                i++;
                continue;
            }
            if (inFence)
            {
                output.Add(lines[i]);
                i++;
                continue;
            }

            if (IsKatexFragmentLine(trimmed))
            {
                var start = i;
                while (i < lines.Length && IsKatexFragmentLine(lines[i].Trim()))
                    i++;
                var slice = lines[start..i];
                var rebuilt = TryRebuildKatexRun(slice);
                if (rebuilt is not null)
                    output.Add(rebuilt);
                else
                    output.AddRange(slice);
            }
            else
            {
                output.Add(lines[i]);
                i++;
            }
        }

        return string.Join('\n', output);
    }

    private static bool IsKatexFragmentLine(string trimmed)
    {
        if (trimmed.Length is 0 or > 20) return false;
        if (trimmed.StartsWith('#')
            || trimmed.StartsWith("> ", StringComparison.Ordinal)
            || trimmed.StartsWith("- ", StringComparison.Ordinal)
            || trimmed.StartsWith("* ", StringComparison.Ordinal)
            || trimmed.StartsWith("```", StringComparison.Ordinal)
            || (trimmed.StartsWith('|') && trimmed.EndsWith('|')))
            return false;
        if (trimmed.Contains(' ')) return false;
        foreach (var ch in trimmed)
        {
            if (ch is '。' or '，' or '！' or '？' or '；' or '：' || (ch >= '\u4E00' && ch <= '\u9FFF'))
                return false;
            var ok = char.IsLetterOrDigit(ch)
                     || "()[]{}+-*/=_^,.\\<>|'".Contains(ch)
                     || (ch >= '\u0370' && ch <= '\u03FF')
                     || (ch >= '\u2200' && ch <= '\u22FF');
            if (!ok) return false;
        }
        return true;
    }

    private static string? TryRebuildKatexRun(string[] slice)
    {
        var tokens = slice.Select(s => s.Trim()).ToArray();
        if (tokens.Length < 4) return null;

        for (var mid = 2; mid < tokens.Length; mid++)
        {
            var left = string.Concat(tokens[..mid]);
            var right = string.Concat(tokens[mid..]);
            if (left.Length > 0 && string.Equals(left, right, StringComparison.Ordinal))
            {
                var finer = mid >= tokens.Length - mid ? tokens[..mid] : tokens[mid..];
                return $"${AssembleMathTokens(finer)}$";
            }
        }

        var singleCount = tokens.Count(t => t.Length == 1);
        var hasPunct = tokens.Any(t => t.Any(c => "()=+-^_".Contains(c)));
        if (singleCount * 2 >= tokens.Length && hasPunct)
            return $"${AssembleMathTokens(tokens)}$";

        return null;
    }

    private static string AssembleMathTokens(string[] tokens)
    {
        var sb = new StringBuilder();
        var i = 0;
        while (i < tokens.Length)
        {
            var cur = tokens[i];
            var isSingleSymbol = cur.Length == 1 && (char.IsLetter(cur[0]) || (cur[0] >= '\u0370' && cur[0] <= '\u03FF'));
            if (isSingleSymbol && i + 1 < tokens.Length)
            {
                var next = tokens[i + 1];
                var isWordSub = next.Length >= 2 && next.All(c => (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'));
                var isDigitSub = next.Length == 1 && char.IsDigit(next[0])
                                 && (i + 2 >= tokens.Length || tokens[i + 2].StartsWith('(') || tokens[i + 2] == "=");
                if (isWordSub)
                {
                    sb.Append(cur).Append("_{\\text{").Append(next).Append("}}");
                    i += 2;
                    continue;
                }
                if (isDigitSub)
                {
                    sb.Append(cur).Append("_{").Append(next).Append('}');
                    i += 2;
                    continue;
                }
            }
            sb.Append(cur);
            i++;
        }
        return sb.ToString();
    }

    /// <summary>
    /// 构建完整的消息富文本视图（若为长消息则自动包裹高对比毛玻璃卡片 + 220px 折叠高度 + 展开/收起 + 阅读视图）。
    /// </summary>
    public static UIElement BuildMessageElement(FrameworkElement host, string rawText, Brush bubbleForeground, bool outgoing)
    {
        var normalized = NormalizeKatexPaste(rawText);
        var isLong = IsLongMessage(normalized);
        var cardFg = isLong ? ThemeRes.Brush(host, "MdInkBrush") : bubbleForeground;
        var content = BuildDocumentStack(host, normalized, cardFg);

        if (!isLong)
            return content;

        var isDark = ThemeRes.IsDark(host);
        var frostedBg = new SolidColorBrush(isDark
            ? Color.FromArgb(0xE0, 0x09, 0x12, 0x20)
            : Color.FromArgb(0xF2, 0xFF, 0xFF, 0xFF));
        var frostedRim = ThemeRes.Brush(host, "MdCardRimBrush");

        var clipHost = new Border
        {
            MaxHeight = 220,
            Child = content,
        };

        var expandBtn = CreateActionPill(host, I18n.T("msg.expand"));
        var expanded = false;
        expandBtn.Click += (_, _) =>
        {
            expanded = !expanded;
            clipHost.MaxHeight = expanded ? double.PositiveInfinity : 220;
            if (expandBtn.Content is TextBlock tb)
                tb.Text = expanded ? I18n.T("msg.collapse") : I18n.T("msg.expand");
        };

        var readerBtn = CreateActionPill(host, I18n.T("msg.readerView"));
        readerBtn.Click += async (_, _) =>
        {
            if (host.XamlRoot is null) return;
            var fullDoc = BuildDocumentStack(host, normalized, ThemeRes.Brush(host, "MdInkBrush"));
            var dialog = new ContentDialog
            {
                Title = I18n.T("msg.readerView"),
                XamlRoot = host.XamlRoot,
                PrimaryButtonText = I18n.T("common.copy"),
                CloseButtonText = I18n.T("file.close"),
                DefaultButton = ContentDialogButton.Close,
                Content = new ScrollViewer
                {
                    MinWidth = 480,
                    MaxWidth = 760,
                    MaxHeight = Math.Max(260, host.XamlRoot.Size.Height - 220),
                    Padding = new Thickness(4, 0, 12, 4),
                    Content = fullDoc,
                },
            };
            if (await dialog.ShowAsync() == ContentDialogResult.Primary)
                CopyPlainText(rawText);
        };

        var footer = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 6,
            Margin = new Thickness(0, 6, 0, 0),
        };
        footer.Children.Add(expandBtn);
        footer.Children.Add(readerBtn);

        var outerStack = new StackPanel { Spacing = 4 };
        outerStack.Children.Add(clipHost);
        outerStack.Children.Add(footer);

        return new Border
        {
            Background = frostedBg,
            BorderBrush = outgoing ? new SolidColorBrush(Color.FromArgb(0x66, 0xFF, 0xFF, 0xFF)) : frostedRim,
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(14),
            Padding = new Thickness(14, 12, 14, 10),
            Child = outerStack,
        };
    }

    public static StackPanel BuildDocumentStack(FrameworkElement host, string markdown, Brush foreground)
    {
        var normalized = NormalizeKatexPaste(markdown);
        var stack = new StackPanel { Spacing = 8 };
        var lines = normalized.Split('\n');
        var i = 0;

        while (i < lines.Length)
        {
            var line = lines[i];
            var trimmed = line.Trim();
            if (trimmed.Length == 0)
            {
                i++;
                continue;
            }

            // 1. Fenced code block / Mermaid
            if (trimmed.StartsWith("```", StringComparison.Ordinal))
            {
                var lang = trimmed[3..].Trim().ToLowerInvariant();
                i++;
                var body = new List<string>();
                while (i < lines.Length && !lines[i].TrimStart().StartsWith("```", StringComparison.Ordinal))
                {
                    body.Add(lines[i]);
                    i++;
                }
                if (i < lines.Length) i++;
                var code = string.Join('\n', body);
                if (lang == "mermaid" || (lang.Length == 0 && LooksLikeMermaid(code)))
                    stack.Children.Add(BuildMermaidCard(host, code, foreground));
                else
                    stack.Children.Add(BuildCodeCard(host, lang, code, foreground));
                continue;
            }

            // 2. Display math $$ ... $$ or \[ ... \]
            if (trimmed.StartsWith("$$", StringComparison.Ordinal) || trimmed.StartsWith("\\[", StringComparison.Ordinal))
            {
                var closeTag = trimmed.StartsWith("$$", StringComparison.Ordinal) ? "$$" : "\\]";
                var afterOpen = trimmed[2..].Trim();
                string expr;
                if (afterOpen.EndsWith(closeTag, StringComparison.Ordinal) && afterOpen.Length >= closeTag.Length)
                {
                    expr = afterOpen[..^closeTag.Length].Trim();
                    i++;
                }
                else
                {
                    var parts = new List<string>();
                    if (afterOpen.Length > 0) parts.Add(afterOpen);
                    i++;
                    while (i < lines.Length)
                    {
                        var t = lines[i].Trim();
                        if (t.EndsWith(closeTag, StringComparison.Ordinal))
                        {
                            var before = t[..^closeTag.Length].Trim();
                            if (before.Length > 0) parts.Add(before);
                            i++;
                            break;
                        }
                        parts.Add(lines[i]);
                        i++;
                    }
                    expr = string.Join(' ', parts).Trim();
                }
                stack.Children.Add(BuildMathBlockCard(host, expr, foreground));
                continue;
            }

            // 3. Heading
            var hashes = 0;
            while (hashes < trimmed.Length && trimmed[hashes] == '#') hashes++;
            if (hashes is >= 1 and <= 6 && hashes < trimmed.Length && trimmed[hashes] == ' ')
            {
                var hText = trimmed[(hashes + 1)..].Trim();
                var size = hashes switch { 1 => 19.0, 2 => 16.5, 3 => 15.0, _ => 14.0 };
                var rtb = BuildInlineRichText(host, hText, foreground, size, boldAll: true);
                stack.Children.Add(rtb);
                i++;
                continue;
            }

            // 4. Table
            if (trimmed.StartsWith('|') && trimmed.EndsWith('|')
                && i + 1 < lines.Length && IsTableSeparator(lines[i + 1].Trim()))
            {
                var headers = SplitTableRow(trimmed);
                i += 2;
                var rows = new List<string[]>();
                while (i < lines.Length)
                {
                    var rt = lines[i].Trim();
                    if (rt.StartsWith('|') && rt.EndsWith('|'))
                    {
                        rows.Add(SplitTableRow(rt));
                        i++;
                    }
                    else break;
                }
                stack.Children.Add(BuildTableElement(host, headers, rows, foreground));
                continue;
            }

            // 5. Blockquote / Callout
            if (trimmed.StartsWith('>'))
            {
                var qLines = new List<string>();
                while (i < lines.Length && lines[i].TrimStart().StartsWith('>'))
                {
                    var s = lines[i].TrimStart()[1..].TrimStart();
                    qLines.Add(s);
                    i++;
                }
                stack.Children.Add(BuildQuoteOrCallout(host, qLines, foreground));
                continue;
            }

            // 6. Bullet / Ordered List
            if (TryParseListItem(trimmed, out var firstBullet, out var firstItem))
            {
                var listPanel = new StackPanel { Spacing = 4 };
                listPanel.Children.Add(BuildListRow(host, firstBullet, firstItem, foreground));
                i++;
                while (i < lines.Length && TryParseListItem(lines[i].Trim(), out var b, out var it))
                {
                    listPanel.Children.Add(BuildListRow(host, b, it, foreground));
                    i++;
                }
                stack.Children.Add(listPanel);
                continue;
            }

            // 7. Paragraph
            var paraLines = new List<string> { line };
            i++;
            while (i < lines.Length)
            {
                var nt = lines[i].Trim();
                if (nt.Length == 0
                    || nt.StartsWith("```", StringComparison.Ordinal)
                    || nt.StartsWith("$$", StringComparison.Ordinal)
                    || nt.StartsWith("\\[", StringComparison.Ordinal)
                    || nt.StartsWith('>')
                    || IsHeadingLine(nt)
                    || TryParseListItem(nt, out _, out _)
                    || (nt.StartsWith('|') && nt.EndsWith('|') && i + 1 < lines.Length && IsTableSeparator(lines[i + 1].Trim())))
                    break;
                paraLines.Add(lines[i]);
                i++;
            }
            stack.Children.Add(BuildInlineRichText(host, string.Join('\n', paraLines), foreground, 14.0, boldAll: false));
        }

        return stack;
    }

    private static bool IsHeadingLine(string trimmed)
    {
        var h = 0;
        while (h < trimmed.Length && trimmed[h] == '#') h++;
        return h is >= 1 and <= 6 && h < trimmed.Length && trimmed[h] == ' ';
    }

    private static bool LooksLikeMermaid(string code)
    {
        var first = code.Split('\n').Select(l => l.Trim()).FirstOrDefault(l => l.Length > 0) ?? "";
        return first.StartsWith("graph ", StringComparison.Ordinal)
               || first.StartsWith("flowchart ", StringComparison.Ordinal)
               || first.StartsWith("sequenceDiagram", StringComparison.Ordinal);
    }

    private static bool IsTableSeparator(string trimmed)
    {
        if (!trimmed.StartsWith('|') || !trimmed.EndsWith('|')) return false;
        var cells = SplitTableRow(trimmed);
        return cells.Length > 0 && cells.All(c => c.Length > 0 && c.Contains('-') && c.All(ch => ch is '-' or ':' or ' '));
    }

    private static string[] SplitTableRow(string trimmed)
    {
        var inner = trimmed[1..^1];
        return inner.Split('|').Select(c => c.Trim()).ToArray();
    }

    private static bool TryParseListItem(string trimmed, out string bullet, out string body)
    {
        bullet = "•";
        body = "";
        if (trimmed.StartsWith("- [x] ", StringComparison.OrdinalIgnoreCase))
        {
            bullet = "☑";
            body = trimmed[6..].Trim();
            return true;
        }
        if (trimmed.StartsWith("- [ ] ", StringComparison.Ordinal))
        {
            bullet = "☐";
            body = trimmed[6..].Trim();
            return true;
        }
        if (trimmed.StartsWith("- ", StringComparison.Ordinal)
            || trimmed.StartsWith("* ", StringComparison.Ordinal)
            || trimmed.StartsWith("+ ", StringComparison.Ordinal))
        {
            bullet = "•";
            body = trimmed[2..].Trim();
            return true;
        }
        var d = 0;
        while (d < trimmed.Length && char.IsDigit(trimmed[d])) d++;
        if (d > 0 && d + 1 < trimmed.Length && trimmed[d] == '.' && trimmed[d + 1] == ' ')
        {
            bullet = trimmed[..(d + 1)];
            body = trimmed[(d + 2)..].Trim();
            return true;
        }
        return false;
    }

    private static Grid BuildListRow(FrameworkElement host, string bullet, string text, Brush fg)
    {
        var g = new Grid { ColumnSpacing = 8 };
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var b = new TextBlock
        {
            Text = bullet,
            Foreground = fg,
            FontSize = 13,
            VerticalAlignment = VerticalAlignment.Top,
            Margin = new Thickness(0, 1, 0, 0),
        };
        Grid.SetColumn(b, 0);
        g.Children.Add(b);

        var rtb = BuildInlineRichText(host, text, fg, 13.5, boldAll: false);
        Grid.SetColumn(rtb, 1);
        g.Children.Add(rtb);
        return g;
    }

    private static UIElement BuildCodeCard(FrameworkElement host, string lang, string code, Brush fg)
    {
        var top = new Grid();
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var badge = new TextBlock
        {
            Text = string.IsNullOrEmpty(lang) ? "code" : lang,
            FontFamily = new FontFamily("Cascadia Mono, Consolas, monospace"),
            FontSize = 10,
            Opacity = 0.7,
            Foreground = fg,
            VerticalAlignment = VerticalAlignment.Center,
        };
        Grid.SetColumn(badge, 0);
        top.Children.Add(badge);

        var copyBtn = CreateActionPill(host, I18n.T("common.copy"));
        copyBtn.Click += (_, _) => CopyPlainText(code);
        Grid.SetColumn(copyBtn, 1);
        top.Children.Add(copyBtn);

        var codeTb = new TextBlock
        {
            Text = code,
            FontFamily = new FontFamily("Cascadia Mono, Consolas, monospace"),
            FontSize = 12,
            Foreground = fg,
            TextWrapping = TextWrapping.Wrap,
            IsTextSelectionEnabled = true,
        };

        var panel = new StackPanel { Spacing = 6 };
        panel.Children.Add(top);
        panel.Children.Add(codeTb);

        return new Border
        {
            Background = ThemeRes.Brush(host, "MdInk06Brush"),
            BorderBrush = ThemeRes.Brush(host, "MdCardRimBrush"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(12, 8, 12, 10),
            Child = panel,
        };
    }

    private static UIElement BuildMathBlockCard(FrameworkElement host, string expr, Brush fg)
    {
        UIElement inner;
        if (TrySplitTopLevelFrac(expr, out var num, out var den))
        {
            inner = BuildStackedFraction(num, den, fg, 14.0);
        }
        else
        {
            inner = new TextBlock
            {
                Text = FormatMathUnicode(expr),
                FontFamily = new FontFamily("Cambria Math, Segoe UI Symbol, Segoe UI"),
                FontStyle = Windows.UI.Text.FontStyle.Italic,
                FontSize = 15,
                Foreground = fg,
                HorizontalAlignment = HorizontalAlignment.Center,
                TextWrapping = TextWrapping.Wrap,
                IsTextSelectionEnabled = true,
            };
        }

        return new Border
        {
            Background = ThemeRes.Brush(host, "MdLimeFaintBrush"),
            BorderBrush = ThemeRes.Brush(host, "MdCardRimBrush"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(14, 10, 14, 10),
            HorizontalAlignment = HorizontalAlignment.Stretch,
            Child = inner,
        };
    }

    private static StackPanel BuildStackedFraction(string num, string den, Brush fg, double fontSize)
    {
        var panel = new StackPanel
        {
            Spacing = 2,
            HorizontalAlignment = HorizontalAlignment.Center,
        };
        panel.Children.Add(new TextBlock
        {
            Text = FormatMathUnicode(num),
            FontFamily = new FontFamily("Cambria Math, Segoe UI Symbol, Segoe UI"),
            FontStyle = Windows.UI.Text.FontStyle.Italic,
            FontSize = fontSize,
            Foreground = fg,
            HorizontalAlignment = HorizontalAlignment.Center,
        });
        panel.Children.Add(new Border
        {
            Height = 1,
            MinWidth = 28,
            Background = fg,
            Opacity = 0.75,
            HorizontalAlignment = HorizontalAlignment.Stretch,
        });
        panel.Children.Add(new TextBlock
        {
            Text = FormatMathUnicode(den),
            FontFamily = new FontFamily("Cambria Math, Segoe UI Symbol, Segoe UI"),
            FontStyle = Windows.UI.Text.FontStyle.Italic,
            FontSize = fontSize,
            Foreground = fg,
            HorizontalAlignment = HorizontalAlignment.Center,
        });
        return panel;
    }

    private static UIElement BuildMermaidCard(FrameworkElement host, string code, Brush fg)
    {
        var header = new Grid();
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var tag = new TextBlock
        {
            Text = "MERMAID DIAGRAM",
            FontFamily = new FontFamily("Cascadia Mono, Consolas, monospace"),
            FontSize = 10,
            FontWeight = FontWeights.SemiBold,
            Opacity = 0.72,
            Foreground = fg,
            VerticalAlignment = VerticalAlignment.Center,
        };
        header.Children.Add(tag);

        var copyBtn = CreateActionPill(host, I18n.T("common.copy"));
        copyBtn.Click += (_, _) => CopyPlainText(code);
        Grid.SetColumn(copyBtn, 1);
        header.Children.Add(copyBtn);

        var (horizontal, edges, standalone) = ParseMermaid(code);
        var diagramHost = new StackPanel { Spacing = 6 };

        if (edges.Count == 0 && standalone.Count == 0)
        {
            diagramHost.Children.Add(new TextBlock
            {
                Text = code,
                FontFamily = new FontFamily("Cascadia Mono, Consolas, monospace"),
                FontSize = 11.5,
                Foreground = fg,
                TextWrapping = TextWrapping.Wrap,
                IsTextSelectionEnabled = true,
            });
        }
        else
        {
            foreach (var (fromLbl, edgeLbl, toLbl) in edges)
            {
                var step = new StackPanel
                {
                    Orientation = horizontal ? Orientation.Horizontal : Orientation.Vertical,
                    Spacing = 6,
                    HorizontalAlignment = HorizontalAlignment.Center,
                };
                step.Children.Add(BuildMermaidNode(host, fromLbl));
                var arrowGlyph = horizontal ? "→" : "↓";
                var arrowStr = string.IsNullOrEmpty(edgeLbl) ? arrowGlyph : $"{edgeLbl} {arrowGlyph}";
                step.Children.Add(new TextBlock
                {
                    Text = arrowStr,
                    FontFamily = new FontFamily("Cascadia Mono, Consolas, monospace"),
                    FontSize = 11,
                    Foreground = fg,
                    Opacity = 0.75,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                });
                step.Children.Add(BuildMermaidNode(host, toLbl));
                diagramHost.Children.Add(step);
            }
            foreach (var n in standalone)
                diagramHost.Children.Add(BuildMermaidNode(host, n));
        }

        var root = new StackPanel { Spacing = 8 };
        root.Children.Add(header);
        root.Children.Add(diagramHost);

        return new Border
        {
            Background = ThemeRes.Brush(host, "MdInk06Brush"),
            BorderBrush = ThemeRes.Brush(host, "MdLimeBrush"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(14),
            Padding = new Thickness(12, 10, 12, 12),
            Child = root,
        };
    }

    private static Border BuildMermaidNode(FrameworkElement host, string label) =>
        new()
        {
            Background = ThemeRes.Brush(host, "MdCardStrongBrush"),
            BorderBrush = ThemeRes.Brush(host, "MdLimeBrush"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(10),
            Padding = new Thickness(12, 6, 12, 6),
            HorizontalAlignment = HorizontalAlignment.Center,
            Child = new TextBlock
            {
                Text = label,
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = ThemeRes.Brush(host, "MdInkBrush"),
                TextWrapping = TextWrapping.Wrap,
                MaxWidth = 220,
            },
        };

    private static UIElement BuildQuoteOrCallout(FrameworkElement host, List<string> qLines, Brush fg)
    {
        if (qLines.Count > 0 && qLines[0].StartsWith("[!", StringComparison.Ordinal))
        {
            var close = qLines[0].IndexOf(']');
            if (close > 2)
            {
                var kind = qLines[0][2..close].Trim().ToUpperInvariant();
                var inlineTitle = qLines[0][(close + 1)..].Trim();
                var body = string.Join('\n', qLines.Skip(1)).Trim();
                if (body.Length == 0) body = inlineTitle;

                var accentKey = kind switch
                {
                    "TIP" => "MdLimeDeepBrush",
                    "IMPORTANT" => "MdSkyBrush",
                    "WARNING" => "MdFlameBrush",
                    "CAUTION" => "MdErrorBrush",
                    _ => "MdLimeBrush",
                };
                var panel = new StackPanel { Spacing = 4 };
                panel.Children.Add(new TextBlock
                {
                    Text = string.IsNullOrEmpty(inlineTitle) || inlineTitle == body ? kind : $"{kind} · {inlineTitle}",
                    FontSize = 12,
                    FontWeight = FontWeights.Bold,
                    Foreground = ThemeRes.Brush(host, accentKey),
                });
                if (body.Length > 0)
                    panel.Children.Add(BuildInlineRichText(host, body, fg, 13.0, boldAll: false));

                return new Border
                {
                    Background = ThemeRes.Brush(host, "MdLimeFaintBrush"),
                    BorderBrush = ThemeRes.Brush(host, accentKey),
                    BorderThickness = new Thickness(3, 1, 1, 1),
                    CornerRadius = new CornerRadius(10),
                    Padding = new Thickness(12, 8, 12, 8),
                    Child = panel,
                };
            }
        }

        return new Border
        {
            BorderBrush = ThemeRes.Brush(host, "MdInk30Brush"),
            BorderThickness = new Thickness(3, 0, 0, 0),
            Padding = new Thickness(10, 2, 4, 2),
            Child = BuildInlineRichText(host, string.Join('\n', qLines), fg, 13.5, boldAll: false),
        };
    }

    private static UIElement BuildTableElement(FrameworkElement host, string[] headers, List<string[]> rows, Brush fg)
    {
        var cols = Math.Max(1, headers.Length);
        var grid = new Grid { ColumnSpacing = 14, RowSpacing = 6 };
        for (var c = 0; c < cols; c++)
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        for (var r = 0; r < rows.Count; r++)
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

        for (var c = 0; c < headers.Length; c++)
        {
            var h = BuildInlineRichText(host, headers[c], fg, 12.5, boldAll: true);
            Grid.SetRow(h, 0);
            Grid.SetColumn(h, c);
            grid.Children.Add(h);
        }

        var line = new Border
        {
            Height = 1,
            Background = ThemeRes.Brush(host, "MdLineBrush"),
        };
        Grid.SetRow(line, 1);
        Grid.SetColumnSpan(line, cols);
        grid.Children.Add(line);

        for (var r = 0; r < rows.Count; r++)
        {
            var row = rows[r];
            for (var c = 0; c < Math.Min(cols, row.Length); c++)
            {
                var cell = BuildInlineRichText(host, row[c], fg, 12.5, boldAll: false);
                Grid.SetRow(cell, r + 2);
                Grid.SetColumn(cell, c);
                grid.Children.Add(cell);
            }
        }

        return new Border
        {
            Background = ThemeRes.Brush(host, "MdInk06Brush"),
            BorderBrush = ThemeRes.Brush(host, "MdCardRimBrush"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(10),
            Padding = new Thickness(12, 8, 12, 8),
            Child = new ScrollViewer
            {
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollMode = ScrollMode.Auto,
                VerticalScrollMode = ScrollMode.Disabled,
                Content = grid,
            },
        };
    }

    private static RichTextBlock BuildInlineRichText(FrameworkElement host, string input, Brush fg, double fontSize, bool boldAll)
    {
        var rtb = new RichTextBlock
        {
            TextWrapping = TextWrapping.Wrap,
            IsTextSelectionEnabled = true,
            Foreground = fg,
            FontSize = fontSize,
        };
        var p = new Paragraph();
        PopulateInlines(host, p.Inlines, input, fg, fontSize, boldAll);
        rtb.Blocks.Add(p);
        return rtb;
    }

    private static void PopulateInlines(FrameworkElement host, InlineCollection target, string s, Brush fg, double fontSize, bool boldAll)
    {
        var i = 0;
        var plain = new StringBuilder();

        void FlushPlain()
        {
            if (plain.Length == 0) return;
            var run = new Run { Text = plain.ToString() };
            if (boldAll) run.FontWeight = FontWeights.Bold;
            target.Add(run);
            plain.Clear();
        }

        while (i < s.Length)
        {
            // Inline code `...`
            if (s[i] == '`')
            {
                var end = s.IndexOf('`', i + 1);
                if (end > i)
                {
                    FlushPlain();
                    var codeRun = new Run
                    {
                        Text = s[(i + 1)..end],
                        FontFamily = new FontFamily("Cascadia Mono, Consolas, monospace"),
                        FontSize = Math.Max(11, fontSize - 1.5),
                    };
                    target.Add(codeRun);
                    i = end + 1;
                    continue;
                }
            }

            // Inline math $...$
            if (s[i] == '$' && (i == 0 || s[i - 1] != '\\'))
            {
                var end = s.IndexOf('$', i + 1);
                if (end > i + 1)
                {
                    var expr = s[(i + 1)..end];
                    if (!expr.StartsWith(' ') && !expr.EndsWith(' ') && !expr.Contains('\n'))
                    {
                        FlushPlain();
                        if (TrySplitTopLevelFrac(expr, out var num, out var den))
                        {
                            target.Add(new InlineUIContainer
                            {
                                Child = BuildStackedFraction(num, den, fg, Math.Max(11, fontSize - 1)),
                            });
                        }
                        else
                        {
                            target.Add(new Run
                            {
                                Text = FormatMathUnicode(expr),
                                FontFamily = new FontFamily("Cambria Math, Segoe UI Symbol, Segoe UI"),
                                FontStyle = Windows.UI.Text.FontStyle.Italic,
                            });
                        }
                        i = end + 1;
                        continue;
                    }
                }
            }

            // Bold **...**
            if (i + 1 < s.Length && s[i] == '*' && s[i + 1] == '*')
            {
                var end = s.IndexOf("**", i + 2, StringComparison.Ordinal);
                if (end > i + 2)
                {
                    FlushPlain();
                    var bold = new Bold();
                    PopulateInlines(host, bold.Inlines, s[(i + 2)..end], fg, fontSize, boldAll: true);
                    target.Add(bold);
                    i = end + 2;
                    continue;
                }
            }

            // Italic *...*
            if (s[i] == '*')
            {
                var end = s.IndexOf('*', i + 1);
                if (end > i + 1)
                {
                    FlushPlain();
                    var italic = new Italic();
                    italic.Inlines.Add(new Run { Text = s[(i + 1)..end] });
                    target.Add(italic);
                    i = end + 1;
                    continue;
                }
            }

            // Markdown link [label](url)
            if (s[i] == '[')
            {
                var mid = s.IndexOf("](", i + 1, StringComparison.Ordinal);
                if (mid > i)
                {
                    var close = s.IndexOf(')', mid + 2);
                    if (close > mid + 2)
                    {
                        var label = s[(i + 1)..mid];
                        var url = s[(mid + 2)..close].Trim();
                        if (Uri.TryCreate(url, UriKind.Absolute, out var uri)
                            && (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps))
                        {
                            FlushPlain();
                            var link = new Hyperlink { UnderlineStyle = UnderlineStyle.Single };
                            link.Inlines.Add(new Run { Text = label });
                            link.Click += async (_, _) =>
                            {
                                try { await Launcher.LaunchUriAsync(uri); } catch { }
                            };
                            target.Add(link);
                            i = close + 1;
                            continue;
                        }
                    }
                }
            }

            plain.Append(s[i]);
            i++;
        }

        FlushPlain();
    }

    // ─── Math & Mermaid Helpers ──────────────────────────────────────────

    private static bool TrySplitTopLevelFrac(string expr, out string num, out string den)
    {
        num = "";
        den = "";
        var s = expr.Trim();
        if (!s.StartsWith("\\frac", StringComparison.Ordinal)) return false;
        var rest = s[5..].TrimStart();
        if (!TryTakeBraced(rest, out num, out var afterNum)) return false;
        if (!TryTakeBraced(afterNum.TrimStart(), out den, out var afterDen)) return false;
        return afterDen.Trim().Length == 0;
    }

    private static bool TryTakeBraced(string s, out string inner, out string rest)
    {
        inner = "";
        rest = s;
        if (!s.StartsWith('{')) return false;
        var depth = 0;
        for (var i = 0; i < s.Length; i++)
        {
            if (s[i] == '{') depth++;
            else if (s[i] == '}')
            {
                depth--;
                if (depth == 0)
                {
                    inner = s[1..i];
                    rest = s[(i + 1)..];
                    return true;
                }
            }
        }
        return false;
    }

    public static string FormatMathUnicode(string expr)
    {
        var s = expr.Trim();
        s = ReplaceBracedCmd(s, "\\text", x => x);
        s = ReplaceBracedCmd(s, "\\mathrm", x => x);
        s = ReplaceBracedCmd(s, "\\mathbf", x => x);
        s = ReplaceBracedCmd(s, "\\sqrt", x => $"√({x})");

        while (true)
        {
            var pos = s.IndexOf("\\frac", StringComparison.Ordinal);
            if (pos < 0) break;
            if (TryTakeBraced(s[(pos + 5)..].TrimStart(), out var n, out var r1)
                && TryTakeBraced(r1.TrimStart(), out var d, out var r2))
            {
                var nc = n.Length <= 2 ? n : $"({n})";
                var dc = d.Length <= 2 ? d : $"({d})";
                s = s[..pos] + $"{nc}⁄{dc}" + r2;
            }
            else break;
        }

        (string Key, string Val)[] symbols =
        [
            ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
            ("\\epsilon", "ε"), ("\\varepsilon", "ε"), ("\\theta", "θ"), ("\\lambda", "λ"),
            ("\\mu", "μ"), ("\\pi", "π"), ("\\rho", "ρ"), ("\\sigma", "σ"),
            ("\\tau", "τ"), ("\\phi", "φ"), ("\\varphi", "φ"), ("\\omega", "ω"),
            ("\\Delta", "Δ"), ("\\Gamma", "Γ"), ("\\Lambda", "Λ"), ("\\Omega", "Ω"),
            ("\\Sigma", "Σ"), ("\\Pi", "Π"), ("\\infty", "∞"), ("\\partial", "∂"),
            ("\\nabla", "∇"), ("\\pm", "±"), ("\\times", "×"), ("\\cdot", "·"),
            ("\\div", "÷"), ("\\leq", "≤"), ("\\le", "≤"), ("\\geq", "≥"), ("\\ge", "≥"),
            ("\\neq", "≠"), ("\\ne", "≠"), ("\\approx", "≈"), ("\\equiv", "≡"),
            ("\\rightarrow", "→"), ("\\to", "→"), ("\\leftarrow", "←"),
            ("\\Rightarrow", "⇒"), ("\\Leftarrow", "⇐"), ("\\forall", "∀"), ("\\exists", "∃"),
            ("\\in", "∈"), ("\\notin", "∉"), ("\\subseteq", "⊆"), ("\\subset", "⊂"),
            ("\\sum", "∑"), ("\\prod", "∏"), ("\\int", "∫"),
            ("\\left", ""), ("\\right", ""), ("\\,", " "), ("\\;", " "), ("\\quad", "  "),
        ];
        foreach (var (k, v) in symbols)
            s = s.Replace(k, v, StringComparison.Ordinal);

        // Convert subscripts and superscripts using Unicode sub/sup characters where available
        var sb = new StringBuilder();
        var idx = 0;
        while (idx < s.Length)
        {
            var ch = s[idx];
            if ((ch == '_' || ch == '^') && idx + 1 < s.Length)
            {
                var isSub = ch == '_';
                idx++;
                string group;
                if (s[idx] == '{' && TryTakeBraced(s[idx..], out var g, out var rem))
                {
                    group = g;
                    idx = s.Length - rem.Length;
                }
                else
                {
                    group = s[idx].ToString();
                    idx++;
                }
                sb.Append(ToUnicodeScript(group, isSub));
                continue;
            }
            if (ch is not '{' and not '}')
                sb.Append(ch);
            idx++;
        }
        return sb.ToString();
    }

    private static string ReplaceBracedCmd(string s, string cmd, Func<string, string> map)
    {
        var cur = s;
        while (true)
        {
            var pos = cur.IndexOf(cmd, StringComparison.Ordinal);
            if (pos < 0) break;
            if (TryTakeBraced(cur[(pos + cmd.Length)..].TrimStart(), out var inner, out var rem))
                cur = cur[..pos] + map(inner) + rem;
            else break;
        }
        return cur;
    }

    private static string ToUnicodeScript(string text, bool sub)
    {
        var mapped = new StringBuilder();
        var allMapped = true;
        foreach (var c in text)
        {
            var mc = sub ? MapSubChar(c) : MapSupChar(c);
            if (mc is null) { allMapped = false; break; }
            mapped.Append(mc.Value);
        }
        if (allMapped && mapped.Length > 0) return mapped.ToString();
        return sub ? $"_({text})" : $"^({text})";
    }

    private static char? MapSubChar(char c) => c switch
    {
        '0' => '₀', '1' => '₁', '2' => '₂', '3' => '₃', '4' => '₄',
        '5' => '₅', '6' => '₆', '7' => '₇', '8' => '₈', '9' => '₉',
        '+' => '₊', '-' => '₋', '=' => '₌', '(' => '₍', ')' => '₎',
        'a' => 'ₐ', 'e' => 'ₑ', 'h' => 'ₕ', 'i' => 'ᵢ', 'j' => 'ⱼ',
        'k' => 'ₖ', 'l' => 'ₗ', 'm' => 'ₘ', 'n' => 'ₙ', 'o' => 'ₒ',
        'p' => 'ₚ', 'r' => 'ᵣ', 's' => 'ₛ', 't' => 'ₜ', 'u' => 'ᵤ',
        'v' => 'ᵥ', 'x' => 'ₓ',
        _ => null,
    };

    private static char? MapSupChar(char c) => c switch
    {
        '0' => '⁰', '1' => '¹', '2' => '²', '3' => '³', '4' => '⁴',
        '5' => '⁵', '6' => '⁶', '7' => '⁷', '8' => '⁸', '9' => '⁹',
        '+' => '⁺', '-' => '⁻', '=' => '⁼', '(' => '⁽', ')' => '⁾',
        'i' => 'ⁱ', 'n' => 'ⁿ',
        _ => null,
    };

    private static (bool Horizontal, List<(string From, string? Edge, string To)> Edges, List<string> Standalone) ParseMermaid(string code)
    {
        var horizontal = false;
        var labels = new Dictionary<string, string>(StringComparer.Ordinal);
        var edges = new List<(string, string?, string)>();
        var standalone = new List<string>();

        foreach (var rawLine in code.Split('\n'))
        {
            var line = rawLine.Trim().TrimEnd(';');
            if (line.Length == 0 || line.StartsWith("%%", StringComparison.Ordinal)) continue;
            if (line.StartsWith("graph ", StringComparison.Ordinal) || line.StartsWith("flowchart ", StringComparison.Ordinal))
            {
                var dir = line.Split(' ', StringSplitOptions.RemoveEmptyEntries).Skip(1).FirstOrDefault()?.ToUpperInvariant() ?? "TD";
                horizontal = dir is "LR" or "RL";
                continue;
            }
            if (line.StartsWith("sequenceDiagram", StringComparison.Ordinal) || line.StartsWith("subgraph ", StringComparison.Ordinal) || line == "end")
                continue;
            if (line.StartsWith("participant ", StringComparison.Ordinal))
            {
                var rest = line[12..].Trim();
                var split = rest.Split(" as ", 2, StringSplitOptions.TrimEntries);
                labels[split[0]] = (split.Length > 1 ? split[1] : split[0]).Trim('"');
                continue;
            }

            // Sequence diagram A->>B: msg
            var colonIdx = line.IndexOf(':');
            if (colonIdx > 0)
            {
                var lhs = line[..colonIdx];
                var msg = line[(colonIdx + 1)..].Trim();
                var matchedSeq = false;
                foreach (var arr in new[] { "-->>", "->>", "-->", "->" })
                {
                    var p = lhs.IndexOf(arr, StringComparison.Ordinal);
                    if (p > 0)
                    {
                        var fId = lhs[..p].Trim();
                        var tId = lhs[(p + arr.Length)..].Trim();
                        edges.Add((labels.GetValueOrDefault(fId, fId), msg.Length > 0 ? msg : null, labels.GetValueOrDefault(tId, tId)));
                        matchedSeq = true;
                        break;
                    }
                }
                if (matchedSeq) continue;
            }

            // Flowchart edge
            var matchedFlow = false;
            foreach (var arr in new[] { "==>", "-.->", "-->", "---", "->" })
            {
                var p = line.IndexOf(arr, StringComparison.Ordinal);
                if (p > 0)
                {
                    var lhs = line[..p].Trim();
                    var rhs = line[(p + arr.Length)..].Trim();
                    string? edgeLbl = null;
                    if (rhs.StartsWith('|'))
                    {
                        var bar2 = rhs.IndexOf('|', 1);
                        if (bar2 > 0)
                        {
                            edgeLbl = rhs[1..bar2].Trim();
                            rhs = rhs[(bar2 + 1)..].Trim();
                        }
                    }
                    var (fId, fLbl) = ExtractMermaidNode(lhs, labels);
                    var (tId, tLbl) = ExtractMermaidNode(rhs, labels);
                    if (fId.Length > 0 && tId.Length > 0)
                    {
                        edges.Add((fLbl, string.IsNullOrEmpty(edgeLbl) ? null : edgeLbl, tLbl));
                        matchedFlow = true;
                    }
                    break;
                }
            }
            if (matchedFlow) continue;

            var (nid, nlbl) = ExtractMermaidNode(line, labels);
            if (nid.Length > 0 && !standalone.Contains(nlbl))
                standalone.Add(nlbl);
        }

        return (horizontal, edges, standalone);
    }

    private static (string Id, string Label) ExtractMermaidNode(string raw, Dictionary<string, string> map)
    {
        var s = raw.Trim();
        foreach (var (open, close) in new[] { ('[', ']'), ('(', ')'), ('{', '}') })
        {
            var pos = s.IndexOf(open);
            if (pos > 0 && s.EndsWith(close))
            {
                var id = s[..pos].Trim();
                var inner = s[(pos + 1)..^1].Trim().Trim('"', '[', ']', '(', ')');
                var lbl = inner.Length == 0 ? id : inner;
                map[id] = lbl;
                return (id, lbl);
            }
        }
        var cleanId = s.Trim('"');
        return (cleanId, map.GetValueOrDefault(cleanId, cleanId));
    }

    private static Button CreateActionPill(FrameworkElement host, string label) =>
        new()
        {
            Style = (Style)Application.Current.Resources["MdOverlayPillButtonStyle"],
            Height = 26,
            CornerRadius = new CornerRadius(9),
            Padding = new Thickness(11, 0, 11, 0),
            Background = ThemeRes.Brush(host, "MdLimeFaintBrush"),
            BorderBrush = ThemeRes.Brush(host, "MdCardRimBrush"),
            BorderThickness = new Thickness(1),
            Content = new TextBlock
            {
                Text = label,
                FontSize = 11,
                FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = ThemeRes.Brush(host, "MdInkBrush"),
            },
        };

    private static void CopyPlainText(string text)
    {
        try
        {
            var dp = new DataPackage();
            dp.SetText(text ?? "");
            Clipboard.SetContent(dp);
        }
        catch { }
    }
}
