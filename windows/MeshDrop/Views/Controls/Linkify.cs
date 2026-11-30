using System;
using System.Text.RegularExpressions;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;

namespace MeshDrop.Views.Controls;

public static class Linkify
{
    private static readonly Regex Pattern = new(
        @"(?<url>https?://[^\s]+|www\.[^\s]+)|(?<code>(?<!\d)\d{4,8}(?!\d))",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private const string UrlTrailTrim = ".,;:!?)]}'\"，。！？）】";

    public static readonly DependencyProperty TextProperty = DependencyProperty.RegisterAttached(
        "Text", typeof(string), typeof(Linkify), new PropertyMetadata(null, OnPropertyChanged));

    public static readonly DependencyProperty IsOnAccentProperty = DependencyProperty.RegisterAttached(
        "IsOnAccent", typeof(bool), typeof(Linkify), new PropertyMetadata(false, OnPropertyChanged));

    private static readonly DependencyProperty AppliedKeyProperty = DependencyProperty.RegisterAttached(
        "AppliedKey", typeof(string), typeof(Linkify), new PropertyMetadata(null));

    public static string GetText(DependencyObject o) => (string)o.GetValue(TextProperty);
    public static void SetText(DependencyObject o, string v) => o.SetValue(TextProperty, v);

    public static bool GetIsOnAccent(DependencyObject o) => (bool)o.GetValue(IsOnAccentProperty);
    public static void SetIsOnAccent(DependencyObject o, bool v) => o.SetValue(IsOnAccentProperty, v);

    public static void SetContent(RichTextBlock rtb, string? text, bool onAccent)
    {
        var s = text ?? "";
        var key = $"{ThemeRes.IsDark(rtb)}:{onAccent}:{s}";
        if (string.Equals(rtb.GetValue(AppliedKeyProperty) as string, key, StringComparison.Ordinal))
            return;
        rtb.SetValue(AppliedKeyProperty, key);
        Build(rtb, s, onAccent);
    }

    public static void Refresh(RichTextBlock rtb) => SetContent(rtb, GetText(rtb), GetIsOnAccent(rtb));

    private static void OnPropertyChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
    {
        if (d is RichTextBlock rtb) SetContent(rtb, GetText(rtb), GetIsOnAccent(rtb));
    }

    private static void Build(RichTextBlock rtb, string text, bool onAccent)
    {
        rtb.Blocks.Clear();
        var para = new Paragraph();

        var last = 0;
        foreach (Match m in Pattern.Matches(text))
        {
            if (m.Index > last) AddPlain(para, text.Substring(last, m.Index - last));

            if (m.Groups["url"].Success)
            {
                var raw = m.Value;
                var end = raw.Length;
                while (end > 0 && UrlTrailTrim.IndexOf(raw[end - 1]) >= 0) end--;
                AddUrl(para, raw.Substring(0, end), rtb, onAccent);
                if (end < raw.Length) AddPlain(para, raw.Substring(end));
            }
            else
            {
                AddCode(para, m.Value, rtb, onAccent);
            }
            last = m.Index + m.Length;
        }
        if (last < text.Length) AddPlain(para, text.Substring(last));

        rtb.Blocks.Add(para);
    }

    private static void AddPlain(Paragraph para, string s) => para.Inlines.Add(new Run { Text = s });

    private static void AddUrl(Paragraph para, string url, FrameworkElement fe, bool onAccent)
    {
        var link = new Hyperlink
        {
            Foreground = onAccent
                ? new SolidColorBrush(Colors.White)
                : ThemeRes.Brush(fe, "MdLimeBrush"),
            UnderlineStyle = UnderlineStyle.Single,
        };
        var target = url.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? "https://" + url : url;
        if (Uri.TryCreate(target, UriKind.Absolute, out var uri)) link.NavigateUri = uri;
        ToolTipService.SetToolTip(link, url);
        link.Inlines.Add(new Run { Text = url });
        para.Inlines.Add(link);
    }

    private static void AddCode(Paragraph para, string code, FrameworkElement fe, bool onAccent)
    {
        var link = new Hyperlink
        {
            Foreground = onAccent
                ? new SolidColorBrush(Colors.White)
                : ThemeRes.Brush(fe, "MdLimeDeepBrush"),
            UnderlineStyle = UnderlineStyle.None,
        };
        ToolTipService.SetToolTip(link, I18n.T("common.clickToCopy"));
        link.Inlines.Add(new Run
        {
            Text = code,
            FontWeight = onAccent ? FontWeights.Bold : FontWeights.SemiBold,
        });
        link.Click += (_, _) =>
        {
            var dp = new DataPackage();
            dp.SetText(code);
            Clipboard.SetContent(dp);
        };
        para.Inlines.Add(link);
    }
}
