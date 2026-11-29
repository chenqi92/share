using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using MeshDrop.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.ApplicationModel.DataTransfer;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.Storage.Streams;
using Windows.System;

namespace MeshDrop.Views.Pages;

public sealed partial class ChatPage : UserControl
{
    public ChatViewModel ViewModel { get; }

    public ChatPage()
    {
        ViewModel = new ChatViewModel();
        InitializeComponent();
        PlaintextChip.Text = I18n.T("chat.chipPlaintext");
        ToolTipService.SetToolTip(PasteBtn, I18n.T("chat.pasteTip"));
        ToolTipService.SetToolTip(EmojiBtn, I18n.T("chat.emojiTip"));
        PopulateEmojiGrid();

        ViewModel.Messages.CollectionChanged += (_, _) => QueueScrollToLatest();
        ViewModel.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(ChatViewModel.PeerId))
            {
                _followLatest = true;
                QueueScrollToLatest();
            }
        };
        Loaded += (_, _) => QueueScrollToLatest();
    }

    private bool _followLatest = true;
    private bool _scrollQueued;

    private void PopulateEmojiGrid()
    {
        string[] emojis =
        [
            "😀", "😄", "🥳", "😎", "🤔", "🙌", "👍", "👏",
            "❤️", "🔥", "✨", "🎉", "✅", "🚀", "💡", "📎",
            "😂", "🥹", "🤝", "🙏", "👀", "💯", "⚡", "❄️",
        ];
        for (var c = 0; c < 8; c++)
            EmojiGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        for (var r = 0; r < 3; r++)
            EmojiGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

        for (var i = 0; i < emojis.Length; i++)
        {
            var em = emojis[i];
            var btn = new Button
            {
                Content = em,
                FontSize = 18,
                Padding = new Thickness(7, 5, 7, 5),
                Background = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.Transparent),
                BorderThickness = new Thickness(0),
                CornerRadius = new CornerRadius(8),
            };
            btn.Click += (_, _) =>
            {
                var cur = ViewModel.Draft ?? "";
                var caret = Math.Clamp(ComposerBox.SelectionStart, 0, cur.Length);
                ViewModel.Draft = cur.Insert(caret, em);
                EmojiFlyout.Hide();
                ComposerBox.Focus(FocusState.Programmatic);
                ComposerBox.SelectionStart = caret + em.Length;
            };
            Grid.SetColumn(btn, i % 8);
            Grid.SetRow(btn, i / 8);
            EmojiGrid.Children.Add(btn);
        }
    }

    private void OnMessagesViewChanged(object sender, ScrollViewerViewChangedEventArgs e)
    {
        if (!_scrollQueued)
            _followLatest = MessagesScroll.ScrollableHeight - MessagesScroll.VerticalOffset < 40;
    }

    private void QueueScrollToLatest()
    {
        if (!_followLatest || _scrollQueued) return;
        _scrollQueued = true;
        DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () =>
        {
            MessagesScroll.UpdateLayout();
            MessagesScroll.ChangeView(null, MessagesScroll.ScrollableHeight, null, true);
            _scrollQueued = false;
        });
    }

    /// <summary>composer 里按 Enter 直接发送（Shift+Enter 保留）。</summary>
    private void OnComposerKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != VirtualKey.Enter) return;
        var shift = (Microsoft.UI.Input.InputKeyboardSource
            .GetKeyStateForCurrentThread(VirtualKey.Shift)
            & Windows.UI.Core.CoreVirtualKeyStates.Down) == Windows.UI.Core.CoreVirtualKeyStates.Down;
        if (shift) return;
        e.Handled = true;
        if (ViewModel.SendTextCommand.CanExecute(null))
            ViewModel.SendTextCommand.Execute(null);
    }

    // ─── Ctrl+V 与一键粘贴发送 ───────────────────────────────────────────

    private async void OnRootPreviewKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != VirtualKey.V || !ViewModel.HasPeer) return;
        var ctrl = (Microsoft.UI.Input.InputKeyboardSource
            .GetKeyStateForCurrentThread(VirtualKey.Control)
            & Windows.UI.Core.CoreVirtualKeyStates.Down) == Windows.UI.Core.CoreVirtualKeyStates.Down;
        if (!ctrl) return;

        DataPackageView dataView;
        try { dataView = Clipboard.GetContent(); }
        catch { return; }

        if (dataView.Contains(StandardDataFormats.StorageItems) || dataView.Contains(StandardDataFormats.Bitmap))
        {
            e.Handled = true;
            await PasteFromDataViewAsync(dataView, sendTextImmediately: false);
        }
        else if (ComposerBox.FocusState == FocusState.Unfocused && dataView.Contains(StandardDataFormats.Text))
        {
            e.Handled = true;
            await PasteFromDataViewAsync(dataView, sendTextImmediately: false);
        }
    }

    private async void OnPasteClick(object sender, RoutedEventArgs e)
    {
        if (!ViewModel.HasPeer) return;
        DataPackageView dataView;
        try { dataView = Clipboard.GetContent(); }
        catch { return; }
        await PasteFromDataViewAsync(dataView, sendTextImmediately: true);
    }

    private async Task PasteFromDataViewAsync(DataPackageView dataView, bool sendTextImmediately)
    {
        try
        {
            if (dataView.Contains(StandardDataFormats.StorageItems))
            {
                var items = await dataView.GetStorageItemsAsync();
                var sent = false;
                foreach (var item in items.OfType<StorageFile>())
                {
                    if (!string.IsNullOrEmpty(item.Path))
                    {
                        ViewModel.SendDroppedFile(item.Path);
                        sent = true;
                    }
                }
                if (sent) return;
            }

            if (dataView.Contains(StandardDataFormats.Bitmap))
            {
                var bmpRef = await dataView.GetBitmapAsync();
                using IRandomAccessStreamWithContentType inStream = await bmpRef.OpenReadAsync();
                var decoder = await BitmapDecoder.CreateAsync(inStream);
                using var softBmp = await decoder.GetSoftwareBitmapAsync(
                    BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied);

                var tempDir = Path.Combine(Path.GetTempPath(), "MeshDrop");
                Directory.CreateDirectory(tempDir);
                var folder = await StorageFolder.GetFolderFromPathAsync(tempDir);
                var outFile = await folder.CreateFileAsync(
                    $"Clipboard_{DateTime.Now:yyyyMMdd_HHmmss}.png",
                    CreationCollisionOption.GenerateUniqueName);
                using (IRandomAccessStream outStream = await outFile.OpenAsync(FileAccessMode.ReadWrite))
                {
                    var encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, outStream);
                    encoder.SetSoftwareBitmap(softBmp);
                    await encoder.FlushAsync();
                }
                ViewModel.SendDroppedFile(outFile.Path);
                return;
            }

            if (dataView.Contains(StandardDataFormats.Text))
            {
                var text = await dataView.GetTextAsync();
                if (string.IsNullOrWhiteSpace(text)) return;
                if (sendTextImmediately)
                {
                    ViewModel.SendText(text);
                }
                else
                {
                    ViewModel.Draft = string.IsNullOrEmpty(ViewModel.Draft) ? text : ViewModel.Draft + text;
                    ComposerBox.Focus(FocusState.Programmatic);
                }
            }
        }
        catch { }
    }

    // ─── 拖文件发送 ──────────────────────────────────────────────────────

    private void OnDragOver(object sender, DragEventArgs e)
    {
        if (e.DataView.Contains(StandardDataFormats.StorageItems))
        {
            e.AcceptedOperation = DataPackageOperation.Copy;
            DropOverlay.Visibility = Visibility.Visible;
            if (e.DragUIOverride is { } o)
            {
                o.Caption = I18n.T("chat.dropToSendCaption");
                o.IsCaptionVisible = true;
                o.IsGlyphVisible = true;
            }
        }
        else
        {
            e.AcceptedOperation = DataPackageOperation.None;
        }
    }

    private void OnDragLeave(object sender, DragEventArgs e)
    {
        DropOverlay.Visibility = Visibility.Collapsed;
    }

    private async void OnDrop(object sender, DragEventArgs e)
    {
        DropOverlay.Visibility = Visibility.Collapsed;
        if (!e.DataView.Contains(StandardDataFormats.StorageItems)) return;

        var deferral = e.GetDeferral();
        try
        {
            var items = await e.DataView.GetStorageItemsAsync();
            foreach (var item in items.OfType<StorageFile>())
                ViewModel.SendDroppedFile(item.Path);
        }
        catch { }
        finally { deferral.Complete(); }
    }
}
