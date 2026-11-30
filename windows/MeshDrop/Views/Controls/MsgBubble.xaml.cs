using System;
using System.Threading;
using System.Threading.Tasks;
using MeshDrop.Mock;
using MeshDrop.Transport;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.Media.Core;
using Windows.UI;

namespace MeshDrop.Views.Controls;

public sealed partial class MsgBubble : UserControl
{
    private static readonly SolidColorBrush s_outBorderBrush = new(Color.FromArgb(0x40, 0xFF, 0xFF, 0xFF));
    private static readonly SolidColorBrush s_outPillBg = new(Color.FromArgb(0x28, 0xFF, 0xFF, 0xFF));
    private static readonly SolidColorBrush s_outPillRim = new(Color.FromArgb(0x47, 0xFF, 0xFF, 0xFF));
    private static readonly SolidColorBrush s_outSnippetBg = new(Color.FromArgb(0x2E, 0x04, 0x13, 0x21));

    public static readonly DependencyProperty MessageProperty = DependencyProperty.Register(
        nameof(Message), typeof(MockMessage), typeof(MsgBubble),
        new PropertyMetadata(null, (d, _) => ((MsgBubble)d).OnMessagePropertyChanged()));

    public static readonly DependencyProperty HistoryIdProperty = DependencyProperty.Register(
        nameof(HistoryId), typeof(string), typeof(MsgBubble), new PropertyMetadata(""));

    public static readonly DependencyProperty SideProperty = DependencyProperty.Register(
        nameof(Side), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("in", (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty KindProperty = DependencyProperty.Register(
        nameof(Kind), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("text", (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty TextProperty = DependencyProperty.Register(
        nameof(Text), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty TimeProperty = DependencyProperty.Register(
        nameof(Time), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty DeliveredProperty = DependencyProperty.Register(
        nameof(Delivered), typeof(bool), typeof(MsgBubble),
        new PropertyMetadata(false, (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty FileNameProperty = DependencyProperty.Register(
        nameof(FileName), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty FileSizeProperty = DependencyProperty.Register(
        nameof(FileSize), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty FileExtProperty = DependencyProperty.Register(
        nameof(FileExt), typeof(string), typeof(MsgBubble),
        new PropertyMetadata("", (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty LocalPathProperty = DependencyProperty.Register(
        nameof(LocalPath), typeof(string), typeof(MsgBubble),
        new PropertyMetadata(null, (d, _) => ((MsgBubble)d).ScheduleApply()));

    public static readonly DependencyProperty StatusTextProperty = DependencyProperty.Register(
        nameof(StatusText), typeof(string), typeof(MsgBubble),
        new PropertyMetadata(null, (d, _) => ((MsgBubble)d).ScheduleApply()));

    public MockMessage? Message { get => GetValue(MessageProperty) as MockMessage; set => SetValue(MessageProperty, value); }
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

    private bool _batchUpdating;
    private bool _applyQueued;
    private string? _loadedPreviewKey;
    private string? _loadedMarkdownKey;
    private string? _appliedSideAndTheme;
    private MediaPlayerElement? _lazyMediaPlayer;
    private CancellationTokenSource? _previewCts;

    public MsgBubble()
    {
        InitializeComponent();
        ToolTipService.SetToolTip(QuickOpenBtn, I18n.T("file.open"));
        ToolTipService.SetToolTip(QuickRevealBtn, I18n.T("file.reveal"));
        ToolTipService.SetToolTip(QuickCopyFileBtn, I18n.T("common.copy"));
        ToolTipService.SetToolTip(QuickCopyTextBtn, I18n.T("common.copy"));
        Unloaded += (_, _) =>
        {
            CancelPendingPreview();
            ClearMediaSource();
        };
        ActualThemeChanged += (_, _) =>
        {
            _loadedMarkdownKey = null;
            _appliedSideAndTheme = null;
            Apply();
        };
    }

    private void OnMessagePropertyChanged()
    {
        var m = Message;
        _batchUpdating = true;
        try
        {
            if (m is null)
            {
                HistoryId = "";
                Text = "";
                FileName = "";
                FileSize = "";
                FileExt = "";
                LocalPath = null;
                StatusText = null;
            }
            else
            {
                HistoryId = m.Id;
                Side = m.Side;
                Kind = m.Kind;
                Text = m.Text ?? "";
                Time = m.Time ?? "";
                Delivered = m.Delivered;
                FileName = m.FileName ?? "";
                FileSize = m.FileSize ?? "";
                FileExt = m.FileExt ?? "";
                LocalPath = m.LocalPath;
                StatusText = m.StatusText;
            }
        }
        finally
        {
            _batchUpdating = false;
        }
        Apply();
    }

    private void ScheduleApply()
    {
        if (_batchUpdating || _applyQueued) return;
        _applyQueued = true;
        DispatcherQueue.TryEnqueue(() =>
        {
            _applyQueued = false;
            Apply();
        });
    }

    private void CancelPendingPreview()
    {
        if (_previewCts is null) return;
        try { _previewCts.Cancel(); _previewCts.Dispose(); } catch { }
        _previewCts = null;
    }

    private void ClearMediaSource()
    {
        if (_lazyMediaPlayer is null) return;
        try { _lazyMediaPlayer.Source = null; } catch { }
    }

    private MediaPlayerElement EnsureMediaPlayer()
    {
        if (_lazyMediaPlayer is not null) return _lazyMediaPlayer;
        _lazyMediaPlayer = new MediaPlayerElement
        {
            AreTransportControlsEnabled = true,
            AutoPlay = false,
            Stretch = Stretch.Uniform,
            MaxWidth = 300,
            MaxHeight = 200,
        };
        if (_lazyMediaPlayer.TransportControls is { } tc)
            tc.IsCompact = true;
        MediaPreviewBorder.Child = _lazyMediaPlayer;
        return _lazyMediaPlayer;
    }

    private void Apply()
    {
        if (Bubble is null) return;

        var outgoing = Side == "out";
        var isText = Kind == "text";
        var rawText = Text ?? "";
        var useRichMd = isText && (RichMarkdownRenderer.IsLongMessage(rawText) || RichMarkdownRenderer.HasRichSyntax(rawText));

        var align = outgoing ? HorizontalAlignment.Right : HorizontalAlignment.Left;
        BubbleColumn.HorizontalAlignment = align;
        Bubble.HorizontalAlignment = align;
        MetaRow.HorizontalAlignment = align;
        TransferStatusText.HorizontalAlignment = align;
        TransferStatusText.TextAlignment = outgoing ? TextAlignment.Right : TextAlignment.Left;

        if (!isText)
        {
            Bubble.Width = 316;
            Bubble.Padding = new Thickness(9);
        }
        else if (useRichMd && RichMarkdownRenderer.IsLongMessage(rawText))
        {
            Bubble.ClearValue(WidthProperty);
            Bubble.Padding = new Thickness(6);
        }
        else
        {
            Bubble.ClearValue(WidthProperty);
            Bubble.Padding = new Thickness(14, 9, 14, 9);
        }

        var dark = ThemeRes.IsDark(this);
        var fg = ThemeRes.Brush(this, outgoing ? "MdBubbleOutFgBrush" : "MdBubbleInFgBrush");
        var styleKey = $"{outgoing}:{dark}";
        if (_appliedSideAndTheme != styleKey)
        {
            _appliedSideAndTheme = styleKey;
            FileNameText.Foreground = fg;
            FileSizeText.Foreground = fg;
            TextRun.Foreground = fg;

            if (outgoing)
            {
                Bubble.Background = ThemeRes.Brush(this, "MdBubbleOutBgBrush");
                Bubble.BorderBrush = s_outBorderBrush;
                Bubble.CornerRadius = new CornerRadius(18, 5, 18, 18);

                FileBadge.Background = s_outPillBg;
                FileBadge.BorderBrush = s_outPillRim;
                FileKindIcon.Foreground = fg;
                FileExtText.Foreground = fg;

                SnippetBorder.Background = s_outSnippetBg;
                SnippetBorder.BorderBrush = s_outPillRim;
                SnippetText.Foreground = fg;

                StyleActionPill(QuickOpenBtn, s_outPillBg, s_outPillRim, fg);
                StyleActionPill(QuickRevealBtn, s_outPillBg, s_outPillRim, fg);
                StyleActionPill(QuickCopyFileBtn, s_outPillBg, s_outPillRim, fg);
            }
            else
            {
                Bubble.Background = ThemeRes.Brush(this, "MdBubbleInBgBrush");
                var badgeRim = ThemeRes.Brush(this, "MdCardRimBrush");
                Bubble.BorderBrush = badgeRim;
                Bubble.CornerRadius = new CornerRadius(5, 18, 18, 18);

                FileBadge.Background = ThemeRes.Brush(this, "MdLimeFaintBrush");
                FileBadge.BorderBrush = badgeRim;
                FileKindIcon.Foreground = ThemeRes.Brush(this, "MdLimeBrush");
                FileExtText.Foreground = ThemeRes.Brush(this, "MdInk60Brush");

                var subtleBg = ThemeRes.Brush(this, "MdInk06Brush");
                SnippetBorder.Background = subtleBg;
                SnippetBorder.BorderBrush = badgeRim;
                SnippetText.Foreground = fg;

                StyleActionPill(QuickOpenBtn, subtleBg, badgeRim, fg);
                StyleActionPill(QuickRevealBtn, subtleBg, badgeRim, fg);
                StyleActionPill(QuickCopyFileBtn, subtleBg, badgeRim, fg);
            }
        }

        TextRun.Visibility = (isText && !useRichMd) ? Visibility.Visible : Visibility.Collapsed;
        if (isText && !useRichMd)
        {
            Linkify.SetContent(TextRun, rawText, outgoing);
        }

        RichMarkdownHost.Visibility = useRichMd ? Visibility.Visible : Visibility.Collapsed;
        if (useRichMd)
        {
            var mdKey = $"{Side}:{dark}:{rawText}";
            if (_loadedMarkdownKey != mdKey)
            {
                _loadedMarkdownKey = mdKey;
                RichMarkdownHost.Content = RichMarkdownRenderer.BuildMessageElement(this, rawText, fg, outgoing);
            }
        }
        else if (_loadedMarkdownKey is not null)
        {
            _loadedMarkdownKey = null;
            RichMarkdownHost.Content = null;
        }

        var extSource = !string.IsNullOrEmpty(FileExt) ? FileExt : (LocalPath ?? FileName);
        if (!isText)
            FileKindIcon.Glyph = FileActions.MediaGlyph(extSource);

        QuickCopyTextBtn.Visibility = (isText && rawText.Length > 0) ? Visibility.Visible : Visibility.Collapsed;
        FileRow.Visibility = !isText ? Visibility.Visible : Visibility.Collapsed;

        var hasStatus = !string.IsNullOrWhiteSpace(StatusText);
        TransferStatusText.Visibility = hasStatus ? Visibility.Visible : Visibility.Collapsed;
        if (hasStatus)
        {
            var isErr = StatusText!.Contains("失败", StringComparison.Ordinal)
                        || StatusText.Contains("Fail", StringComparison.OrdinalIgnoreCase)
                        || StatusText.Contains("error", StringComparison.OrdinalIgnoreCase);
            TransferStatusText.Foreground = ThemeRes.Brush(this, isErr ? "MdErrorBrush" : "MdInk60Brush");
        }

        DeliveredIcon.Visibility = (outgoing && Delivered && !hasStatus) ? Visibility.Visible : Visibility.Collapsed;

        if (isText || string.IsNullOrEmpty(LocalPath))
        {
            FileBadge.Visibility = Visibility.Visible;
            FileActionRow.Visibility = Visibility.Collapsed;
            ResetInlinePreview();
        }
        else
        {
            ApplyFileStateAndPreview(LocalPath!, extSource);
        }
    }

    private void ApplyFileStateAndPreview(string path, string? extSource)
    {
        var isImg = FileActions.IsImage(extSource) || FileActions.IsImage(path);
        var isVid = !isImg && (FileActions.IsVideo(extSource) || FileActions.IsVideo(path));
        var isAud = !isImg && !isVid && (FileActions.IsAudio(extSource) || FileActions.IsAudio(path));
        var isTxt = !isImg && !isVid && !isAud && (FileActions.IsTextOrCode(extSource) || FileActions.IsTextOrCode(path));

        // 1. 优先命中内存缓存，0ms 同步完成渲染，绝不抖动！
        if (isImg && PreviewCache.TryGetImage(path, 600, out var cachedBmp) && cachedBmp is not null)
        {
            CancelPendingPreview();
            ClearMediaSource();
            MediaPreviewBorder.Visibility = Visibility.Collapsed;
            SnippetBorder.Visibility = Visibility.Collapsed;
            FileActionRow.Visibility = Visibility.Visible;
            FileBadge.Visibility = Visibility.Collapsed;
            ImagePreview.Source = cachedBmp;
            ImagePreviewBorder.Visibility = Visibility.Visible;
            _loadedPreviewKey = $"img:{path}";
            return;
        }

        if (isTxt && PreviewCache.TryGetSnippet(path, 2048, 8, out var cachedSnippet))
        {
            CancelPendingPreview();
            ClearMediaSource();
            MediaPreviewBorder.Visibility = Visibility.Collapsed;
            ImagePreviewBorder.Visibility = Visibility.Collapsed;
            FileActionRow.Visibility = Visibility.Visible;
            FileBadge.Visibility = Visibility.Visible;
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
            FileActionRow.Visibility = existsNow ? Visibility.Visible : Visibility.Collapsed;
            FileBadge.Visibility = (existsNow && isImg) ? Visibility.Collapsed : Visibility.Visible;
            if (!existsNow)
            {
                ResetInlinePreview();
                return;
            }
        }

        var tag = isImg ? "img" : isVid ? "vid" : isAud ? "aud" : isTxt ? "txt" : "file";
        var key = $"{tag}:{path}";
        if (_loadedPreviewKey == key) return;
        _loadedPreviewKey = key;

        CancelPendingPreview();
        var cts = new CancellationTokenSource();
        _previewCts = cts;
        _ = LoadFilePreviewAsync(path, isImg, isVid, isAud, isTxt, key, cts.Token);
    }

    private void ResetInlinePreview()
    {
        CancelPendingPreview();
        _loadedPreviewKey = null;
        ImagePreview.Source = null;
        ImagePreviewBorder.Visibility = Visibility.Collapsed;
        ClearMediaSource();
        MediaPreviewBorder.Visibility = Visibility.Collapsed;
        SnippetText.Text = "";
        SnippetBorder.Visibility = Visibility.Collapsed;
    }

    private async Task LoadFilePreviewAsync(
        string path, bool isImg, bool isVid, bool isAud, bool isTxt, string expectedKey, CancellationToken ct)
    {
        try
        {
            var exists = await PreviewCache.CheckExistsAsync(path, ct);
            if (ct.IsCancellationRequested || _loadedPreviewKey != expectedKey) return;

            FileActionRow.Visibility = exists ? Visibility.Visible : Visibility.Collapsed;
            FileBadge.Visibility = (exists && isImg) ? Visibility.Collapsed : Visibility.Visible;
            if (!exists)
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                MediaPreviewBorder.Visibility = Visibility.Collapsed;
                SnippetBorder.Visibility = Visibility.Collapsed;
                return;
            }

            if (isVid || isAud)
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                SnippetBorder.Visibility = Visibility.Collapsed;
                var player = EnsureMediaPlayer();
                player.Height = isVid ? 188 : 78;
                player.Source = MediaSource.CreateFromUri(new Uri(path));
                MediaPreviewBorder.Visibility = Visibility.Visible;
                return;
            }

            ClearMediaSource();
            MediaPreviewBorder.Visibility = Visibility.Collapsed;

            if (isImg)
            {
                SnippetBorder.Visibility = Visibility.Collapsed;
                var bmp = await PreviewCache.GetImageAsync(path, 600, ct);
                if (ct.IsCancellationRequested || _loadedPreviewKey != expectedKey) return;
                if (bmp is not null)
                {
                    ImagePreview.Source = bmp;
                    ImagePreviewBorder.Visibility = Visibility.Visible;
                }
                else
                {
                    FileBadge.Visibility = Visibility.Visible;
                    ImagePreviewBorder.Visibility = Visibility.Collapsed;
                }
            }
            else if (isTxt)
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                var snippet = await PreviewCache.GetSnippetAsync(path, maxBytes: 2048, maxLines: 8, ct);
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
            else
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                SnippetBorder.Visibility = Visibility.Collapsed;
            }
        }
        catch
        {
            if (!ct.IsCancellationRequested && _loadedPreviewKey == expectedKey)
            {
                ImagePreviewBorder.Visibility = Visibility.Collapsed;
                MediaPreviewBorder.Visibility = Visibility.Collapsed;
                SnippetBorder.Visibility = Visibility.Collapsed;
            }
        }
    }

    private static void StyleActionPill(Button btn, Brush bg, Brush border, Brush fg)
    {
        btn.Background = bg;
        btn.BorderBrush = border;
        btn.Foreground = fg;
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
