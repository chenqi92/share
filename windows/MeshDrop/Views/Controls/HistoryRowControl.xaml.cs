using System;
using System.Threading.Tasks;
using MeshDrop.Mock;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Storage;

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

    private string? _loadedPreviewKey;
    private string? _loadedMarkdownKey;

    public HistoryRowControl()
    {
        InitializeComponent();
        Loaded += (_, _) => Apply();
        ActualThemeChanged += (_, _) =>
        {
            _loadedMarkdownKey = null;
            Apply();
        };
    }

    private void Apply()
    {
        if (TimeText is null) return;
        var item = Item;
        if (item is null)
        {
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
            var mdKey = $"{ThemeRes.IsDark(this)}:{rawText}";
            if (_loadedMarkdownKey != mdKey)
            {
                _loadedMarkdownKey = mdKey;
                RichMarkdownHost.Content = RichMarkdownRenderer.BuildMessageElement(
                    this, rawText, ThemeRes.Brush(this, "MdInkBrush"), outgoing: false);
            }
        }
        else
        {
            _loadedMarkdownKey = null;
            RichMarkdownHost.Content = null;
        }

        var hasFile = item.Kind != MockHistoryKind.Text && FileActions.Exists(item.LocalPath);
        var hasText = item.Kind == MockHistoryKind.Text && !string.IsNullOrEmpty(item.Content);

        OpenBtn.Visibility = hasFile ? Visibility.Visible : Visibility.Collapsed;
        RevealBtn.Visibility = hasFile ? Visibility.Visible : Visibility.Collapsed;
        CopyBtn.Visibility = (hasText || hasFile) ? Visibility.Visible : Visibility.Collapsed;

        var extSource = !string.IsNullOrEmpty(item.Ext) ? item.Ext : (item.LocalPath ?? item.Name);
        UpdateInlinePreview(hasFile ? item.LocalPath : null, extSource);
    }

    private void UpdateInlinePreview(string? path, string? extSource)
    {
        if (string.IsNullOrEmpty(path))
        {
            _loadedPreviewKey = null;
            ImagePreview.Source = null;
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            SnippetText.Text = "";
            SnippetBorder.Visibility = Visibility.Collapsed;
            return;
        }

        var isImg = FileActions.IsImage(extSource) || FileActions.IsImage(path);
        var isTxt = !isImg && (FileActions.IsTextOrCode(extSource) || FileActions.IsTextOrCode(path));
        if (!isImg && !isTxt)
        {
            _loadedPreviewKey = null;
            ImagePreview.Source = null;
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            SnippetText.Text = "";
            SnippetBorder.Visibility = Visibility.Collapsed;
            return;
        }

        var key = $"{(isImg ? "img" : "txt")}:{path}";
        if (_loadedPreviewKey == key) return;
        _loadedPreviewKey = key;
        _ = LoadInlinePreviewAsync(path, isImg, key);
    }

    private async Task LoadInlinePreviewAsync(string path, bool isImg, string expectedKey)
    {
        try
        {
            if (isImg)
            {
                SnippetBorder.Visibility = Visibility.Collapsed;
                var file = await StorageFile.GetFileFromPathAsync(path);
                using var stream = await file.OpenReadAsync();
                var bmp = new BitmapImage { DecodePixelWidth = 480 };
                await bmp.SetSourceAsync(stream);
                if (_loadedPreviewKey != expectedKey) return;
                ImagePreview.Source = bmp;
                ImagePreviewBorder.Visibility = Visibility.Visible;
            }
            else
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                var snippet = await FileActions.ReadTextSnippetAsync(path, maxBytes: 1536, maxLines: 6);
                if (_loadedPreviewKey != expectedKey) return;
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
            if (_loadedPreviewKey == expectedKey)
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
