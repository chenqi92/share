using System;
using System.Threading.Tasks;
using MeshDrop.Transport;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Media.Core;
using Windows.Storage;
using Windows.UI;

namespace MeshDrop.Views.Controls;

public sealed partial class MsgBubble : UserControl
{
    public static readonly DependencyProperty HistoryIdProperty = DependencyProperty.Register(
        nameof(HistoryId), typeof(string), typeof(MsgBubble), new PropertyMetadata(""));

    public static readonly DependencyProperty SideProperty = DependencyProperty.Register(
        nameof(Side), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("in", (d, _) => ((MsgBubble)d).Apply()));

    public static readonly DependencyProperty KindProperty = DependencyProperty.Register(
        nameof(Kind), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("text", (d, _) => ((MsgBubble)d).Apply()));

    public static readonly DependencyProperty TextProperty = DependencyProperty.Register(
        nameof(Text), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).Apply()));

    public static readonly DependencyProperty TimeProperty = DependencyProperty.Register(
        nameof(Time), typeof(string), typeof(MsgBubble), new PropertyMetadata(""));

    public static readonly DependencyProperty DeliveredProperty = DependencyProperty.Register(
        nameof(Delivered), typeof(bool), typeof(MsgBubble),
        new PropertyMetadata(false, (d, _) => ((MsgBubble)d).Apply()));

    public static readonly DependencyProperty FileNameProperty = DependencyProperty.Register(
        nameof(FileName), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).Apply()));

    public static readonly DependencyProperty FileSizeProperty = DependencyProperty.Register(
        nameof(FileSize), typeof(string), typeof(MsgBubble), new PropertyMetadata(""));

    public static readonly DependencyProperty FileExtProperty = DependencyProperty.Register(
        nameof(FileExt), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).Apply()));

    public static readonly DependencyProperty LocalPathProperty = DependencyProperty.Register(
        nameof(LocalPath), typeof(string), typeof(MsgBubble),
        new PropertyMetadata(null, (d, _) => ((MsgBubble)d).Apply()));

    public static readonly DependencyProperty StatusTextProperty = DependencyProperty.Register(
        nameof(StatusText), typeof(string), typeof(MsgBubble),
        new PropertyMetadata(null, (d, _) => ((MsgBubble)d).Apply()));

    public string HistoryId { get => GetValue(HistoryIdProperty) as string ?? ""; set => SetValue(HistoryIdProperty, value); }
    public string Side { get => GetValue(SideProperty) as string ?? "in"; set => SetValue(SideProperty, value); }
    public string Kind { get => GetValue(KindProperty) as string ?? "text"; set => SetValue(KindProperty, value); }
    public string? Text { get => GetValue(TextProperty) as string; set => SetValue(TextProperty, value); }
    public string? Time { get => GetValue(TimeProperty) as string; set => SetValue(TimeProperty, value); }
    public bool Delivered { get => (bool)GetValue(DeliveredProperty); set => SetValue(DeliveredProperty, value); }
    public string? FileName { get => GetValue(FileNameProperty) as string; set => SetValue(FileNameProperty, value); }
    public string? FileSize { get => GetValue(FileSizeProperty) as string; set => SetValue(FileSizeProperty, value); }
    public string? FileExt { get => GetValue(FileExtProperty) as string; set => SetValue(FileExtProperty, value); }
    public string? LocalPath { get => GetValue(LocalPathProperty) as string; set => SetValue(LocalPathProperty, value); }
    public string? StatusText { get => GetValue(StatusTextProperty) as string; set => SetValue(StatusTextProperty, value); }

    private string? _loadedPreviewKey;
    private string? _loadedMarkdownKey;

    public MsgBubble()
    {
        InitializeComponent();
        Loaded += (_, _) => Apply();
        Unloaded += (_, _) => ClearMediaSource();
        ActualThemeChanged += (_, _) =>
        {
            _loadedMarkdownKey = null;
            Apply();
        };
    }

    private void ClearMediaSource()
    {
        try { MediaPreview.Source = null; } catch { }
    }

    private void Apply()
    {
        if (Bubble is null) return;

        var outgoing = Side == "out";
        Bubble.HorizontalAlignment = outgoing ? HorizontalAlignment.Right : HorizontalAlignment.Left;

        var fg = ThemeRes.Brush(this, outgoing ? "MdBubbleOutFgBrush" : "MdBubbleInFgBrush");
        FileNameText.Foreground = fg;
        FileSizeText.Foreground = fg;
        TransferStatusText.Foreground = fg;
        QuickCopyTextIcon.Foreground = fg;

        if (outgoing)
        {
            Bubble.Background = ThemeRes.Brush(this, "MdBubbleOutBgBrush");
            Bubble.BorderBrush = new SolidColorBrush(Color.FromArgb(0x47, 0xFF, 0xFF, 0xFF));
            Bubble.CornerRadius = new CornerRadius(20, 6, 20, 20);
            TextRun.Foreground = fg;
            TimeText.Foreground = fg;
            DeliveredText.Foreground = fg;
            DeliveredText.Opacity = 0.85;

            var pillBg = new SolidColorBrush(Color.FromArgb(0x28, 0xFF, 0xFF, 0xFF));
            var pillRim = new SolidColorBrush(Color.FromArgb(0x47, 0xFF, 0xFF, 0xFF));
            FileBadge.Background = pillBg;
            FileBadge.BorderBrush = pillRim;
            FileKindIcon.Foreground = fg;
            FileExtText.Foreground = fg;

            SnippetBorder.Background = new SolidColorBrush(Color.FromArgb(0x30, 0x04, 0x13, 0x21));
            SnippetBorder.BorderBrush = pillRim;
            SnippetText.Foreground = fg;

            StyleActionPill(QuickOpenBtn, pillBg, pillRim, fg);
            StyleActionPill(QuickRevealBtn, pillBg, pillRim, fg);
            StyleActionPill(QuickCopyFileBtn, pillBg, pillRim, fg);
        }
        else
        {
            Bubble.Background = ThemeRes.Brush(this, "MdBubbleInBgBrush");
            Bubble.BorderBrush = ThemeRes.Brush(this, "MdCardRimBrush");
            Bubble.CornerRadius = new CornerRadius(6, 20, 20, 20);
            TextRun.Foreground = fg;
            TimeText.Foreground = ThemeRes.Brush(this, "MdInk60Brush");
            DeliveredText.Foreground = ThemeRes.Brush(this, "MdLimeDeepBrush");
            DeliveredText.Opacity = 1.0;

            var badgeBg = ThemeRes.Brush(this, "MdLimeFaintBrush");
            var badgeRim = ThemeRes.Brush(this, "MdCardRimBrush");
            var accentFg = ThemeRes.Brush(this, "MdLimeBrush");
            FileBadge.Background = badgeBg;
            FileBadge.BorderBrush = badgeRim;
            FileKindIcon.Foreground = accentFg;
            FileExtText.Foreground = ThemeRes.Brush(this, "MdInk60Brush");

            SnippetBorder.Background = ThemeRes.Brush(this, "MdInk06Brush");
            SnippetBorder.BorderBrush = badgeRim;
            SnippetText.Foreground = fg;

            var btnBg = ThemeRes.Brush(this, "MdGlassBrush");
            StyleActionPill(QuickOpenBtn, btnBg, badgeRim, fg);
            StyleActionPill(QuickRevealBtn, btnBg, badgeRim, fg);
            StyleActionPill(QuickCopyFileBtn, btnBg, badgeRim, fg);
        }

        var isText = Kind == "text";
        var rawText = Text ?? "";
        var useRichMd = isText && (RichMarkdownRenderer.IsLongMessage(rawText) || RichMarkdownRenderer.HasRichSyntax(rawText));

        TextRun.Visibility = (isText && !useRichMd) ? Visibility.Visible : Visibility.Collapsed;
        RichMarkdownHost.Visibility = useRichMd ? Visibility.Visible : Visibility.Collapsed;
        if (useRichMd)
        {
            var mdKey = $"{Side}:{ThemeRes.IsDark(this)}:{rawText}";
            if (_loadedMarkdownKey != mdKey)
            {
                _loadedMarkdownKey = mdKey;
                RichMarkdownHost.Content = RichMarkdownRenderer.BuildMessageElement(this, rawText, fg, outgoing);
            }
        }
        else
        {
            _loadedMarkdownKey = null;
            RichMarkdownHost.Content = null;
        }

        var hasLocal = !isText && FileActions.Exists(LocalPath);
        var extSource = !string.IsNullOrEmpty(FileExt) ? FileExt : (LocalPath ?? FileName);
        FileKindIcon.Glyph = FileActions.MediaGlyph(extSource);

        QuickCopyTextBtn.Visibility = (isText && rawText.Length > 0) ? Visibility.Visible : Visibility.Collapsed;
        FileRow.Visibility = !isText ? Visibility.Visible : Visibility.Collapsed;
        FileActionRow.Visibility = hasLocal ? Visibility.Visible : Visibility.Collapsed;
        TransferStatusText.Visibility = string.IsNullOrWhiteSpace(StatusText) ? Visibility.Collapsed : Visibility.Visible;
        DeliveredText.Visibility = (outgoing && Delivered) ? Visibility.Visible : Visibility.Collapsed;

        UpdateInlinePreview(hasLocal ? LocalPath : null, extSource);
    }

    private static void StyleActionPill(Button btn, Brush bg, Brush border, Brush fg)
    {
        btn.Background = bg;
        btn.BorderBrush = border;
        btn.Foreground = fg;
    }

    private void UpdateInlinePreview(string? path, string? extSource)
    {
        if (string.IsNullOrEmpty(path))
        {
            _loadedPreviewKey = null;
            ImagePreview.Source = null;
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            ClearMediaSource();
            MediaPreviewBorder.Visibility = Visibility.Collapsed;
            SnippetText.Text = "";
            SnippetBorder.Visibility = Visibility.Collapsed;
            return;
        }

        var isImg = FileActions.IsImage(extSource) || FileActions.IsImage(path);
        var isVid = !isImg && (FileActions.IsVideo(extSource) || FileActions.IsVideo(path));
        var isAud = !isImg && !isVid && (FileActions.IsAudio(extSource) || FileActions.IsAudio(path));
        var isTxt = !isImg && !isVid && !isAud && (FileActions.IsTextOrCode(extSource) || FileActions.IsTextOrCode(path));

        if (!isImg && !isVid && !isAud && !isTxt)
        {
            _loadedPreviewKey = null;
            ImagePreview.Source = null;
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            ClearMediaSource();
            MediaPreviewBorder.Visibility = Visibility.Collapsed;
            SnippetText.Text = "";
            SnippetBorder.Visibility = Visibility.Collapsed;
            return;
        }

        var tag = isImg ? "img" : isVid ? "vid" : isAud ? "aud" : "txt";
        var key = $"{tag}:{path}";
        if (_loadedPreviewKey == key) return;
        _loadedPreviewKey = key;

        if (isVid || isAud)
        {
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            SnippetBorder.Visibility = Visibility.Collapsed;
            try
            {
                MediaPreview.Height = isVid ? 210 : 82;
                if (MediaPreview.TransportControls is { } tc)
                    tc.IsCompact = true;
                MediaPreview.Source = MediaSource.CreateFromUri(new Uri(path));
                MediaPreviewBorder.Visibility = Visibility.Visible;
            }
            catch
            {
                MediaPreviewBorder.Visibility = Visibility.Collapsed;
            }
            return;
        }

        ClearMediaSource();
        MediaPreviewBorder.Visibility = Visibility.Collapsed;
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
                var bmp = new BitmapImage { DecodePixelWidth = 640 };
                await bmp.SetSourceAsync(stream);
                if (_loadedPreviewKey != expectedKey) return;
                ImagePreview.Source = bmp;
                ImagePreviewBorder.Visibility = Visibility.Visible;
            }
            else
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                var snippet = await FileActions.ReadTextSnippetAsync(path);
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

    private void OnMenuOpening(object sender, object e)
    {
        CopyTextItem.Visibility = Kind == "text" ? Visibility.Visible : Visibility.Collapsed;
        OpenFileItem.Visibility = RevealFileItem.Visibility = SaveFileItem.Visibility =
            Kind != "text" ? Visibility.Visible : Visibility.Collapsed;
        OpenFileItem.IsEnabled = RevealFileItem.IsEnabled = SaveFileItem.IsEnabled = FileActions.Exists(LocalPath);
    }

    private void OnCopyText(object sender, RoutedEventArgs e)
    {
        var data = new DataPackage();
        data.SetText(Text ?? "");
        Clipboard.SetContent(data);
    }

    private void OnCopyFileClick(object sender, RoutedEventArgs e) => FileActions.CopyFileOrText(LocalPath);

    private async void OnDelete(object sender, RoutedEventArgs e)
    {
        if (!Guid.TryParse(HistoryId, out var id)) return;
        var confirm = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = I18n.T("msg.deleteTitle"),
            Content = I18n.T("msg.deleteDetail"),
            PrimaryButtonText = I18n.T("msg.deleteConfirm"),
            CloseButtonText = I18n.T("file.close"),
            DefaultButton = ContentDialogButton.Close,
        };
        if (await confirm.ShowAsync() == ContentDialogResult.Primary) ShareEngine.Shared.RemoveHistoryItem(id);
    }

    private async void OnFileTapped(object sender, Microsoft.UI.Xaml.Input.TappedRoutedEventArgs e)
    {
        e.Handled = true;
        await FileActions.PreviewAsync(LocalPath, XamlRoot);
    }

    private async void OnFileOpen(object sender, RoutedEventArgs e) => await FileActions.PreviewAsync(LocalPath, XamlRoot);
    private void OnFileLaunch(object sender, RoutedEventArgs e) => FileActions.Open(LocalPath);
    private void OnFileReveal(object sender, RoutedEventArgs e) => FileActions.Reveal(LocalPath);
    private void OnFileSaveCopy(object sender, RoutedEventArgs e) => FileActions.SaveCopy(LocalPath);
}
