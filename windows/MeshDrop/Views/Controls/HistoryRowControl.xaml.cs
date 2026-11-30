using System;
using System.Threading;
using System.Threading.Tasks;
using MeshDrop.Mock;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.ApplicationModel.DataTransfer;

namespace MeshDrop.Views.Controls;

public sealed partial class HistoryRowControl : UserControl
{
    public static readonly DependencyProperty ItemProperty = DependencyProperty.Register(
        nameof(Item), typeof(MockHistory), typeof(HistoryRowControl),
        new PropertyMetadata(null, (d, _) => ((HistoryRowControl)d).Apply()));

    public MockHistory? Item
    {
        get => GetValue(ItemProperty) as MockHistory;
        set => SetValue(ItemProperty, value);
    }

    private MockHistory? _appliedItem;
    private bool _appliedDark;
    private string? _loadedPreviewKey;
    private string? _loadedMarkdownKey;
    private CancellationTokenSource? _previewCts;

    public HistoryRowControl()
    {
        InitializeComponent();
        Unloaded += (_, _) => CancelPendingPreview();
        ActualThemeChanged += (_, _) =>
        {
            _loadedMarkdownKey = null;
            _appliedItem = null;
            Apply();
        };
    }

    private void CancelPendingPreview()
    {
        if (_previewCts is null) return;
        try { _previewCts.Cancel(); _previewCts.Dispose(); } catch { }
        _previewCts = null;
    }

    private void Apply()
    {
        if (TimeText is null) return;
        var item = Item;
        var dark = ThemeRes.IsDark(this);
        if (ReferenceEquals(_appliedItem, item) && _appliedDark == dark)
            return;
        _appliedItem = item;
        _appliedDark = dark;

        if (item is null)
        {
            CancelPendingPreview();
            _loadedPreviewKey = null;
            ImagePreview.Source = null;
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            SnippetBorder.Visibility = Visibility.Collapsed;
            OpenBtn.Visibility = RevealBtn.Visibility = CopyBtn.Visibility = Visibility.Collapsed;
            return;
        }

        TimeText.Text = item.Time;
        DirArrowText.Text = item.DirArrow;
        PeerText.Text = item.Peer;
        KindLabelText.Text = item.KindLabel;
        SummaryText.Text = item.Summary;
        StatusChip.Text = item.StatusLabel;
        StatusChip.Tone = item.StatusTone;

        var rawText = item.Content ?? "";
        var useRichMd = item.Kind == MockHistoryKind.Text
                        && (RichMarkdownRenderer.IsLongMessage(rawText) || RichMarkdownRenderer.HasRichSyntax(rawText));
        SummaryText.Visibility = useRichMd ? Visibility.Collapsed : Visibility.Visible;
        RichMarkdownHost.Visibility = useRichMd ? Visibility.Visible : Visibility.Collapsed;
        if (useRichMd)
        {
            var mdKey = $"{dark}:{rawText}";
            if (_loadedMarkdownKey != mdKey)
            {
                _loadedMarkdownKey = mdKey;
                RichMarkdownHost.Content = RichMarkdownRenderer.BuildMessageElement(
                    this, rawText, ThemeRes.Brush(this, "MdInkBrush"), outgoing: false);
            }
        }
        else if (_loadedMarkdownKey is not null)
        {
            _loadedMarkdownKey = null;
            RichMarkdownHost.Content = null;
        }

        var hasText = item.Kind == MockHistoryKind.Text && !string.IsNullOrEmpty(item.Content);
        if (item.Kind == MockHistoryKind.Text || string.IsNullOrEmpty(item.LocalPath))
        {
            CancelPendingPreview();
            _loadedPreviewKey = null;
            OpenBtn.Visibility = Visibility.Collapsed;
            RevealBtn.Visibility = Visibility.Collapsed;
            CopyBtn.Visibility = hasText ? Visibility.Visible : Visibility.Collapsed;
            ImagePreview.Source = null;
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            SnippetBorder.Visibility = Visibility.Collapsed;
            return;
        }

        var path = item.LocalPath!;
        var extSource = !string.IsNullOrEmpty(item.Ext) ? item.Ext : (item.LocalPath ?? item.Name);
        UpdateFileAndPreview(path, extSource);
    }

    private void UpdateFileAndPreview(string path, string? extSource)
    {
        var isImg = FileActions.IsImage(extSource) || FileActions.IsImage(path);
        var isTxt = !isImg && (FileActions.IsTextOrCode(extSource) || FileActions.IsTextOrCode(path));

        if (isImg && PreviewCache.TryGetImage(path, 480, out var cachedBmp) && cachedBmp is not null)
        {
            CancelPendingPreview();
            SnippetBorder.Visibility = Visibility.Collapsed;
            OpenBtn.Visibility = RevealBtn.Visibility = CopyBtn.Visibility = Visibility.Visible;
            ImagePreview.Source = cachedBmp;
            ImagePreviewBorder.Visibility = Visibility.Visible;
            _loadedPreviewKey = $"img:{path}";
            return;
        }

        if (isTxt && PreviewCache.TryGetSnippet(path, 1536, 6, out var cachedSnippet))
        {
            CancelPendingPreview();
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            OpenBtn.Visibility = RevealBtn.Visibility = CopyBtn.Visibility = Visibility.Visible;
            if (!string.IsNullOrEmpty(cachedSnippet))
            {
                SnippetText.Text = cachedSnippet;
                SnippetBorder.Visibility = Visibility.Visible;
            }
            else
            {
                SnippetBorder.Visibility = Visibility.Collapsed;
            }
            _loadedPreviewKey = $"txt:{path}";
            return;
        }

        if (PreviewCache.TryGetExists(path, out var existsNow))
        {
            OpenBtn.Visibility = RevealBtn.Visibility = CopyBtn.Visibility =
                existsNow ? Visibility.Visible : Visibility.Collapsed;
            if (!existsNow)
            {
                CancelPendingPreview();
                _loadedPreviewKey = null;
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                SnippetBorder.Visibility = Visibility.Collapsed;
                return;
            }
        }

        var key = $"{(isImg ? "img" : isTxt ? "txt" : "file")}:{path}";
        if (_loadedPreviewKey == key) return;
        _loadedPreviewKey = key;

        CancelPendingPreview();
        var cts = new CancellationTokenSource();
        _previewCts = cts;
        _ = LoadInlinePreviewAsync(path, isImg, isTxt, key, cts.Token);
    }

    private async Task LoadInlinePreviewAsync(string path, bool isImg, bool isTxt, string expectedKey, CancellationToken ct)
    {
        try
        {
            var exists = await PreviewCache.CheckExistsAsync(path, ct);
            if (ct.IsCancellationRequested || _loadedPreviewKey != expectedKey) return;

            OpenBtn.Visibility = RevealBtn.Visibility = CopyBtn.Visibility =
                exists ? Visibility.Visible : Visibility.Collapsed;
            if (!exists || (!isImg && !isTxt))
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                SnippetBorder.Visibility = Visibility.Collapsed;
                return;
            }

            if (isImg)
            {
                SnippetBorder.Visibility = Visibility.Collapsed;
                var bmp = await PreviewCache.GetImageAsync(path, 480, ct);
                if (ct.IsCancellationRequested || _loadedPreviewKey != expectedKey) return;
                if (bmp is not null)
                {
                    ImagePreview.Source = bmp;
                    ImagePreviewBorder.Visibility = Visibility.Visible;
                }
                else
                {
                    ImagePreviewBorder.Visibility = Visibility.Collapsed;
                }
            }
            else
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                var snippet = await PreviewCache.GetSnippetAsync(path, maxBytes: 1536, maxLines: 6, ct);
                if (ct.IsCancellationRequested || _loadedPreviewKey != expectedKey) return;
                if (!string.IsNullOrEmpty(snippet))
                {
                    SnippetText.Text = snippet;
                    SnippetBorder.Visibility = Visibility.Visible;
                }
                else
                {
                    SnippetBorder.Visibility = Visibility.Collapsed;
                }
            }
        }
        catch
        {
            if (!ct.IsCancellationRequested && _loadedPreviewKey == expectedKey)
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                SnippetBorder.Visibility = Visibility.Collapsed;
            }
        }
    }

    private async void OnPreviewTap(object sender, TappedRoutedEventArgs e)
    {
        e.Handled = true;
        await FileActions.PreviewAsync(Item?.LocalPath, XamlRoot);
    }

    private void OnOpenClick(object sender, RoutedEventArgs e) => FileActions.Open(Item?.LocalPath);

    private void OnRevealClick(object sender, RoutedEventArgs e) => FileActions.Reveal(Item?.LocalPath);

    private void OnCopyClick(object sender, RoutedEventArgs e)
    {
        var item = Item;
        if (item is null) return;
        if (item.Kind == MockHistoryKind.Text)
        {
            var dp = new DataPackage();
            dp.SetText(item.Content ?? "");
            Clipboard.SetContent(dp);
        }
        else
        {
            FileActions.CopyFileOrText(item.LocalPath);
        }
    }
}
